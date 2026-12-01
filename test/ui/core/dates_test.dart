import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/ui/core/dates.dart';

void main() {
  group('a time on the 24-hour clock', () {
    for (final (name, time, shown) in [
      ('morning, padded', DateTime(2026, 6, 3, 9, 5), '09:05'),
      ('evening', DateTime(2026, 6, 3, 21, 30), '21:30'),
      ('midnight', DateTime(2026, 6, 3), '00:00'),
    ]) {
      test(name, () => expect(formatTime(time), shown));
    }
  });
}
