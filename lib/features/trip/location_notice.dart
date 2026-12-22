import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_ui.dart';

const locationNoticeTitle = LocalizedText({'ja': '位置情報の使いかた', 'ko': '위치 정보 사용 안내', 'en': 'How location is used'});

/// Every use of location, with the background use spelled out (Google Play's
/// prominent disclosure). Keep in step with the privacy policy (legal_texts.dart).
const locationNoticeBody = LocalizedText({
  'ja':
      'このアプリは、位置情報を次のことに使います。\n'
      '・近くの駅をさがす、路線図に現在地を出す\n'
      '・乗車中の現在地と、降りる駅のお知らせ\n'
      '・滞在スタンプ（アプリを開いているあいだ）\n\n'
      '乗車の案内中は、ほかのアプリを使っていても画面を消していても（バックグラウンドでも）位置情報を使います。'
      '乗車を終えると止まります。\n\n'
      '位置情報はスマホの中だけで使い、外には送りません。',
  'ko':
      '이 앱은 위치 정보를 다음에 써요.\n'
      '・가까운 역 찾기, 노선도에 현재 위치 표시\n'
      '・승차 중 현재 위치와 내릴 역 알림\n'
      '・체류 스탬프(앱을 열어 둔 동안)\n\n'
      '승차 안내 중에는 다른 앱을 쓰거나 화면을 꺼도(백그라운드에서도) 위치 정보를 써요. '
      '승차를 마치면 멈춰요.\n\n'
      '위치 정보는 휴대폰 안에서만 쓰고 밖으로 보내지 않아요.',
  'en':
      'This app uses your location for:\n'
      '・Finding nearby stations and showing you on the route map\n'
      '・Following your ride and telling you when to get off\n'
      '・Stay stamps (while the app is open)\n\n'
      'During a ride, location is also used in the background: while you use other apps or the screen is off. '
      'It stops when the ride ends.\n\n'
      'Your location is used on this phone only and is not sent anywhere.',
});

const _next = LocalizedText({'ja': 'つぎへ', 'ko': '다음', 'en': 'Continue'});

/// Shown right before the phone's own location question. One button only, and
/// it always leads to that question: Apple does not accept a way out here
/// (5.1.1), and the choice is made in the phone's dialog.
Future<void> showLocationNotice(BuildContext context) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) {
    final lang = langOf(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: PixelColors.card,
        scrollable: true,
        title: PixelText(locationNoticeTitle.of(lang), size: 20),
        content: PixelText(locationNoticeBody.of(lang), size: 16),
        actions: [
          PixelButton(
            key: const ValueKey('locationNotice.next'),
            expand: true,
            color: PixelColors.accent,
            onPressed: () => Navigator.of(context).pop(),
            child: PixelText(_next.of(lang), size: 16, color: PixelColors.card, align: TextAlign.center),
          ),
        ],
      ),
    );
  },
);
