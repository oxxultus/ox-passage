import SwiftUI

enum PassageMotion {
  static func sidebar(closing: Bool, reduced: Bool) -> Animation? {
    reduced ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: closing ? 0.24 : 0.32)
  }
  static func page(reduced: Bool) -> AnyTransition {
    if reduced { return .opacity.animation(.easeOut(duration: 0.1)) }
    return .asymmetric(
      insertion: .opacity.combined(with: .offset(y: 7)).animation(
        .timingCurve(0.22, 1, 0.36, 1, duration: 0.26)),
      removal: .opacity.animation(.easeOut(duration: 0.12)))
  }
}

private struct LoadingTransition: ViewModifier {
  let loading: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced
  func body(content: Content) -> some View {
    content.animation(reduced ? nil : .easeOut(duration: 0.14), value: loading)
  }
}

extension View {
  func revealWhenLoaded(_ loading: Bool) -> some View {
    modifier(LoadingTransition(loading: loading))
  }
}

/// Placeholder shapes have no example addresses, actions or accessible private text.
struct LoadingSkeleton: View {
  enum Layout { case metrics, sidebar, profiles, pendingRow, profile, devices, ranges }
  let layout: Layout
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.scenePhase) private var phase

  init(_ layout: Layout) { self.layout = layout }

  var body: some View {
    let paused = reduced || phase != .active
    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: paused)) { context in
      let t = context.date.timeIntervalSinceReferenceDate
      shapes.foregroundStyle(Color.primary.opacity(paused ? 0.095 : 0.095 + 0.027 * cos(t * 4)))
    }
    .allowsHitTesting(false)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(layout == .ranges ? "대역 확인 중" : "프로필 확인 중")
    .transition(.opacity)
  }

  private func bar(_ width: CGFloat, _ height: CGFloat = 11) -> some View {
    RoundedRectangle(cornerRadius: min(height / 2, 8)).frame(width: width, height: height)
  }
  private func row(_ i: Int, compact: Bool = false) -> some View {
    HStack(spacing: compact ? 11 : 16) {
      bar(compact ? 18 : 41, compact ? 18 : 41)
      VStack(alignment: .leading, spacing: 8) {
        bar([94, 72, 108][i])
        bar(65, 8)
      }
      Spacer()
      if !compact {
        bar(85)
        Spacer()
        bar(65)
      }
    }.frame(height: compact ? 48 : 76).padding(.horizontal, compact ? 10 : 22)
  }
  @ViewBuilder private var shapes: some View {
    switch layout {
    case .metrics:
      HStack(spacing: 0) {
        ForEach(0..<3, id: \.self) { _ in
          VStack(alignment: .leading, spacing: 14) {
            bar(78, 12)
            bar(35, 21)
          }
          .padding(.leading, 22).frame(maxWidth: .infinity, alignment: .leading)
        }
      }.frame(height: 104).panel()
    case .sidebar:
      VStack(alignment: .leading, spacing: 4) {
        bar(54, 10).padding(.leading, 8).frame(height: 28)
        ForEach(0..<2, id: \.self) { i in row(i, compact: true) }
      }.padding(.top, 15)
    case .profiles:
      VStack(spacing: 0) {
        ForEach(0..<2, id: \.self) { i in row(i) }
      }.padding(.vertical, 6).panel()
    case .pendingRow:
      row(0)
    case .profile:
      VStack(alignment: .leading, spacing: 24) {
        ForEach(0..<3, id: \.self) { _ in
          HStack {
            bar(98)
            Spacer()
            bar(130)
          }
        }
      }.padding(24)
    case .devices:
      VStack(alignment: .leading, spacing: 26) {
        row(0).frame(height: 112).panel()
        bar(80, 14)
        VStack(spacing: 0) { ForEach(0..<3, id: \.self) { i in row(i) } }.panel()
      }
    case .ranges:
      VStack(alignment: .leading, spacing: 24) {
        bar(160, 15)
        ForEach(0..<2, id: \.self) { _ in
          HStack(spacing: 22) {
            bar(92)
            bar(126)
            Capsule().frame(height: 10)
          }
        }
      }.padding(26).panel()
    }
  }
}
