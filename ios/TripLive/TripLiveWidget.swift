import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

/// The TripLive widget extension: the trip's Live Activity (lock screen
/// banner and Dynamic Island), started and updated by the app (AppDelegate,
/// TripLiveController; no push updates, free Apple ID builds have none), and
/// the three home-screen widgets (HomeWidgets.swift).
///
/// The app's pixel mini train (mini_car_*.png, stripe in the line colour)
/// rides a short window of the line: the stop just passed, the next few,
/// moved by the GPS estimate on every update. On arrival the island opens by
/// itself (an alert update) and the lock-screen card turns the line colour.
@main
struct TripLiveBundle: WidgetBundle {
  var body: some Widget {
    TripLiveWidget()
    MyStationHomeWidget()
    BoardHomeWidget()
    NextHomeWidget()
  }
}

typealias TripState = TripLiveAttributes.ContentState

private let yellow = Color(red: 1, green: 0.84, blue: 0.36)
private let grey = Color(white: 0.62)
private let night = Color(red: 0.08, green: 0.09, blue: 0.12)

struct TripLiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TripLiveAttributes.self) { context in
      LockScreenTrip(s: context.state)
        .activityBackgroundTint(context.state.arrived ? Color(argb: context.state.color) : night)
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let s = context.state
      let line = Color(argb: s.color)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          ExpandedLeading(s: s)
        }
        DynamicIslandExpandedRegion(.trailing) {
          ExpandedTrailing(s: s)
        }
        DynamicIslandExpandedRegion(.bottom) {
          ExpandedBottom(s: s)
        }
      } compactLeading: {
        MiniRail(s: s)
          .frame(width: 50, height: 22)
      } compactTrailing: {
        CompactTrailing(s: s)
      } minimal: {
        MinimalRing(s: s)
      }
      .keylineTint(s.soon || s.arrived ? yellow : line)
    }
  }
}

// MARK: - Pixel train

/// One 42×17 pixel car: the body, and its stripe painted in [color].
struct PixelCar: View {
  let name: String
  let color: Color

  var body: some View {
    ZStack {
      sprite(name)
        .resizable()
        .interpolation(.none)
      sprite(name + "_stripe")
        .renderingMode(.template)
        .resizable()
        .interpolation(.none)
        .foregroundColor(color)
    }
  }

  private func sprite(_ name: String) -> Image {
    Image(uiImage: UIImage(named: name) ?? UIImage())
  }
}

/// [cars] cars, nose on the right, [height] points tall.
struct PixelTrain: View {
  let color: Color
  var cars = 2
  let height: CGFloat

  static func width(cars: Int, height: CGFloat) -> CGFloat {
    let car = height * 42 / 17
    return car * CGFloat(cars) - height / 17 * CGFloat(cars - 1)
  }

  var body: some View {
    HStack(spacing: -height / 17) {
      ForEach(0..<cars, id: \.self) { i in
        PixelCar(name: i == cars - 1 ? "mini_car_lead" : "mini_car_mid", color: color)
          .frame(width: height * 42 / 17, height: height)
      }
    }
  }
}

// MARK: - Compact / minimal

/// Compact leading: a tiny rail, the train rolling toward the next stop.
struct MiniRail: View {
  let s: TripState

  var body: some View {
    GeometryReader { g in
      let w = g.size.width, h = g.size.height
      let line = Color(argb: s.color)
      let th: CGFloat = 9
      let tw = PixelTrain.width(cars: 1, height: th)
      let ring = w - 4
      let f = s.arrived ? 1 : s.segFrac
      let nose = tw + (ring - 5 - tw) * CGFloat(f)
      let y = h * 0.72
      ZStack(alignment: .topLeading) {
        Capsule()
          .fill(Color.white.opacity(0.25))
          .frame(width: w, height: 1.6)
          .offset(y: y - 0.8)
        Capsule()
          .fill(line)
          .frame(width: max(0, nose - 2), height: 1.8)
          .offset(y: y - 0.9)
        Circle()
          .fill(Color.black)
          .overlay(Circle().strokeBorder(s.soon || s.arrived ? yellow : .white, lineWidth: 1.4))
          .frame(width: 7, height: 7)
          .offset(x: ring - 3.5, y: y - 3.5)
        PixelTrain(color: line, cars: 1, height: th)
          .offset(x: nose - tw, y: y + 0.5 - th)
      }
      .animation(.easeInOut(duration: 1.2), value: f)
    }
  }
}

/// Compact trailing: the next stop, then 「14駅 · 1分」 or a yellow 「まもなく」.
struct CompactTrailing: View {
  let s: TripState

  var body: some View {
    VStack(alignment: .trailing, spacing: 0) {
      Text(s.arrived ? s.dest : s.next)
        .font(.system(size: 11, weight: .bold))
        .foregroundColor(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(s.arrived ? s.lArrived : (s.soon ? s.lSoon : "\(s.stopsText) · \(s.minText)"))
        .font(.system(size: 9.5, weight: .bold))
        .foregroundColor(s.soon || s.arrived ? yellow : Color(argb: s.color))
        .lineLimit(1)
    }
    .frame(maxWidth: 72, alignment: .trailing)
  }
}

/// Minimal (another app shares the island): stops left in a progress ring.
struct MinimalRing: View {
  let s: TripState

  var body: some View {
    ZStack {
      Circle()
        .stroke(Color.white.opacity(0.2), lineWidth: 2.5)
      Circle()
        .trim(from: 0, to: s.progress)
        .stroke(Color(argb: s.color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        .rotationEffect(.degrees(-90))
      if s.arrived {
        Image(systemName: "checkmark")
          .font(.system(size: 10, weight: .heavy))
          .foregroundColor(yellow)
      } else {
        Text("\(s.stopsLeft)")
          .font(.system(size: 11, weight: .bold))
          .foregroundColor(.white)
      }
    }
    .padding(1)
  }
}

// MARK: - Expanded

struct Pill: View {
  let text: String
  let fg: Color
  let bg: Color

  var body: some View {
    Text(text)
      .font(.system(size: 11, weight: .bold))
      .foregroundColor(fg)
      .lineLimit(1)
      .padding(.horizontal, 7)
      .padding(.vertical, 2)
      .background(Capsule().fill(bg))
  }
}

struct ExpandedLeading: View {
  let s: TripState

  var body: some View {
    let line = Color(argb: s.color)
    VStack(alignment: .leading, spacing: 2) {
      if s.arrived {
        Pill(text: s.lBadge, fg: .white, bg: line)
      } else {
        Text(s.nextLabel)
          .font(.caption2)
          .foregroundColor(grey)
        HStack(spacing: 6) {
          Text(s.next)
            .font(.system(size: 19, weight: .bold))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
          Pill(
            text: s.soon ? s.lSoon : s.minText,
            fg: s.soon ? .black : .white,
            bg: s.soon ? yellow : line
          )
        }
      }
    }
    .padding(.leading, 6)
  }
}

struct ExpandedTrailing: View {
  let s: TripState

  var body: some View {
    Group {
      if s.arrived {
        Image(systemName: "sparkles")
          .font(.system(size: 20, weight: .bold))
          .foregroundColor(yellow)
      } else {
        VStack(alignment: .trailing, spacing: 0) {
          Text(s.lRemain)
            .font(.caption2)
            .foregroundColor(grey)
          HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(s.stopsLeft)")
              .font(.system(size: 26, weight: .bold))
              .contentTransition(.numericText(countsDown: true))
            Text(s.lUnit)
              .font(.system(size: 12, weight: .bold))
          }
          .foregroundColor(.white)
        }
      }
    }
    .padding(.trailing, 6)
  }
}

struct ExpandedBottom: View {
  let s: TripState

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      if s.arrived {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text(s.dest)
            .font(.system(size: 26, weight: .heavy))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
          Text(s.lArrivedLine)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.white.opacity(0.85))
            .lineLimit(1)
        }
        WindowRail(s: s)
          .frame(height: 30)
        Text(s.lGetOff)
          .font(.system(size: 11, weight: .bold))
          .foregroundColor(yellow)
      } else {
        WindowRail(s: s)
          .frame(height: 32)
        HStack {
          Text(s.text)
            .lineLimit(1)
          Spacer(minLength: 6)
          Text(s.sub)
            .fontWeight(.semibold)
            .lineLimit(1)
        }
        .font(.system(size: 10))
        .foregroundColor(grey)
      }
    }
    .padding(.horizontal, 6)
  }
}

// MARK: - The line window

/// The stop just passed on the left, the next ones evenly spaced, 「+10」 for
/// the rest; the two-car pixel train between them at the GPS fraction.
/// [inverse]: on the line-coloured arrival card the travelled rail is white.
struct WindowRail: View {
  let s: TripState
  var inverse = false

  var body: some View {
    GeometryReader { g in
      let n = max(2, s.stops.count)
      let span = min(3, n - 1)
      let line = inverse ? Color.white : Color(argb: s.color)
      let th: CGFloat = 12
      let tw = PixelTrain.width(cars: 2, height: th)
      let lead = tw + 4
      let cur = s.arrived ? n - 1 : min(max(0, s.current), n - 2)
      let i0 = max(0, min(cur, n - 1 - span))
      let rest = n - 1 - (i0 + span)
      let w = g.size.width - lead - (rest > 0 ? 22 : 6)
      let step = w / CGFloat(span)
      let f = s.arrived ? 0 : s.segFrac
      let nose = lead + (CGFloat(cur - i0) + CGFloat(f)) * step
      let y: CGFloat = 13
      ZStack(alignment: .topLeading) {
        Rectangle()
          .fill(Color.white.opacity(inverse ? 0.35 : 0.22))
          .frame(width: lead + w + (rest > 0 ? 10 : 0), height: 2.2)
          .offset(y: y - 1.1)
        Rectangle()
          .fill(line)
          .frame(width: max(0, nose), height: 2.6)
          .offset(y: y - 1.3)
        ForEach(Array(i0...(i0 + span)), id: \.self) { k in
          RailStop(
            s: s,
            kind: kind(k, cur: cur, last: n - 1),
            name: label(k, cur: cur, last: n - 1)
          )
          .offset(x: lead + CGFloat(k - i0) * step - 42, y: y - 10)
        }
        if rest > 0 {
          Text("+\(rest)")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundColor(grey)
            .offset(x: lead + w + 12, y: y - 7)
        }
        PixelTrain(color: Color(argb: s.color), cars: 2, height: th)
          .offset(x: nose - tw, y: y + 1.5 - th)
      }
      .animation(.easeInOut(duration: 1.5), value: f)
    }
  }

  private func kind(_ k: Int, cur: Int, last: Int) -> RailStop.Kind {
    if k == last { return s.arrived ? .reached : .end }
    if !s.arrived && k == cur + 1 { return .next }
    return k <= cur ? .passed : .ahead
  }

  /// Names only where they are known: the stop passed, the next, the end.
  private func label(_ k: Int, cur: Int, last: Int) -> String? {
    if k == last { return s.dest }
    if s.arrived { return nil }
    if k == cur { return s.cur }
    if k == cur + 1 { return s.next }
    return nil
  }
}

/// One stop on the window: a dot (ring for the next stop and the end, a
/// yellow halo once reached) and its name under it. 84 points wide, the dot
/// at x = 42, y = 10.
struct RailStop: View {
  enum Kind { case passed, next, ahead, end, reached }

  let s: TripState
  let kind: Kind
  let name: String?

  var body: some View {
    let big = kind == .next || kind == .end || kind == .reached
    let r: CGFloat = big ? 4.6 : 3
    let strong = kind == .next || kind == .reached
    let isEnd = kind == .end || kind == .reached
    VStack(spacing: 1) {
      ZStack {
        if kind == .reached {
          Circle()
            .strokeBorder(yellow, lineWidth: 1.4)
            .frame(width: r * 2 + 6, height: r * 2 + 6)
        }
        Circle()
          .fill(fill)
          .overlay(Circle().strokeBorder(ring, lineWidth: isEnd ? 2.2 : 2))
          .frame(width: r * 2, height: r * 2)
      }
      .frame(width: 20, height: 20)
      Text(name ?? " ")
        .font(.system(size: 9.5, weight: strong ? .bold : .regular))
        .foregroundColor(strong ? .white : grey)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(width: 84)
  }

  private var fill: Color {
    switch kind {
    case .next: return .black
    case .ahead: return grey
    default: return .white
    }
  }

  private var ring: Color {
    switch kind {
    case .end, .reached: return Color(argb: s.color)
    case .next: return .white
    default: return .clear
    }
  }
}

// MARK: - Lock screen

/// The banner on the lock screen: line and arrival time, the next stop with
/// its minutes, the line window; on arrival a big line-coloured card.
struct LockScreenTrip: View {
  let s: TripState

  var body: some View {
    let line = Color(argb: s.color)
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Circle()
          .fill(s.arrived ? Color.white : line)
          .frame(width: 9, height: 9)
        Text(s.sub)
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(.white.opacity(0.8))
          .lineLimit(1)
        Spacer(minLength: 6)
        if s.arrived {
          Image(systemName: "sparkles")
            .foregroundColor(yellow)
        } else {
          Pill(text: s.stopsText, fg: night, bg: .white)
        }
      }
      if s.arrived {
        Text(s.dest)
          .font(.system(size: 30, weight: .heavy))
          .foregroundColor(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        Text("\(s.lArrivedLine) · \(s.lGetOff)")
          .font(.system(size: 14, weight: .bold))
          .foregroundColor(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      } else {
        HStack(spacing: 8) {
          Text("\(s.nextLabel) \(s.next)")
            .font(.system(size: 21, weight: .bold))
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
          Pill(
            text: s.soon ? s.lSoon : s.minText,
            fg: s.soon ? .black : .white,
            bg: s.soon ? yellow : line
          )
        }
      }
      WindowRail(s: s, inverse: s.arrived)
        .frame(height: 32)
    }
    .padding(14)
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
