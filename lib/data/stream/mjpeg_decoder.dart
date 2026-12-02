import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// Cuts an MJPEG stream (`multipart/x-mixed-replace`) into its pictures.
///
/// The camera sends each picture as one part:
///
/// ```text
/// \r\n--camtrapframe\r\n
/// Content-Type: image/jpeg\r\n
/// Content-Length: 12345\r\n
/// \r\n
/// <12345 bytes of JPEG>
/// ```
///
/// Parts are found by their headers and `Content-Length`, not by searching
/// for the boundary, which could also turn up inside a picture. A part
/// without a usable `Content-Length` is a [FormatException], after which the
/// stream ends: the rest can't be trusted.
class MjpegDecoder extends StreamTransformerBase<List<int>, Uint8List> {
  const MjpegDecoder({
    this.maxFrameBytes = 1024 * 1024,
    this.maxHeaderBytes = 8 * 1024,
  });

  /// Larger parts are refused. The camera's pictures are tens of KB.
  final int maxFrameBytes;

  /// Headers longer than this mean the data isn't MJPEG.
  final int maxHeaderBytes;

  @override
  Stream<Uint8List> bind(Stream<List<int>> stream) => Stream.eventTransformed(
    stream,
    (sink) => _MjpegSink(sink, maxFrameBytes, maxHeaderBytes),
  );
}

class _MjpegSink implements EventSink<List<int>> {
  _MjpegSink(this._out, this._maxFrameBytes, this._maxHeaderBytes);

  final EventSink<Uint8List> _out;
  final int _maxFrameBytes;
  final int _maxHeaderBytes;
  final _buffer = _ByteBuffer();

  /// The length of the picture being received, or null while reading headers.
  int? _frameLength;

  /// After a format error: the output is closed and input is ignored.
  bool _failed = false;

  static const _headerEnd = [13, 10, 13, 10]; // \r\n\r\n

  @override
  void add(List<int> chunk) {
    if (_failed) return;
    _buffer.add(chunk);
    try {
      while (_next()) {}
    } on FormatException catch (e, stackTrace) {
      _failed = true;
      _out
        ..addError(e, stackTrace)
        ..close();
    }
  }

  /// Takes one step (headers or picture) if the buffer has enough for it.
  bool _next() {
    final length = _frameLength;
    if (length != null) {
      if (_buffer.length < length) return false;
      _out.add(_buffer.take(length));
      _frameLength = null;
      return true;
    }

    // Line breaks between parts (after a picture, before the boundary)
    // aren't headers.
    while (_buffer.length > 0 && (_buffer[0] == 13 || _buffer[0] == 10)) {
      _buffer.skip(1);
    }
    final end = _buffer.indexOf(_headerEnd);
    if (end < 0) {
      if (_buffer.length > _maxHeaderBytes) {
        throw const FormatException('No MJPEG part headers found');
      }
      return false;
    }
    final headers = latin1.decode(_buffer.take(end));
    _buffer.skip(_headerEnd.length);
    _frameLength = _contentLength(headers);
    return true;
  }

  int _contentLength(String headers) {
    for (final line in headers.split('\r\n')) {
      final colon = line.indexOf(':');
      if (colon < 0) continue; // the boundary line
      if (line.substring(0, colon).trim().toLowerCase() != 'content-length') {
        continue;
      }
      final value = int.tryParse(line.substring(colon + 1).trim());
      if (value == null || value <= 0) {
        throw FormatException('Bad Content-Length', line);
      }
      if (value > _maxFrameBytes) {
        throw FormatException('Picture too large: $value bytes');
      }
      return value;
    }
    throw FormatException('MJPEG part without Content-Length', headers);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_failed) _out.addError(error, stackTrace);
  }

  /// A picture cut off by the end of the stream is dropped.
  @override
  void close() {
    if (!_failed) _out.close();
  }
}

/// A byte queue: appended at the end, consumed from the start, with the
/// storage reused rather than reallocated for every chunk.
class _ByteBuffer {
  Uint8List _bytes = Uint8List(64 * 1024);
  int _start = 0;
  int _end = 0;

  int get length => _end - _start;

  int operator [](int index) => _bytes[_start + index];

  void add(List<int> data) {
    if (_end + data.length > _bytes.length) {
      final needed = length + data.length;
      final target = needed > _bytes.length ? Uint8List(_grow(needed)) : _bytes;
      // Move what's left to the front, into new storage if it doesn't fit.
      target.setRange(0, length, _bytes, _start);
      _end = length;
      _start = 0;
      _bytes = target;
    }
    _bytes.setRange(_end, _end + data.length, data);
    _end += data.length;
  }

  int _grow(int needed) {
    var size = _bytes.length * 2;
    while (size < needed) {
      size *= 2;
    }
    return size;
  }

  /// A copy: the storage is reused, so a view would change under the caller.
  Uint8List take(int count) {
    final out = Uint8List.fromList(
      Uint8List.sublistView(_bytes, _start, _start + count),
    );
    _start += count;
    return out;
  }

  void skip(int count) => _start += count;

  /// Where [pattern] starts, counted from the start of the queue, or -1.
  int indexOf(List<int> pattern) {
    final last = _end - pattern.length;
    outer:
    for (var i = _start; i <= last; i++) {
      for (var j = 0; j < pattern.length; j++) {
        if (_bytes[i + j] != pattern[j]) continue outer;
      }
      return i - _start;
    }
    return -1;
  }
}
