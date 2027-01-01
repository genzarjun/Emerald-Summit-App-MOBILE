import 'package:emerald_summit/models/pacific_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the clock in California, in winter and in summer', () {
    expect(
      pacificNow(DateTime.utc(2027, 1, 23, 17, 30)),
      DateTime(2027, 1, 23, 9, 30),
    );
    expect(
      pacificNow(DateTime.utc(2027, 7, 4, 17, 30)),
      DateTime(2027, 7, 4, 10, 30),
    );
  });

  test('it changes at 2 AM on the days the clocks do', () {
    // March 14 and November 7, 2027.
    expect(pacificNow(DateTime.utc(2027, 3, 14, 9, 59)).hour, 1);
    expect(pacificNow(DateTime.utc(2027, 3, 14, 10)).hour, 3);
    expect(pacificNow(DateTime.utc(2027, 11, 7, 8, 59)).hour, 1);
    expect(pacificNow(DateTime.utc(2027, 11, 7, 9)).hour, 1);
    expect(pacificNow(DateTime.utc(2027, 11, 7, 10)).hour, 2);
  });

  test('the keynote is one moment, wherever the phone is', () {
    expect(
      pacificMoment(DateTime(2027, 1, 23), 9 * 60 + 30),
      DateTime.utc(2027, 1, 23, 17, 30),
    );
    expect(
      pacificMoment(DateTime(2027, 7, 4), 9 * 60),
      DateTime.utc(2027, 7, 4, 16),
    );
  });
}
