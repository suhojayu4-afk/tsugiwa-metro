import SwiftUI
import UIKit
import WidgetKit

/// Home-screen widgets for iPhone, the same three as on Android:
///  - MY駅 (the user's station picture + today's band),
///  - 地下鉄案内 (the departure board),
///  - つぎの電車 (the next-train strip, one picture per hour).
///
/// The app draws every picture in Dart (lib/platform/next_widget_art.dart,
/// HomeWidgetSync) and saves them through "tsugiwa/widget" into the shared
/// App Group folder (AppDelegate, TsugiwaWidgetStore). Here each widget only
/// picks the picture for now in Japan, hour by hour, so it stays right
/// between app launches.
enum WidgetShared {
  static let group = "group.jp.tsugiwa.tsugiwaMetro"

  static var folder: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
      .appendingPathComponent("widget", isDirectory: true)
  }

  static func image(_ name: String) -> UIImage? {
    guard let url = folder?.appendingPathComponent("\(name).png"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return UIImage(data: data)
  }

  /// "info.json": the texts and the service window the app sent ("info").
  static func info() -> [String: Any] {
    guard let url = folder?.appendingPathComponent("info.json"),
      let data = try? Data(contentsOf: url),
      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    return obj
  }

  static var tokyo: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 9 * 3600)!
    return cal
  }

  /// Same split as the app (DayPart): day 5–16, evening 16–19, night.
  static func part(_ date: Date) -> String {
    let h = tokyo.component(.hour, from: date)
    if h >= 5 && h < 16 { return "day" }
    if h >= 16 && h < 19 { return "evening" }
    return "night"
  }

  /// "Open the app once" in the phone's language.
  static var emptyText: String {
    let lang = Locale.preferredLanguages.first ?? "ja"
    if lang.hasPrefix("ko") { return "앱에서 자주 타는 경로를 정하면\n여기에 나와요" }
    if lang.hasPrefix("en") { return "Set your usual route\nin the app" }
    return "アプリでいつものルートを\n決めるとここに出ます"
  }
}

struct PictureEntry: TimelineEntry {
  let date: Date
}

/// One entry per hour (Japan time) for the next day: each widget chooses
/// its picture for that hour.
struct HourlyProvider: TimelineProvider {
  func placeholder(in context: Context) -> PictureEntry { PictureEntry(date: Date()) }

  func getSnapshot(in context: Context, completion: @escaping (PictureEntry) -> Void) {
    completion(PictureEntry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<PictureEntry>) -> Void) {
    let now = Date()
    let cal = WidgetShared.tokyo
    var entries = [PictureEntry(date: now)]
    if let hourStart = cal.dateInterval(of: .hour, for: now)?.start {
      for k in 1...24 {
        if let d = cal.date(byAdding: .hour, value: k, to: hourStart) { entries.append(PictureEntry(date: d)) }
      }
    }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

private let ink = Color(red: 0.08, green: 0.09, blue: 0.12)

/// The widget's own background (iOS 17 asks for containerBackground).
private extension View {
  @ViewBuilder
  func widgetBackground(_ color: Color) -> some View {
    if #available(iOS 17.0, *) {
      self.containerBackground(for: .widget) { color }
    } else {
      self.background(color)
    }
  }
}

private struct EmptyWidget: View {
  var body: some View {
    VStack(spacing: 6) {
      Text("つぎは Metro").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
      Text(WidgetShared.emptyText)
        .font(.system(size: 11))
        .multilineTextAlignment(.center)
        .foregroundColor(Color(white: 0.75))
    }
    .padding(10)
  }
}

/// A pixel picture shown whole, sharp (no smoothing), centred.
private struct Pixels: View {
  let image: UIImage
  var fill = false
  var body: some View {
    Image(uiImage: image)
      .resizable()
      .interpolation(.none)
      .aspectRatio(contentMode: fill ? .fill : .fit)
  }
}

// MARK: - MY駅

struct MyStationHomeView: View {
  let entry: PictureEntry

  var body: some View {
    let part = WidgetShared.part(entry.date)
    let info = WidgetShared.info()
    let hasRoute = !((info["route"] as? String) ?? "").isEmpty
    return Group {
      if let scene = WidgetShared.image("my_\(part)") {
        GeometryReader { geo in
          ZStack(alignment: .bottom) {
            Pixels(image: scene, fill: true)
              .frame(width: geo.size.width, height: geo.size.height)
              .clipped()
            if hasRoute, let band = WidgetShared.image("next_band_\(part)") {
              Pixels(image: band, fill: true)
                .frame(width: geo.size.width, height: geo.size.width * band.size.height / max(1, band.size.width))
                .clipped()
            } else if let weather = info["weather"] as? String, !weather.isEmpty {
              Text(weather)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.45))
            }
          }
          .overlay(alignment: .topLeading) {
            Text(dateText(entry.date))
              .font(.system(size: 11, weight: .bold, design: .monospaced))
              .foregroundColor(.white)
              .shadow(color: .black.opacity(0.7), radius: 1, x: 0, y: 1)
              .padding(8)
          }
        }
      } else {
        EmptyWidget()
      }
    }
    .widgetBackground(ink)
  }

  private func dateText(_ date: Date) -> String {
    let f = DateFormatter()
    f.timeZone = WidgetShared.tokyo.timeZone
    f.locale = Locale(identifier: Locale.preferredLanguages.first ?? "ja")
    f.setLocalizedDateFormatFromTemplate("MdE")
    return f.string(from: date)
  }
}

struct MyStationHomeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "TsugiwaMyStation", provider: HourlyProvider()) { entry in
      MyStationHomeView(entry: entry)
    }
    .configurationDisplayName("MY駅")
    .description("つぎは Metro")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabledIfAvailable()
  }
}

// MARK: - 地下鉄案内

struct BoardHomeView: View {
  let entry: PictureEntry

  var body: some View {
    let info = WidgetShared.info()
    let hasRoute = !((info["route"] as? String) ?? "").isEmpty
    return Group {
      if hasRoute, let board = WidgetShared.image("next_board_\(WidgetShared.part(entry.date))") {
        Pixels(image: board)
      } else {
        EmptyWidget()
      }
    }
    .widgetBackground(ink)
  }
}

struct BoardHomeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "TsugiwaBoard", provider: HourlyProvider()) { entry in
      BoardHomeView(entry: entry)
    }
    .configurationDisplayName("地下鉄案内")
    .description("つぎは Metro")
    .supportedFamilies([.systemMedium])
    .contentMarginsDisabledIfAvailable()
  }
}

// MARK: - つぎの電車

struct NextHomeView: View {
  let entry: PictureEntry

  var body: some View {
    let info = WidgetShared.info()
    let hasRoute = !((info["route"] as? String) ?? "").isEmpty
    return Group {
      if hasRoute, let art = picture(info) {
        Pixels(image: art)
      } else {
        EmptyWidget()
      }
    }
    .widgetBackground(ink)
  }

  /// "full_h<hour>" while trains run (Japan time, service day from 04:00),
  /// "full_end" after the last one.
  private func picture(_ info: [String: Any]) -> UIImage? {
    let cal = WidgetShared.tokyo
    let hour = cal.component(.hour, from: entry.date)
    let m = hour * 60 + cal.component(.minute, from: entry.date)
    let sm = m < 240 ? m + 1440 : m
    let first = (info["firstMin"] as? NSNumber)?.intValue ?? -1
    let last = (info["lastMin"] as? NSNumber)?.intValue ?? -1
    let running = first < 0 || (sm >= first && sm <= last)
    if running {
      return WidgetShared.image("next_full_h\(hour)") ?? WidgetShared.image("next_full_h12")
    }
    return WidgetShared.image("next_full_end")
  }
}

struct NextHomeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "TsugiwaNext", provider: HourlyProvider()) { entry in
      NextHomeView(entry: entry)
    }
    .configurationDisplayName("つぎの電車")
    .description("つぎは Metro")
    .supportedFamilies([.systemMedium])
    .contentMarginsDisabledIfAvailable()
  }
}

private extension WidgetConfiguration {
  /// The pictures go edge to edge (iOS 17 adds margins by default).
  func contentMarginsDisabledIfAvailable() -> some WidgetConfiguration {
    if #available(iOSApplicationExtension 17.0, *) {
      return self.contentMarginsDisabled()
    } else {
      return self
    }
  }
}
