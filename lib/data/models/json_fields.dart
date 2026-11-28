/// Typed access to JSON decoded from the camera.
///
/// Data from the device is outside input, so a missing field, a wrong type or
/// a value out of range throws a [FormatException] here instead of reaching
/// the screens. `assert` would not help: asserts are removed from release
/// builds.
extension JsonFields on Map<String, Object?> {
  /// `jsonDecode` returns `-1` as an `int` but `-1.00` as a `double`, so
  /// numbers are read as [num] and converted afterwards.
  num _number(String key) => switch (this[key]) {
    final num value => value,
    null => throw FormatException('"$key" is missing'),
    final other => throw FormatException('"$key" should be a number: $other'),
  };

  int intField(String key, {int? min, int? max}) {
    final value = _number(key);
    if (value != value.roundToDouble()) {
      throw FormatException('"$key" should be a whole number: $value');
    }
    return _checkRange(key, value.toInt(), min, max);
  }

  double doubleField(String key, {double? min, double? max}) =>
      _checkRange(key, _number(key).toDouble(), min, max);

  /// The firmware sends yes/no as 1/0.
  bool flagField(String key) => switch (intField(key)) {
    0 => false,
    1 => true,
    final other => throw FormatException('"$key" should be 0 or 1: $other'),
  };

  String stringField(String key) => switch (this[key]) {
    final String value => value,
    null => throw FormatException('"$key" is missing'),
    final other => throw FormatException('"$key" should be text: $other'),
  };

  static T _checkRange<T extends num>(String key, T value, T? min, T? max) {
    if ((min != null && value < min) || (max != null && value > max)) {
      throw FormatException(
        '"$key" should be ${min ?? '…'}–${max ?? '…'}: $value',
      );
    }
    return value;
  }
}
