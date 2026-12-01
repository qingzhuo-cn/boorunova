import 'package:boorunova/presentation/provider/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「跟随系统」语言的解析（支持 zh / zh_Hant / en / ja / ko）。
void main() {
  test('显式选择优先，与系统语言无关', () {
    expect(resolveLanguage('zh', 'en'), 'zh');
    expect(resolveLanguage('zh_Hant', 'en'), 'zh_Hant');
    expect(resolveLanguage('en', 'zh'), 'en');
    expect(resolveLanguage('ja', 'zh'), 'ja');
    expect(resolveLanguage('ko', 'zh'), 'ko');
  });

  test('跟随时：支持英文 / 繁体中文 / 日语 / 韩语 / 简体中文', () {
    expect(resolveLanguage(kLanguageSystem, 'en'), 'en');
    expect(resolveLanguage(kLanguageSystem, 'en-US'), 'en',
        reason: '带地区的系统语言也要认');
    expect(resolveLanguage(kLanguageSystem, 'EN'), 'en',
        reason: '大小写不敏感');
    expect(resolveLanguage(kLanguageSystem, 'ja'), 'ja');
    expect(resolveLanguage(kLanguageSystem, 'ja-JP'), 'ja');
    expect(resolveLanguage(kLanguageSystem, 'ko-KR'), 'ko');
    expect(resolveLanguage(kLanguageSystem, 'zh-TW'), 'zh_Hant');
    expect(resolveLanguage(kLanguageSystem, 'zh-HK'), 'zh_Hant');
    expect(resolveLanguage(kLanguageSystem, 'zh-CN'), 'zh');
  });

  test('跟随时：不支持的语言回落简体中文', () {
    expect(resolveLanguage(kLanguageSystem, 'zh'), 'zh');
    expect(resolveLanguage(kLanguageSystem, 'fr-CA'), 'zh');
    expect(resolveLanguage(kLanguageSystem, 'de'), 'zh');
    expect(resolveLanguage(kLanguageSystem, ''), 'zh',
        reason: '读不到系统语言时也要有个确定结果');
  });

  test('未知设置值按「跟随系统」处理（不崩、不返回空）', () {
    expect(resolveLanguage('', 'en'), 'en');
    expect(resolveLanguage('de', 'zh'), 'zh');
  });

  test('系统语言支持范围覆盖 zh / en / ja / ko', () {
    expect(isSupportedSystemLanguage('zh'), isTrue);
    expect(isSupportedSystemLanguage('zh-CN'), isTrue);
    expect(isSupportedSystemLanguage('zh-TW'), isTrue);
    expect(isSupportedSystemLanguage('en-US'), isTrue);
    expect(isSupportedSystemLanguage('ja'), isTrue);
    expect(isSupportedSystemLanguage('ko-KR'), isTrue);
    expect(isSupportedSystemLanguage('fr-CA'), isFalse);
    expect(isSupportedSystemLanguage(''), isFalse);
  });
}
