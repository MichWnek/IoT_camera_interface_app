import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Shows a stream of pictures as video: each new picture replaces the last.
class MjpegView extends StatelessWidget {
  const MjpegView({super.key, required this.frames, this.initialFrame});

  /// Encoded pictures (JPEG or PNG), newest last.
  final Stream<Uint8List> frames;

  /// Shown until the next picture arrives, e.g. after a rebuild.
  final Uint8List? initialFrame;

  @override
  Widget build(BuildContext context) {
    // Black like any video player, in both themes, so the white spinner on
    // it reads either way.
    return ColoredBox(
      color: Colors.black,
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: StreamBuilder<Uint8List>(
          stream: frames,
          initialData: initialFrame,
          builder: (context, snapshot) {
            final frame = snapshot.data;
            if (frame == null) {
              return const Center(
                child: CircularProgressIndicator(color: Colors.white),
              );
            }
            return Image.memory(
              frame,
              key: const Key('live_video'),
              // Keeps showing the last picture while the next one decodes;
              // otherwise the video would flicker.
              gaplessPlayback: true,
              fit: BoxFit.contain,
              // A damaged picture: show nothing until the next one.
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox.expand(),
            );
          },
        ),
      ),
    );
  }
}
