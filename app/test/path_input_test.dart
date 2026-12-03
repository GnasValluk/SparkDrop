import 'package:flutter_test/flutter_test.dart';
import 'package:sparkdrop/core/utils/path_input.dart';

void main() {
  test('parses one path per line and keeps spaces', () {
    expect(
      parsePastedPaths('C:\\Users\\me\\My file.txt\n\nD:\\Folder with space'),
      ['C:\\Users\\me\\My file.txt', 'D:\\Folder with space'],
    );
  });

  test('parses several quoted paths on one line', () {
    expect(parsePastedPaths('"C:\\A b\\one.txt" "D:\\Two.txt"'), [
      'C:\\A b\\one.txt',
      'D:\\Two.txt',
    ]);
  });

  test('trims quotes and removes duplicates', () {
    expect(parsePastedPaths(' "C:\\same.txt" \n C:\\same.txt '), [
      'C:\\same.txt',
    ]);
  });
}
