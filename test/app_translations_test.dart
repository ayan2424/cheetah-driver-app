import 'dart:io';

import 'package:cheetah_driver_app/utils/app_translations.dart';
import 'package:flutter_test/flutter_test.dart';

/// Parses the raw translation maps out of the source file so duplicate
/// keys (which Dart silently collapses, last one wins) are caught.
Map<String, List<MapEntry<String, String>>> parseTranslationSource() {
  final source = File('lib/utils/app_translations.dart').readAsStringSync();
  final mapStart = RegExp(r"^    '([a-z-]+)': \{$", multiLine: true);
  final entry = RegExp(
    r"^      '((?:\\.|[^'\\])*)':\s*'((?:\\.|[^'\\])*)',$",
    multiLine: true,
  );

  String unescape(String value) => value
      .replaceAll(r'\n', '\n')
      .replaceAll(r"\'", "'")
      .replaceAll(r'\$', r'$')
      .replaceAll(r'\\', r'\');

  final maps = <String, List<MapEntry<String, String>>>{};
  String? current;
  for (final line in source.replaceAll(':\n          ', ': ').split('\n')) {
    final start = mapStart.firstMatch(line);
    if (start != null) {
      current = start.group(1);
      maps[current!] = [];
      continue;
    }
    if (line == '    },') {
      current = null;
      continue;
    }
    if (current != null) {
      final match = entry.firstMatch(line);
      if (match != null) {
        maps[current]!.add(
          MapEntry(unescape(match.group(1)!), unescape(match.group(2)!)),
        );
      }
    }
  }
  return maps;
}

void main() {
  final maps = parseTranslationSource();
  final englishKeys = maps['en']!.map((e) => e.key).toSet();

  test('supportedLanguageCodes matches the maps that actually exist', () {
    expect(
      AppTranslations.supportedLanguageCodes.toSet(),
      maps.keys.toSet(),
    );
    expect(AppTranslations.supportedLanguageCodes.length, 23);
  });

  test('every language map has exactly the English keys, no duplicates', () {
    for (final entry in maps.entries) {
      final keys = entry.value.map((e) => e.key).toList();
      expect(
        keys.length,
        keys.toSet().length,
        reason: '${entry.key} has duplicate keys',
      );
      expect(
        keys.toSet(),
        englishKeys,
        reason: '${entry.key} keys differ from English',
      );
    }
  });

  test('each map is really in its own language (identity strings)', () {
    String value(String code, String key) =>
        maps[code]!.firstWhere((e) => e.key == key).value;

    // The three maps the audit flagged: German must not be Spanish,
    // Indonesian must not be Romanian, Turkish must not be Chinese.
    expect(value('de', 'Sign Out'), 'Abmelden');
    expect(value('de', 'Select App Language'), 'App-Sprache auswählen');
    expect(value('id', 'Sign Out'), 'Keluar');
    expect(value('id', 'Select App Language'), 'Pilih Bahasa Aplikasi');
    expect(value('tr', 'Sign Out'), 'Çıkış Yap');
    expect(value('tr', 'Select App Language'), 'Uygulama Dilini Seçin');

    final germanValues = maps['de']!.map((e) => e.value).join('\n');
    expect(germanValues, isNot(contains('Cerrar Sesión')));
    expect(germanValues, isNot(contains('Seleccionar Idioma')));
    final indonesianValues = maps['id']!.map((e) => e.value).join('\n');
    expect(indonesianValues, isNot(contains('Selectează')));
    expect(indonesianValues, isNot(contains('Deconectare')));
    final turkishValues = maps['tr']!.map((e) => e.value).join('\n');
    expect(turkishValues, isNot(contains('選擇應用程式語言')));
    expect(turkishValues, isNot(contains('登出')));

    // Spot-check the regional maps that only exist with a region suffix.
    expect(value('ja-jp', 'Sign Out'), 'サインアウト');
    expect(value('ko-kr', 'Sign Out'), '로그아웃');
    expect(value('nl-nl', 'Sign Out'), 'Uitloggen');
    expect(value('pt-br', 'Sign Out'), 'Sair');
    expect(value('pt-pt', 'Sign Out'), 'Sair');
    expect(value('ro-ro', 'Sign Out'), 'Deconectare');
    expect(value('vi-vn', 'Sign Out'), 'Đăng Xuất');
    expect(value('zh-tw', 'Select App Language'), '選擇應用程式語言');
  });

  test('get() returns the selected language, not a neighbouring block', () {
    expect(AppTranslations.get('Sign Out', 'de'), 'Abmelden');
    expect(AppTranslations.get('Sign Out', 'id'), 'Keluar');
    expect(AppTranslations.get('Sign Out', 'tr'), 'Çıkış Yap');
    expect(AppTranslations.get('Cash Collected *', 'de'),
        'Erhaltenes Bargeld *');
  });

  test('base device-locale codes resolve to their regional map', () {
    // Device auto-detect yields base codes like 'pt' / 'ja'; these used
    // to fall through to English even though translations exist.
    expect(AppTranslations.resolveLanguageCode('pt'), 'pt-br');
    expect(AppTranslations.resolveLanguageCode('ja'), 'ja-jp');
    expect(AppTranslations.resolveLanguageCode('ko'), 'ko-kr');
    expect(AppTranslations.resolveLanguageCode('nl'), 'nl-nl');
    expect(AppTranslations.resolveLanguageCode('vi'), 'vi-vn');
    expect(AppTranslations.resolveLanguageCode('ro'), 'ro-ro');
    expect(AppTranslations.get('Sign Out', 'pt'), 'Sair');
    expect(AppTranslations.get('Sign Out', 'ja'), 'サインアウト');
    expect(AppTranslations.get('Sign Out', 'PT-BR'), 'Sair');
    expect(AppTranslations.get('Sign Out', 'es-mx'), 'Cerrar Sesión');
  });

  test('unknown languages and unknown keys fall back to English text', () {
    expect(AppTranslations.resolveLanguageCode('xx'), 'en');
    expect(AppTranslations.get('Sign Out', 'xx'), 'Sign Out');
    expect(AppTranslations.get('No Such Key', 'de'), 'No Such Key');
  });
}
