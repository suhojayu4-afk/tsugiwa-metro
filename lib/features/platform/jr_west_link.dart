import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_ui.dart';

class JrWestLink extends StatelessWidget {
  const JrWestLink({super.key});

  static final _home = Uri.https('www.jr-odekake.net', '/');
  static const _title = LocalizedText({
    'ja': 'JR西日本の公式サイトで時刻表を確認',
    'ko': 'JR 서일본 공식 사이트에서 시간표 확인',
    'en': 'Check timetables on the JR West website',
  });
  static const _note = LocalizedText({
    'ja': '所要時間に列車の待ち時間は含まれません。',
    'ko': '예상 소요 시간에 열차 대기 시간은 포함되지 않아요.',
    'en': 'Travel times exclude waiting for trains.',
  });

  Future<void> _open(BuildContext context) async {
    try {
      if (await launchUrl(_home, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep the address available even if no browser is installed.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: SelectableText(_home.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    return PixelBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: () => _open(context),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: PixelText(_title.of(lang), size: 15, maxLines: 3),
          ),
          PixelText(_note.of(lang), size: 12, color: PixelColors.muted, maxLines: 3),
        ],
      ),
    );
  }
}
