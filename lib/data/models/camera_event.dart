import 'package:camera_trap_app/data/models/json_fields.dart';
import 'package:flutter/foundation.dart';

/// One detection: the motion sensor fired (or `TRIGGER`), the AI checked a
/// few frames, and the camera recorded if it saw an animal.
@immutable
class CameraEvent {
  const CameraEvent({
    required this.id,
    required this.isAnimal,
    required this.scorePercent,
    required this.className,
    required this.hits,
    required this.framesChecked,
    required this.framesRecorded,
    required this.duration,
    this.time,
  });

  /// Parses an `EVENT` or `GET_EVENT` reply, e.g.
  /// `{"cmd":"EVENT","ok":1,"id":4,"animal":1,"score":87,"cls":"cat",
  /// "hits":2,"checked":3,"frames":40,"ms":10342,"t":1764000000,"ok":1}`.
  ///
  /// Returns null when the camera has no event yet (`"valid":0`).
  static CameraEvent? fromJson(Map<String, Object?> json) {
    if (json['valid'] == 0) return null;
    final time = json.intField('t', min: 0);
    return CameraEvent(
      id: json.intField('id', min: 0),
      isAnimal: json.flagField('animal'),
      scorePercent: json.intField('score', min: 0, max: 100),
      className: json.stringField('cls'),
      hits: json.intField('hits', min: 0),
      framesChecked: json.intField('checked', min: 0),
      framesRecorded: json.intField('frames', min: 0),
      duration: Duration(milliseconds: json.intField('ms', min: 0)),
      time: time == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true),
    );
  }

  final int id;

  /// Enough frames showed an animal, so the camera recorded.
  final bool isAnimal;

  /// The best AI score (0–100) and the class it was for, e.g. "cat".
  final int scorePercent;
  final String className;

  /// Frames that showed an animal, out of [framesChecked].
  final int hits;
  final int framesChecked;
  final int framesRecorded;
  final Duration duration;

  /// In UTC; null when the camera's clock wasn't set.
  final DateTime? time;

  @override
  bool operator ==(Object other) =>
      other is CameraEvent &&
      other.id == id &&
      other.isAnimal == isAnimal &&
      other.scorePercent == scorePercent &&
      other.className == className &&
      other.hits == hits &&
      other.framesChecked == framesChecked &&
      other.framesRecorded == framesRecorded &&
      other.duration == duration &&
      other.time == time;

  @override
  int get hashCode => Object.hash(
    id,
    isAnimal,
    scorePercent,
    className,
    hits,
    framesChecked,
    framesRecorded,
    duration,
    time,
  );
}
