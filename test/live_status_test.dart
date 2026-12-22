
import 'package:flutter/services.dart';
import 'package:tsugiwa_metro/features/settings/app_look.dart';
import 'package:tsugiwa_metro/platform/melody_player.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

LiveStatus status(int left, {String lang = 'ja'}) => LiveStatus(
  currentStation: '秋葉原',
  nextStation: '御徒町',
  destination: '上野',
  remainingStops: left,
  eta: DateTime(2026, 11, 17, 17, 44),
  progress: 0.5,
  lineColor: const Color(0xFF80C241),
  atStation: false,
  lineLabel: '山手線 内回り',
  lang: lang,
  currentIndex: 2,
  stopFractions: const [0, 0.3, 0.6, 1],
  segmentColors: const [Color(0xFF80C241), Color(0xFF80C241), Color(0xFFFF9500)],
);

void main() {
  testWidgets('Live Activity and headphone settings are independent of stop notifications', (tester) async {
    const channel = MethodChannel('tsugiwa/live');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      AppLook.island.value = true;
      AppLook.voice.value = false;
    });
    AppLook.island.value = false;
    AppLook.voice.value = true;
    final bridge = MethodChannelLiveStatusBridge();
    await bridge.start(status(2));
    await bridge.update(status(1));
    await bridge.alert(LivePhase.last, status(1, lang: 'ko'));
    await bridge.alertTransfer('A', 'B', status(1));
    await bridge.end(status(0));
    for (final call in calls.where((c) => c.method == 'start' || c.method == 'update')) {
      expect(call.arguments['liveActivity'], false);
    }
    final alerts = calls.where((c) => c.method == 'alert').toList();
    expect(alerts.first.arguments['speak'], true);
    expect(alerts.first.arguments['lang'], 'ko');
    expect(alerts.last.arguments['speak'], isNull);
  });
  test('wording follows the distance: far → near → last stop → arrived', () {
    String title(int left) => MethodChannelLiveStatusBridge.payload(status(left))['title'] as String;
    expect(title(6), '上野まで あと6駅');
    expect(title(2), 'あと2駅で 上野');
    expect(title(1), 'つぎは 上野');
    expect(title(0), '上野に到着');
    expect(MethodChannelLiveStatusBridge.payload(status(6))['text'], 'いま 秋葉原 → つぎ 御徒町');
  });

  test('payload carries the bar layout and line colours for the native view', () {
    final p = MethodChannelLiveStatusBridge.payload(status(3));
    expect(p['stops'], [0, 0.3, 0.6, 1]);
    expect(p['colors'], [0xFF80C241, 0xFF80C241, 0xFFFF9500]);
    expect(p['phase'], 'far');
    expect(p['sub'], '山手線 内回り · 17:44着');
    expect(p['short'], 'あと3駅');
  });

  test('the train between stops: fraction, minutes, chip, まもなく, 到着!', () {
    LiveStatus at(double progress, {int left = 2, String lang = 'ja'}) => LiveStatus(
      currentStation: '秋葉原',
      nextStation: '御徒町',
      destination: '上野',
      remainingStops: left,
      eta: DateTime(2026, 11, 17, 17, 44),
      progress: progress,
      lineColor: const Color(0xFF80C241),
      atStation: false,
      lang: lang,
      currentIndex: 1,
      stopFractions: const [0, 0.3, 0.6, 1],
    );
    final now = DateTime(2026, 11, 17, 17, 33); // 11 min to the end
    final mid = MethodChannelLiveStatusBridge.payload(at(0.45), now: now);
    expect(mid['segFrac'], closeTo(0.5, 1e-9));
    expect(mid['minText'], '3分'); // 0.15 of the 0.55 left = 180 s
    expect(mid['soon'], false);
    expect(mid['chip'], '2駅');
    expect(mid['cur'], '秋葉原');

    final soon = MethodChannelLiveStatusBridge.payload(at(0.59), now: now);
    expect(soon['soon'], true);
    expect(soon['chip'], 'まもなく');
    expect(MethodChannelLiveStatusBridge.payload(at(0.59, lang: 'ko'), now: now)['chip'], '곧 도착!');

    final done = MethodChannelLiveStatusBridge.payload(at(1, left: 0, lang: 'ko'), now: now);
    expect(done['chip'], '도착!');
    expect(done['soon'], false);
    expect(done['lArrivedLine'], '에 도착했어요');
  });

  test('Korean and English texts', () {
    expect(MethodChannelLiveStatusBridge.payload(status(2, lang: 'ko'))['title'], '2역 뒤 上野');
    expect(MethodChannelLiveStatusBridge.payload(status(1, lang: 'en'))['title'], 'Next: 上野');
  });

  testWidgets('stop-alert chimes play distinct sounds and respect sound setting', (tester) async {
    const channel = MethodChannel('tsugiwa/sound');
    final played = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'play') played.add(call.arguments['asset'] as String);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      AppLook.sound.value = true;
    });
    const player = MelodyPlayer();
    AppLook.sound.value = true;
    player.alert(arrived: false);
    player.alert(arrived: true);
    AppLook.sound.value = false;
    player.alert(arrived: true);
    await tester.pump();
    expect(played, [MelodyPlayer.approachAlertSound, MelodyPlayer.arriveAlertSound]);
  });
}
