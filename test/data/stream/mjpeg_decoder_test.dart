import 'dart:async';
import 'dart:convert';

import 'package:camera_trap_app/data/stream/mjpeg_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

/// One part as the firmware sends it (`STREAM_BOUNDARY` + `STREAM_PART`).
List<int> part(List<int> picture, {String lengthHeader = 'Content-Length'}) => [
  ...ascii.encode(
    '\r\n--camtrapframe\r\n'
    'Content-Type: image/jpeg\r\n'
    '$lengthHeader: ${picture.length}\r\n\r\n',
  ),
  ...picture,
];

/// Fake pictures: what matters is that they come out byte for byte.
final pictureA = [0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9];
final pictureB = [0xFF, 0xD8, 9, 8, 7, 6, 5, 4, 0xFF, 0xD9];

Future<List<List<int>>> decode(List<List<int>> chunks) =>
    Stream.fromIterable(chunks).transform(const MjpegDecoder()).toList();

void main() {
  test('two pictures in one chunk', () async {
    expect(await decode([part(pictureA) + part(pictureB)]), [
      pictureA,
      pictureB,
    ]);
  });

  test('pictures and headers split anywhere, here byte by byte', () async {
    final bytes = part(pictureA) + part(pictureB);

    expect(
      await decode([
        for (final byte in bytes) [byte],
      ]),
      [pictureA, pictureB],
    );
  });

  test(
    'a picture containing a blank line and the boundary comes out whole',
    () async {
      final tricky = [
        0xFF,
        0xD8,
        ...ascii.encode('\r\n\r\n--camtrapframe\r\nContent-Length: 1\r\n\r\n'),
        0xFF,
        0xD9,
      ];

      expect(await decode([part(tricky) + part(pictureA)]), [tricky, pictureA]);
    },
  );

  test('pictures larger than the starting buffer', () async {
    final big = List<int>.generate(200 * 1024, (i) => i % 251);

    final frames = await decode([part(big), part(pictureA)]);

    expect(frames, hasLength(2));
    expect(frames.first, big);
    expect(frames.last, pictureA);
  });

  test('pictures stay intact while later data reuses the buffer', () async {
    final pictures = List.generate(
      50,
      (i) => List<int>.generate(3000, (j) => (i + j) % 256),
    );

    final frames = await decode([for (final p in pictures) part(p)]);

    expect(frames, pictures);
  });

  test('without the leading line break, as other servers send it', () async {
    final bytes =
        ascii.encode(
          '--frame\r\nContent-Type: image/jpeg\r\nContent-Length: 7\r\n\r\n',
        ) +
        pictureA;

    expect(await decode([bytes]), [pictureA]);
  });

  test('header names in any case', () async {
    expect(await decode([part(pictureA, lengthHeader: 'content-length')]), [
      pictureA,
    ]);
  });

  test('a picture cut off by the end is dropped', () async {
    final cut = part(pictureB).sublist(0, part(pictureB).length - 3);

    expect(await decode([part(pictureA) + cut]), [pictureA]);
  });

  group('fails, and then ends,', () {
    Future<void> expectFormatError(List<int> bytes) async {
      final events = <Object>[];
      final done = Completer<void>();
      Stream.value(bytes)
          .transform(const MjpegDecoder(maxFrameBytes: 1000))
          .listen(events.add, onError: events.add, onDone: done.complete);

      await done.future;
      expect(events.last, isFormatException);
    }

    test('on a part without Content-Length', () async {
      await expectFormatError(
        ascii.encode('\r\n--camtrapframe\r\nContent-Type: image/jpeg\r\n\r\n') +
            pictureA,
      );
    });

    test('on a Content-Length that is not a number', () async {
      await expectFormatError(
        ascii.encode('\r\n--camtrapframe\r\nContent-Length: lots\r\n\r\n'),
      );
    });

    test('on a picture larger than the limit', () async {
      await expectFormatError(part(List.filled(1001, 0)));
    });

    test('on data that is not MJPEG at all', () async {
      await expectFormatError(List.filled(10 * 1024, 0x41));
    });

    test('after the pictures before the bad part', () async {
      final events = <Object>[];
      final done = Completer<void>();
      Stream.value(part(pictureA) + ascii.encode('\r\n--camtrapframe\r\n\r\n'))
          .transform(const MjpegDecoder())
          .listen(events.add, onError: events.add, onDone: done.complete);

      await done.future;
      expect(events, [pictureA, isFormatException]);
    });
  });
}
