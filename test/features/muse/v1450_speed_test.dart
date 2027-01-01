import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/home_tiles.dart';

void main() {
  test('1.45.0 adaptive speed unit down to B/s', () {
    expect(museSpeedText(0), '0 KB/s');
    expect(museSpeedText(1), '1 B/s');
    expect(museSpeedText(999), '999 B/s');
    expect(museSpeedText(1024), '1.0 KB/s');
    expect(museSpeedText(2 * 1024 * 1024), '2.0 MB/s');
  });
}
