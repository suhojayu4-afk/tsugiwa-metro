part of 'settings_screen.dart';

const _options = {
  'island': LocalizedText({"ja": "ダイナミックアイランド", "ko": "다이내믹 아일랜드", "en": "Dynamic Island"}),
  'islandNote': LocalizedText({
    "ja": "次の追跡から、ロック画面のライブアクティビティにも反映されます。",
    "ko": "다음 추적부터 잠금 화면 실시간 현황에도 함께 적용돼요.",
    "en": "Starting with your next trip, this also applies to the Live Activity on your Lock Screen.",
  }),
  'voice': LocalizedText({"ja": "イヤホン降車案内", "ko": "이어폰 하차 안내", "en": "Earphone Stop Alerts"}),
  'voiceNote': LocalizedText({
    "ja": "イヤホン接続時、降車駅のひとつ前と到着時に音声でお知らせします。",
    "ko": "이어폰이 연결되어 있으면 하차 한 정거장 전과 도착할 때 음성으로 알려 드려요.",
    "en": "With earphones connected, you'll hear a voice alert one stop before yours and when you arrive.",
  }),
  'vibration': LocalizedText({"ja": "スロットの振動", "ko": "슬롯 진동", "en": "Slot Haptics"}),
  'music': LocalizedText({"ja": "スロットの音楽", "ko": "슬롯 음악", "en": "Slot Music"}),
  'fare': LocalizedText({"ja": "運賃の基準", "ko": "요금 기준", "en": "Fare Basis"}),
  'fareNote': LocalizedText({
    "ja": "鳥取県内で運賃表がある区間のみ、大人片道の目安運賃を表示します。特急は自由席特急料金を含みます。実際の運賃は駅でご確認ください。",
    "ko": "돗토리 안에서 요금표가 있는 구간만 성인 편도 예상 운임을 보여 드려요. 특급은 자유석 추가 요금을 포함해요. 실제 요금은 역에서 확인해 주세요.",
    "en": "Estimated adult one-way fares are shown only for routes within Tottori that have a fare table. Limited express fares include the non-reserved seat surcharge. Please check the actual fare at the station.",
  }),
  'diag': LocalizedText({"ja": "ウィジェット診断", "ko": "위젯 진단", "en": "Widget Diagnostics"}),
  'shared': LocalizedText({"ja": "ウィジェットのストレージ", "ko": "위젯 저장소", "en": "Widget Storage"}),
  'installed': LocalizedText({"ja": "設置済みウィジェット", "ko": "설치된 위젯", "en": "Installed Widgets"}),
  'data': LocalizedText({"ja": "案内データ", "ko": "안내 데이터", "en": "Trip Data"}),
  'unknown': LocalizedText({"ja": "確認できません", "ko": "확인 불가", "en": "Unknown"}),
  'feedback': LocalizedText({"ja": "ご意見を送る", "ko": "의견 보내기", "en": "Send Feedback"}),
  'review': LocalizedText({"ja": "レビューを書く", "ko": "리뷰 남기기", "en": "Write a Review"}),
  'stats': LocalizedText({"ja": "利用統計", "ko": "사용 통계", "en": "Usage Stats"}),
  'rides': LocalizedText({"ja": "保存した乗車記録", "ko": "저장된 승차 기록", "en": "Saved Rides"}),
  'stamps': LocalizedText({"ja": "集めた駅スタンプ", "ko": "수집한 역 스탬프", "en": "Station Stamps Collected"}),
  'unavailable': LocalizedText({"ja": "今は開けません", "ko": "지금 열 수 없어요", "en": "Can't open right now"}),
  'ready': LocalizedText({"ja": "正常", "ko": "정상", "en": "OK"}),
  'missing': LocalizedText({"ja": "なし", "ko": "없음", "en": "Missing"}),
};
String _option(String key, String lang) => _options[key]!.of(lang);

Widget _toggle(String lang, DeviceSetting setting, IconData icon) => ValueListenableBuilder<bool>(
  valueListenable: setting,
  builder: (context, on, _) => _Row(
    key: ValueKey(setting.key),
    label: _option(setting.id, lang),
    sub: _options['${setting.id}Note']?.of(lang),
    value: (on ? _on : _off).of(lang),
    icon: icon,
    onTap: setting.toggle,
  ),
);

Future<void> _details(BuildContext context, String title, String body) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    backgroundColor: PixelColors.card,
    title: PixelText(title, size: 20),
    content: SingleChildScrollView(
      child: SelectableText(body, style: TextStyle(color: PixelColors.ink, height: 1.6)),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(MaterialLocalizations.of(c).okButtonLabel))],
  ),
);

Future<void> _openExternal(BuildContext context, Uri uri, String lang) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // Leave a selectable address on phones without a mail client.
  }
  if (context.mounted) {
    await _details(context, _option('unavailable', lang), uri.scheme == 'mailto' ? supportContact : uri.toString());
  }
}

Future<void> _stats(BuildContext context, String lang) async {
  final store = Services.my;
  if (!store.loaded) await store.load();
  if (!context.mounted) return;
  await _details(
    context,
    _option('stats', lang),
    [
      '${_option("rides", lang)}   ${store.trips.length}',
      '${_option("stamps", lang)}   ${store.stamps.length}',
    ].join('\n'),
  );
}

Future<void> _diagnose(BuildContext context, String lang) async {
  Map<String, dynamic>? data;
  try {
    data = await const MethodChannel('tsugiwa/widget').invokeMapMethod<String, dynamic>('diagnostics');
  } on PlatformException {
    // A widget may be unavailable on an unsigned build.
  } on MissingPluginException {
    // No widget support on this device.
  }
  if (!context.mounted) return;
  String status(String key) => _option(switch (data?[key]) {
    true => 'ready',
    false => 'missing',
    _ => 'unknown',
  }, lang);
  await _details(
    context,
    _option('diag', lang),
    [
      '${_option("installed", lang)}   ${data?["installed"] ?? _option("unknown", lang)}',
      '${_option("shared", lang)}   ${status("shared")}',
      '${_option("data", lang)}   ${status("data")}',
      if (data?['installed'] == 0) '\n${AppLocalizations.of(context).widgetManual}',
    ].join('\n'),
  );
}
