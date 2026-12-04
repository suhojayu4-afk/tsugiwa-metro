import ActivityKit
import SwiftUI
import WidgetKit

/// The TripLive widget extension: only the trip's Live Activity (lock screen
/// banner and Dynamic Island). Started and updated by the app (AppDelegate,
/// TripLiveController); no push updates (free Apple ID builds have none).
@main
struct TripLiveBundle: WidgetBundle {
  var body: some Widget {
    TripLiveWidget()
  }
}

struct TripLiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TripLiveAttributes.self) { context in
      LockScreenTrip(s: context.state)
        .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.12))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let s = context.state
      let line = Color(argb: s.color)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          VStack(alignment: .leading, spacing: 2) {
            Text(s.phase == "arrived" ? s.dest : s.nextLabel)
              .font(.caption2)
              .foregroundColor(.white.opacity(0.6))
            Text(s.phase == "arrived" ? s.title : s.next)
              .font(.headline)
              .foregroundColor(.white)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          VStack(alignment: .trailing, spacing: 2) {
            Text(s.short)
              .font(.caption2)
              .foregroundColor(line)
            Text(s.eta, style: .time)
              .font(.headline)
              .foregroundColor(.white)
          }
          .padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 6) {
            TripBar(s: s)
              .frame(height: 12)
            Text(s.text)
              .font(.caption)
              .foregroundColor(.white.opacity(0.75))
              .lineLimit(1)
          }
          .padding(.horizontal, 6)
        }
      } compactLeading: {
        HStack(spacing: 4) {
          Image(systemName: "tram.fill")
            .foregroundColor(line)
          Text(s.next)
            .font(.caption2)
            .foregroundColor(.white)
            .lineLimit(1)
            .frame(maxWidth: 64, alignment: .leading)
        }
      } compactTrailing: {
        Text(s.short)
          .font(.caption2)
          .foregroundColor(line)
          .lineLimit(1)
          .frame(maxWidth: 56, alignment: .trailing)
      } minimal: {
        Image(systemName: "tram.fill")
          .foregroundColor(line)
      }
      .keylineTint(line)
    }
  }
}

/// The banner on the lock screen: where the trip is, the bar, the arrival.
struct LockScreenTrip: View {
  let s: TripLiveAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Circle()
          .fill(Color(argb: s.color))
          .frame(width: 10, height: 10)
        Text(s.title)
          .font(.headline)
          .foregroundColor(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        Spacer(minLength: 8)
        Text(s.eta, style: .time)
          .font(.headline.monospacedDigit())
          .foregroundColor(.white)
      }
      Text(s.text)
        .font(.subheadline)
        .foregroundColor(.white.opacity(0.8))
        .lineLimit(1)
      TripBar(s: s)
        .frame(height: 12)
      Text(s.sub)
        .font(.caption)
        .foregroundColor(.white.opacity(0.55))
        .lineLimit(1)
    }
    .padding(14)
  }
}

/// The whole trip as one rounded bar: the part travelled in each line's
/// colour, a dot at every stop, a ring at the destination.
struct TripBar: View {
  let s: TripLiveAttributes.ContentState

  var body: some View {
    GeometryReader { g in
      let w = g.size.width, h = g.size.height
      let barH = h * 0.42
      let y = (h - barH) / 2
      ZStack(alignment: .topLeading) {
        Capsule()
          .fill(Color.white.opacity(0.18))
          .frame(width: w, height: barH)
          .offset(y: y)
        // Travelled part, segment by segment in the line colours.
        ForEach(Array(segments().enumerated()), id: \.offset) { _, seg in
          Rectangle()
            .fill(seg.color)
            .frame(width: max(0, (seg.to - seg.from) * w), height: barH)
            .offset(x: seg.from * w, y: y)
        }
        .mask(Capsule().frame(width: w, height: barH).offset(y: y))
        ForEach(Array(s.stops.enumerated()), id: \.offset) { i, f in
          let last = i == s.stops.count - 1
          let d: CGFloat = last ? h : h * 0.5
          Circle()
            .strokeBorder(last ? Color(argb: s.color) : Color.clear, lineWidth: last ? 2.5 : 0)
            .background(Circle().fill(f <= s.progress + 0.0001 && !last ? Color.white : Color.white.opacity(last ? 1 : 0.45)))
            .frame(width: d, height: d)
            .offset(x: min(max(0, f * w - d / 2), w - d), y: (h - d) / 2)
        }
      }
    }
  }

  private func segments() -> [(from: Double, to: Double, color: Color)] {
    guard s.stops.count > 1 else {
      return [(0, s.progress, Color(argb: s.color))]
    }
    var out: [(Double, Double, Color)] = []
    for i in 0..<(s.stops.count - 1) {
      let a = s.stops[i], b = min(s.stops[i + 1], s.progress)
      if b <= a { break }
      let c = i < s.colors.count ? Color(argb: s.colors[i]) : Color(argb: s.color)
      out.append((a, b, c))
    }
    return out
  }
}

extension Color {
  /// From Flutter's Color.toARGB32().
  init(argb: Int) {
    let v = UInt32(truncatingIfNeeded: argb)
    self.init(
      .sRGB,
      red: Double((v >> 16) & 0xFF) / 255,
      green: Double((v >> 8) & 0xFF) / 255,
      blue: Double(v & 0xFF) / 255,
      opacity: v >> 24 == 0 ? 1 : Double(v >> 24) / 255
    )
  }
}
