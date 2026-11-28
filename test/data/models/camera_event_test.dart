import 'dart:convert';

import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, Object?> decode(String json) =>
      jsonDecode(json) as Map<String, Object?>;

  test('parses an EVENT notification, every field', () {
    final event = CameraEvent.fromJson(
      decode(
        '{"cmd":"EVENT","ok":1,"id":4,"animal":1,"score":87,"cls":"fox",'
        '"hits":2,"checked":3,"frames":40,"ms":10342,"t":1764000000,"ok":1}',
      ),
    );

    expect(
      event,
      CameraEvent(
        id: 4,
        isAnimal: true,
        scorePercent: 87,
        className: 'fox',
        hits: 2,
        framesChecked: 3,
        framesRecorded: 40,
        duration: const Duration(milliseconds: 10342),
        time: DateTime.utc(2025, 11, 24, 16, 0),
      ),
    );
  });

  test('no animal, and a clock that was not set', () {
    final event = CameraEvent.fromJson(
      decode(
        '{"id":5,"animal":0,"score":20,"cls":"person","hits":0,"checked":3,'
        '"frames":0,"ms":420,"t":0,"ok":1}',
      ),
    )!;

    expect(event.isAnimal, isFalse);
    expect(event.framesRecorded, 0);
    expect(event.time, isNull);
  });

  test('"valid":0 means there is no event yet', () {
    expect(
      CameraEvent.fromJson(decode('{"cmd":"GET_EVENT","ok":1,"valid":0}')),
      isNull,
    );
  });

  test('a score over 100 is a FormatException', () {
    expect(
      () => CameraEvent.fromJson(
        decode(
          '{"id":5,"animal":0,"score":101,"cls":"x","hits":0,"checked":3,'
          '"frames":0,"ms":420,"t":0}',
        ),
      ),
      throwsFormatException,
    );
  });
}
