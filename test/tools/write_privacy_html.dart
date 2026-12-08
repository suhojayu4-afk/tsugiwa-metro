// Writes docs/privacy.html (the public privacy policy page for the store
// listings) from the same words the app shows in 設定, so the two never differ.
//
//   flutter test test/tools/write_privacy_html.dart
//
// Run it again whenever privacyDoc or legalEffectiveDate changes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/features/settings/legal_texts.dart';

const _langs = {'ja': '日本語', 'ko': '한국어', 'en': 'English'};
const _esc = HtmlEscape(HtmlEscapeMode.element);

String _text(String s, String lang) => _esc.convert(s.replaceAll('{contact}', contactFor(lang)));

/// Paragraphs are separated by a blank line; lines starting with "・" are a list.
String _body(String body, String lang) {
  final out = StringBuffer();
  for (final para in body.split('\n\n')) {
    final lines = para.split('\n');
    final plain = lines.where((l) => !l.startsWith('・')).toList();
    final items = lines.where((l) => l.startsWith('・')).toList();
    if (plain.isNotEmpty) out.writeln('<p>${plain.map((l) => _text(l, lang)).join('<br>')}</p>');
    if (items.isNotEmpty) {
      out.writeln('<ul>');
      for (final i in items) {
        out.writeln('  <li>${_text(i.substring(1), lang)}</li>');
      }
      out.writeln('</ul>');
    }
  }
  return out.toString();
}

void main() {
  test('write docs/privacy.html', () {
    final b = StringBuffer()
      ..writeln('<!DOCTYPE html>')
      ..writeln('<html lang="ja">')
      ..writeln('<head>')
      ..writeln('<meta charset="utf-8">')
      ..writeln('<meta name="viewport" content="width=device-width, initial-scale=1">')
      ..writeln('<title>つぎは Metro — プライバシーポリシー / 개인정보 처리방침 / Privacy Policy</title>')
      ..writeln('<style>')
      ..writeln(
        'body{font-family:-apple-system,BlinkMacSystemFont,"Hiragino Sans","Apple SD Gothic Neo","Noto Sans JP",'
        '"Noto Sans KR",sans-serif;max-width:740px;margin:0 auto;padding:28px 20px 64px;line-height:1.75;'
        'color:#24292e;background:#faf9f5}',
      )
      ..writeln('h1{font-size:1.5rem;margin:0 0 .25rem}')
      ..writeln('h2{font-size:1.1rem;margin-top:2rem;border-bottom:1px solid #ddd;padding-bottom:.2rem}')
      ..writeln('nav{margin:0 0 1.5rem}nav a{margin-right:1rem;color:#1e8442}')
      ..writeln('section{margin-top:3rem;padding-top:1rem;border-top:3px solid #3ab254}')
      ..writeln('.date{color:#666;font-size:.9rem}ul{padding-left:1.3rem}')
      ..writeln('</style>')
      ..writeln('</head>')
      ..writeln('<body>')
      ..writeln('<nav>${_langs.entries.map((e) => '<a href="#${e.key}">${e.value}</a>').join()}</nav>');
    for (final lang in _langs.keys) {
      b
        ..writeln('<section id="$lang" lang="$lang">')
        ..writeln('<h1>つぎは Metro — ${_text(privacyDoc.title.of(lang), lang)}</h1>')
        ..writeln('<p class="date">${effectiveLabel.of(lang)}: $legalEffectiveDate</p>')
        ..write(_body(privacyDoc.lead.of(lang), lang));
      for (final s in privacyDoc.sections) {
        b
          ..writeln('<h2>${_text(s.heading.of(lang), lang)}</h2>')
          ..write(_body(s.body.of(lang), lang));
      }
      b.writeln('</section>');
    }
    b
      ..writeln('</body>')
      ..writeln('</html>');
    File('docs/privacy.html').writeAsStringSync(b.toString());
  });
}
