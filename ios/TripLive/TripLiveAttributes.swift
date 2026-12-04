import ActivityKit
import Foundation

/// A trip on the lock screen and in the Dynamic Island (Live Activity).
/// Compiled into both the app (which starts and updates it) and the TripLive
/// widget extension (which draws it). The state comes from the Dart side's
/// MethodChannelLiveStatusBridge.payload (lib/platform/live_status_bridge.dart).
@available(iOS 16.1, *)
struct TripLiveAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    /// 「あと3駅で 米子」 and 「博労町 → 東山公園」, localized in Dart.
    var title: String
    var text: String
    /// Line and arrival time, e.g. 「山陰本線 · 18:37着」.
    var sub: String
    /// 「あと3駅」 (empty once arrived).
    var short: String
    /// The next stop and its label (「つぎは」).
    var next: String
    var nextLabel: String
    var dest: String
    /// far / near / last / arrived.
    var phase: String
    /// Whole trip, 0 → 1.
    var progress: Double
    /// Where each stop sits on the bar (0 → 1) and each segment's colour (ARGB).
    var stops: [Double]
    var colors: [Int]
    /// The line ridden now (ARGB).
    var color: Int
    var eta: Date
  }

  /// 「終了」, the button label (kept for when the activity gets one).
  var endLabel: String
}

@available(iOS 16.1, *)
extension TripLiveAttributes.ContentState {
  /// From the channel's arguments (a missing value never stops the trip).
  init(_ a: [String: Any]) {
    func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
    title = a["title"] as? String ?? ""
    text = a["text"] as? String ?? ""
    sub = a["sub"] as? String ?? ""
    short = a["short"] as? String ?? ""
    next = a["next"] as? String ?? ""
    nextLabel = a["nextLabel"] as? String ?? ""
    dest = a["dest"] as? String ?? ""
    phase = a["phase"] as? String ?? "far"
    progress = min(1, max(0, num(a["progress"])))
    stops = (a["stops"] as? [Any] ?? []).map { num($0) }
    colors = (a["colors"] as? [Any] ?? []).map { Int(num($0)) }
    color = Int(num(a["color"]))
    eta = Date(timeIntervalSince1970: num(a["eta"]) / 1000)
  }
}
