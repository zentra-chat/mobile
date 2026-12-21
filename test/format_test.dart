import 'package:flutter_test/flutter_test.dart';
import 'package:zentra/utils/format.dart';

void main() {
  test('file sizes use the same units as the web client', () {
    expect(formatFileSize(0), '0 B');
    expect(formatFileSize(900), '900 B');
    expect(formatFileSize(2048), '2.0 KB');
    expect(formatFileSize(1536 * 1024), '1.5 MB');
  });
}
