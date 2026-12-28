import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/folder_stats.dart';

void main() {
  test('groupedCount puts a comma before every third digit from the right', () {
    expect(groupedCount(0), '0');
    expect(groupedCount(999), '999');
    expect(groupedCount(1000), '1,000');
    expect(groupedCount(22836), '22,836');
    expect(groupedCount(1234567), '1,234,567');
    expect(groupedCount(-1307), '-1,307');
  });
}
