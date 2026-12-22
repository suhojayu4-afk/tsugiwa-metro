import ActivityKit
import AVFoundation
import Flutter
import UIKit
import UserNotifications
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let ok = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // Set before launch finishes so a tap that started the app is delivered.
    TsugiwaNative.shared.installNoticeDelegate()
    return ok
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TsugiwaNative") {
      TsugiwaNative.shared.attach(registrar)
    }
  }
}

/// The iPhone side of the app's own channels; names, methods and arguments
/// are the same as android/.../MainActivity.kt so the Dart side is shared.
///
///  - "tsugiwa/live": lastTrainAlarm / lastTrainAlarmOff / ensureNotificationPermission
///    (終電アラーム daily, 始発アラーム once; local notifications at a clock time
///    in Japan), and the trip on the lock screen / in the Dynamic Island:
///    start / update / end (a Live Activity, TripLiveController; drawn by the
///    TripLive widget extension, ios/TripLive).
///  - "tsugiwa/sound": play / stop (departure melodies, arrival sound).
///  - "tsugiwa/monthly": schedule / cancel / takeOpenMy, and "openMy" back to
///    Dart when the 月間乗車レポート notice is tapped.
final class TsugiwaNative: NSObject, UNUserNotificationCenterDelegate {
  static let shared = TsugiwaNative()

  private static let monthlyId = "tsugiwa.monthly"
  private static let reportHour = 9

  private let tokyo: TimeZone =
    TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 9 * 3600) ?? TimeZone.current
  private var registrar: FlutterPluginRegistrar?
  private var monthlyChannel: FlutterMethodChannel?
  private var player: AVAudioPlayer?
  private lazy var speech: AVSpeechSynthesizer = {
    let synth = AVSpeechSynthesizer()
    synth.usesApplicationAudioSession = false
    NotificationCenter.default.addObserver(self, selector: #selector(audioRouteChanged(_:)),
      name: AVAudioSession.routeChangeNotification, object: nil)
    return synth
  }()

  private var headphonesActive: Bool {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    return !outputs.isEmpty && outputs.allSatisfy {
      switch $0.portType {
      case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: return true
      default: return false
      }
    }
  }

  @objc private func audioRouteChanged(_ note: Notification) {
    DispatchQueue.main.async {
      if !self.headphonesActive { self.speech.stopSpeaking(at: .immediate) }
    }
  }

  private func announce(_ args: [String: Any]) {
    guard args["speak"] as? Bool == true, headphonesActive,
      let title = args["title"] as? String, let text = args["text"] as? String else { return }
    let line = AVSpeechUtterance(string: title + ". " + text)
    let locales = ["ja": "ja-JP", "ko": "ko-KR", "en": "en-US"]
    line.voice = AVSpeechSynthesisVoice(language: locales[args["lang"] as? String ?? "ja"] ?? "ja-JP")
    speech.stopSpeaking(at: .immediate)
    speech.speak(line)
  }
  private var openMyPending = false

  private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

  private var tokyoCalendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tokyo
    return cal
  }

  private static func alarmId(_ slot: String) -> String {
    return slot == "first" ? "tsugiwa.alarm.first" : "tsugiwa.alarm.last"
  }

  func installNoticeDelegate() {
    center.delegate = self
  }

  func attach(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    let messenger = registrar.messenger()

    let live = FlutterMethodChannel(name: "tsugiwa/live", binaryMessenger: messenger)
    live.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleLive(call, result: result)
    }

    let sound = FlutterMethodChannel(name: "tsugiwa/sound", binaryMessenger: messenger)
    sound.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleSound(call, result: result)
    }

    let monthly = FlutterMethodChannel(name: "tsugiwa/monthly", binaryMessenger: messenger)
    monthlyChannel = monthly
    monthly.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleMonthly(call, result: result)
    }

    let widget = FlutterMethodChannel(name: "tsugiwa/widget", binaryMessenger: messenger)
    widget.setMethodCallHandler { call, result in
      TsugiwaWidgetStore.handle(call, result: result)
    }
  }

  // MARK: - tsugiwa/live (train alarms)

  private func handleLive(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "lastTrainAlarm":
      let slot = args["slot"] as? String ?? "last"
      let minute = (args["minute"] as? NSNumber)?.intValue ?? 0
      let title = args["title"] as? String ?? ""
      let text = args["text"] as? String ?? ""
      // Asked here, when an alarm is turned on (never at launch). After the
      // first answer iOS does not ask again.
      center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
        DispatchQueue.main.async {
          self.scheduleAlarm(slot: slot, minute: minute, title: title, text: text)
          result(nil)
        }
      }
    case "lastTrainAlarmOff":
      let slot = args["slot"] as? String ?? "last"
      center.removePendingNotificationRequests(withIdentifiers: [TsugiwaNative.alarmId(slot)])
      result(nil)
    case "ensureNotificationPermission":
      // Only reports; the question itself comes with lastTrainAlarm.
      center.getNotificationSettings { settings in
        let status = settings.authorizationStatus
        let ok = status == .authorized || status == .provisional || status == .ephemeral
        DispatchQueue.main.async { result(ok) }
      }
    case "start":
      // A trip begins: ask once for notifications, so "next stop is yours"
      // and "arrived" can be shown while the app is in the background.
      center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
        DispatchQueue.main.async { result(nil) }
      }
      // And the trip on the lock screen / in the Dynamic Island.
      if #available(iOS 16.2, *), !args.isEmpty {
        if args["liveActivity"] as? Bool == false {
          TripLiveController.shared.clearAll()
        } else {
          TripLiveController.shared.start(args)
        }
      }
    case "alert":
      announce(args)
      // "Next stop is yours" / "arrived": shown at once, also on the lock screen.
      let kind = args["kind"] as? String ?? "approaching"
      // With the trip on the lock screen, the alert goes to it: the Dynamic
      // Island opens by itself (others: the banner lights up), with a sound.
      if #available(iOS 16.2, *),
        TripLiveController.shared.alert(
          kind: kind, title: args["title"] as? String ?? "", text: args["text"] as? String ?? "")
      {
        result(nil)
        return
      }
      let content = UNMutableNotificationContent()
      content.title = args["title"] as? String ?? ""
      content.body = args["text"] as? String ?? ""
      content.sound = UNNotificationSound.default
      content.threadIdentifier = "tsugiwa.trip"
      let request = UNNotificationRequest(identifier: "tsugiwa.trip." + kind, content: content, trigger: nil)
      center.add(request) { _ in }
      result(nil)
    case "update":
      if #available(iOS 16.2, *), !args.isEmpty, args["liveActivity"] as? Bool != false {
        TripLiveController.shared.update(args)
      }
      result(nil)
    case "end":
      // The trip is over: its notices and its live view leave the lock screen.
      center.removeDeliveredNotifications(withIdentifiers: ["tsugiwa.trip.approaching"])
      if #available(iOS 16.2, *) {
        TripLiveController.shared.end(args.isEmpty ? nil : args)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// "last" repeats every day at [minute] (Japan clock time, 0..1439);
  /// "first" rings once at its next coming. The same slot replaces itself.
  private func scheduleAlarm(slot: String, minute: Int, title: String, text: String) {
    let id = TsugiwaNative.alarmId(slot)
    center.removePendingNotificationRequests(withIdentifiers: [id])

    let cal = tokyoCalendar
    let now = Date()
    let m = ((minute % 1440) + 1440) % 1440
    var comps = cal.dateComponents([.year, .month, .day], from: now)
    comps.hour = m / 60
    comps.minute = m % 60
    comps.second = 0
    guard var fire = cal.date(from: comps) else { return }
    if fire.timeIntervalSince(now) <= 1 {
      guard let next = cal.date(byAdding: .day, value: 1, to: fire) else { return }
      fire = next
    }

    let content = UNMutableNotificationContent()
    content.title = title
    content.body = text
    content.sound = UNNotificationSound.default
    content.threadIdentifier = "tsugiwa.alarm"

    let trigger: UNNotificationTrigger
    if slot == "first" {
      trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
    } else {
      // The phone's own clock time for that moment (the same in Japan).
      let local = Calendar.current.dateComponents([.hour, .minute], from: fire)
      trigger = UNCalendarNotificationTrigger(dateMatching: local, repeats: true)
    }
    let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    center.add(request) { _ in }
  }

  // MARK: - tsugiwa/sound

  private func handleSound(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "play":
      let args = call.arguments as? [String: Any] ?? [:]
      guard let asset = args["asset"] as? String else {
        result(nil)
        return
      }
      let force = (args["force"] as? Bool) ?? false
      do {
        try play(asset: asset, force: force)
        result(nil)
      } catch {
        result(FlutterError(code: "sound", message: error.localizedDescription, details: nil))
      }
    case "stop":
      stopSound()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Plays a Flutter asset. Polite like Android: "ambient" is muted by the
  /// silent switch; a preview the user asked for ([force]) plays anyway.
  private func play(asset: String, force: Bool) throws {
    stopSound()
    guard let registrar = registrar else { return }
    let key = registrar.lookupKey(forAsset: asset)
    guard let path = Bundle.main.path(forResource: key, ofType: nil) else { return }
    let session = AVAudioSession.sharedInstance()
    if force {
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
    } else {
      try session.setCategory(.ambient, mode: .default, options: [])
    }
    try session.setActive(true)
    let p = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
    p.prepareToPlay()
    p.play()
    player = p
  }

  private func stopSound() {
    player?.stop()
    player = nil
  }

  // MARK: - tsugiwa/monthly (月間乗車レポート)

  private func handleMonthly(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "schedule":
      let months = args["months"] as? [String] ?? []
      let titles = args["titles"] as? [String] ?? []
      let text = args["text"] as? String ?? ""
      scheduleMonthly(months: months, titles: titles, text: text)
      result(nil)
    case "cancel":
      center.removePendingNotificationRequests(withIdentifiers: [TsugiwaNative.monthlyId])
      result(nil)
    case "takeOpenMy":
      let open = openMyPending
      openMyPending = false
      result(open)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The next 1st of a month, 9:00 in Tokyo, only when the month before it
  /// had a ride. Dart sends this again on every start and trip-log change,
  /// so the following month is set while the user is riding. Never asks
  /// for permission itself (that comes with the train alarms).
  private func scheduleMonthly(months: [String], titles: [String], text: String) {
    center.removePendingNotificationRequests(withIdentifiers: [TsugiwaNative.monthlyId])

    let cal = tokyoCalendar
    let now = Date()
    var comps = cal.dateComponents([.year, .month], from: now)
    comps.day = 1
    comps.hour = TsugiwaNative.reportHour
    comps.minute = 0
    comps.second = 0
    guard var at = cal.date(from: comps) else { return }
    if at.timeIntervalSince(now) <= 1 {
      guard let next = cal.date(byAdding: .month, value: 1, to: at) else { return }
      at = next
    }
    guard let prev = cal.date(byAdding: .month, value: -1, to: at) else { return }
    let year = cal.component(.year, from: prev)
    let month = cal.component(.month, from: prev)
    let key = "\(year)-" + (month < 10 ? "0\(month)" : "\(month)")
    guard months.contains(key), month >= 1, month <= titles.count else { return }

    let content = UNMutableNotificationContent()
    content.title = titles[month - 1]
    content.body = text
    content.sound = UNNotificationSound.default
    content.threadIdentifier = "tsugiwa.monthly"

    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSince(now)), repeats: false)
    let request = UNNotificationRequest(identifier: TsugiwaNative.monthlyId, content: content, trigger: trigger)
    center.add(request) { _ in }
  }

  /// The monthly notice was tapped: open MY now if Dart is listening,
  /// otherwise when it asks with "takeOpenMy".
  private func openMy() {
    openMyPending = true
    guard let channel = monthlyChannel else { return }
    channel.invokeMethod("openMy", arguments: nil) { [weak self] reply in
      // No Dart handler yet (cold start): leave it for "takeOpenMy".
      if let r = reply as? NSObject, r === FlutterMethodNotImplemented { return }
      self?.openMyPending = false
    }
  }

  // MARK: - UNUserNotificationCenterDelegate

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    // Show the alarms even while the app is open.
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.notification.request.identifier == TsugiwaNative.monthlyId {
      DispatchQueue.main.async { self.openMy() }
    }
    completionHandler()
  }
}

// MARK: - tsugiwa/widget (home-screen widgets)

/// Saves what the app drew for the home-screen widgets into the App Group
/// folder the TripLive extension reads (ios/TripLive/HomeWidgets.swift), then
/// asks WidgetKit to redraw. Same methods as Android's MainActivity:
/// pictures (MY駅, per time of day), nextArt (board / band / next-train
/// pictures), info (texts and service window), weather, pin (iPhone cannot
/// add a widget for the user: false, the app explains how).
enum TsugiwaWidgetStore {
  static let group = "group.jp.tsugiwa.tsugiwaMetro"

  static var folder: URL? {
    guard
      let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    let dir = base.appendingPathComponent("widget", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "diagnostics":
      let dir = folder
      let file = dir?.appendingPathComponent("info.json")
      let hasInfo = file.map { FileManager.default.isReadableFile(atPath: $0.path) } ?? false
      let values: [String: Any] = ["shared": dir != nil, "data": hasInfo]
      if #available(iOS 14.0, *) {
        WidgetCenter.shared.getCurrentConfigurations { response in
          DispatchQueue.main.async {
            var report = values
            if case .success(let configs) = response { report["installed"] = configs.count }
            result(report)
          }
        }
      } else {
        result(values)
      }
    case "pictures", "nextArt":
      let prefix = call.method == "pictures" ? "my_" : "next_"
      var files: [String: Data] = [:]
      for (k, v) in args {
        if let d = v as? FlutterStandardTypedData { files[prefix + k] = d.data }
      }
      DispatchQueue.global(qos: .utility).async {
        if prefix == "next_", let dir = folder,
          let old = try? FileManager.default.contentsOfDirectory(atPath: dir.path)
        {
          for name in old where name.hasPrefix("next_") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
          }
        }
        for (name, data) in files { write(data, to: "\(name).png") }
        reload()
      }
      result(nil)
    case "info":
      var clean: [String: Any] = [:]
      for (k, v) in args where JSONSerialization.isValidJSONObject([k: v]) { clean[k] = v }
      if let data = try? JSONSerialization.data(withJSONObject: clean) { write(data, to: "info.json") }
      reload()
      result(nil)
    case "weather":
      write(Data(((args["text"] as? String) ?? "").utf8), to: "weather.txt")
      reload()
      result(nil)
    case "pin":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func write(_ data: Data, to name: String) {
    guard let url = folder?.appendingPathComponent(name) else { return }
    try? data.write(to: url, options: .atomic)
  }

  private static func reload() {
    if #available(iOS 14.0, *) {
      DispatchQueue.main.async { WidgetCenter.shared.reloadAllTimelines() }
    }
  }
}


// MARK: - The trip as a Live Activity

/// The one trip on the lock screen and in the Dynamic Island. Updated by the
/// app while it runs (it keeps running in the background on a trip, for the
/// location); no push updates.
@available(iOS 16.2, *)
final class TripLiveController {
  static let shared = TripLiveController()
  private var activity: Activity<TripLiveAttributes>?
  /// The last state sent, for alerts (which change only a few fields).
  private var last: [String: Any] = [:]
  private var arrived = false

  func clearAll() {
    activity = nil
    last = [:]
    arrived = false
    for old in Activity<TripLiveAttributes>.activities {
      Task { await old.end(nil, dismissalPolicy: .immediate) }
    }
  }

  func start(_ a: [String: Any]) {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    clearAll()
    last = a
    let attributes = TripLiveAttributes(endLabel: a["endLabel"] as? String ?? "")
    let content = ActivityContent(state: TripLiveAttributes.ContentState(a), staleDate: nil)
    activity = try? Activity.request(attributes: attributes, content: content, pushType: nil)
  }

  func update(_ a: [String: Any]) {
    guard let activity else {
      start(a)
      return
    }
    last = a
    let content = ActivityContent(state: TripLiveAttributes.ContentState(a), staleDate: nil)
    Task { await activity.update(content) }
  }

  /// "approaching" (one stop before the end, or a change) and "arrived" as an
  /// alert update: the island expands with a sound. Arrived turns the views
  /// into the big arrival card. False when no activity is showing.
  func alert(kind: String, title: String, text: String) -> Bool {
    guard let activity else { return false }
    var a = last
    if kind == "arrived" {
      a["phase"] = "arrived"
      a["soon"] = false
      a["stopsLeft"] = 0
      a["progress"] = 1.0
      a["segFrac"] = 0.0
      arrived = true
      last = a
    } else {
      a["soon"] = true
    }
    let content = ActivityContent(state: TripLiveAttributes.ContentState(a), staleDate: nil)
    let alert = AlertConfiguration(
      title: LocalizedStringResource(stringLiteral: title),
      body: LocalizedStringResource(stringLiteral: text),
      sound: .default
    )
    Task { await activity.update(content, alertConfiguration: alert) }
    return true
  }

  /// Arrived ([a] = the last state, or the arrival card an alert made): it
  /// stays a few minutes; stopped: gone at once.
  func end(_ a: [String: Any]?) {
    guard let activity else { return }
    self.activity = nil
    let closing = a ?? (arrived ? last : nil)
    let content = closing.map { ActivityContent(state: TripLiveAttributes.ContentState($0), staleDate: nil) }
    let policy: ActivityUIDismissalPolicy = closing == nil ? .immediate : .after(Date().addingTimeInterval(5 * 60))
    Task { await activity.end(content, dismissalPolicy: policy) }
  }
}
