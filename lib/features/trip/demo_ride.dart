import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../data/city_repository.dart';
import '../../data/models/city.dart';
import '../../platform/live_status_bridge.dart';
import 'location_source.dart';
import 'route_finder.dart';
import 'trip_controller.dart';
import 'trip_plan.dart';
import 'trip_screen.dart';

const demoRideTitle = LocalizedText({'ja': '体験乗車', 'ko': '체험 승차', 'en': 'Demo ride'});
const demoRideSub = LocalizedText({
  'ja': '東京→浜松町を約1分で。降りる駅のお知らせをためせます',
  'ko': '도쿄→하마마쓰초를 약 1분에. 내릴 역 알림을 미리 볼 수 있어요',
  'en': 'Tokyo to Hamamatsucho in about a minute, with the get-off alert',
});
const demoRideNote = LocalizedText({
  'ja': '体験中：時間を早送りしています。位置情報は使わず、コインとスタンプはつきません。',
  'ko': '체험 중: 시간을 빨리 돌리고 있어요. 위치 정보를 쓰지 않고, 코인과 스탬프는 쌓이지 않아요.',
  'en': 'Demo: time runs faster. Your location is not used, and no coins or stamps are given.',
});

/// How long the demo ride lasts.
const demoRideSec = 70;

/// A ride anyone can see through to the get-off alert, anywhere and at any
/// hour: before a journey, or when no trains run in Japan. Three stops on the
/// Yamanote Line by the usual running times, sped up.
TripController demoRide(CityData tokyo, String lang, {LiveStatusBridge? bridge, DateTime Function()? clock}) {
  const line = 'tokyo.yamanote';
  final all = tokyo.line(line).stations;
  int at(String name) => all.indexWhere((id) => tokyo.station(id).name.ja == name);
  final from = at('東京'), to = at('浜松町');
  // The list may run either way round the loop.
  final forward = (to - from) % all.length <= all.length ~/ 2;
  final n = forward ? (to - from) % all.length : (from - to) % all.length;
  final route = RouteResult([
    RouteLeg(
      lineId: line,
      forward: forward,
      stationIds: [for (var i = 0; i <= n; i++) all[(from + (forward ? i : -i)) % all.length]],
    ),
  ]);
  final plan = TripPlan.build(tokyo, route, DateTime(2026, 4, 1, 10), realTrains: false);
  return TripController(
    city: tokyo,
    plan: plan,
    lang: lang,
    location: const NoLocationSource(),
    bridge: bridge,
    clock: clock,
    demo: true,
    speed: plan.totalSec / demoRideSec,
  );
}

bool _opening = false;

Future<void> openDemoRide(BuildContext context) async {
  if (_opening) return;
  _opening = true;
  try {
    final lang = langOf(context);
    final tokyo = await CityRepository().loadCity('tokyo');
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TripScreen(controller: demoRide(tokyo, lang))));
  } finally {
    _opening = false;
  }
}
