import 'package:boorunova/presentation/screens/blacklist/blacklist_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('标签输入按空格、制表符和换行拆分', () {
    expect(splitBlockedTagInput('cat  dog\tfox\nbird'),
        ['cat', 'dog', 'fox', 'bird']);
  });
}
