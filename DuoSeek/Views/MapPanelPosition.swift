import SwiftUI

/// Only the toolbar observes per-frame measurements. Camera commands keep using
/// the destination detent so that selecting a hotel frames it immediately.
@MainActor @Observable
final class MapPanelPosition {
  var coveredHeight: CGFloat?
}

struct MapControlsPosition: ViewModifier {
  static let panelGap: CGFloat = 36
  static let columnHeight: CGFloat = 190
  static let fadeDistance: CGFloat = 52

  let panel: MapPanelPosition
  let availableHeight: CGFloat
  let safeBottom: CGFloat
  let minimumBottom: CGFloat
  let horizontal: Bool

  func body(content: Content) -> some View {
    let covered = panel.coveredHeight ?? availableHeight + safeBottom
    let bottom = max(minimumBottom, covered + Self.panelGap) - safeBottom
    let travel = max(0, availableHeight - (horizontal ? 46 : Self.columnHeight))
    let room = travel - bottom
    let visibility = min(1, max(0, room / Self.fadeDistance))
    if visibility > 0 {
      content
        .padding(.trailing, 18)
        .offset(y: -bottom)
        .opacity(visibility)
        .transition(.identity)
        .transaction { $0.animation = nil }
    }
  }
}

/// UIKit can lay out the final sheet bounds before it animates its position.
/// Read the visible top edge in the window, including any interactive drag.
struct MapPanelPositionReader: UIViewRepresentable {
  let position: MapPanelPosition

  func makeUIView(context: Context) -> Probe {
    let probe = Probe()
    probe.isUserInteractionEnabled = false
    probe.position = position
    return probe
  }

  func updateUIView(_ probe: Probe, context: Context) {
    probe.resumeIfNeeded()
  }

  final class Probe: UIView {
    weak var position: MapPanelPosition?
    private var stopUpdates: (() -> Void)?
    private var lastMovement: CFTimeInterval = 0

    override func didMoveToWindow() {
      super.didMoveToWindow()
      stopUpdates?()
      stopUpdates = nil
      guard window != nil else { return }
      if #available(iOS 18.0, *) {
        // Observe existing UI updates when idle. A Core Animation transition
        // needs additional samples only while its presentation is catching up.
        let link = UIUpdateLink(view: self) { [weak self] link, _ in
          link.requiresContinuousUpdates = self?.measure() ?? false
        }
        link.isEnabled = true
        stopUpdates = { link.isEnabled = false }
      } else {
        resumeIfNeeded()
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      resumeIfNeeded()
    }

    func resumeIfNeeded() {
      if #available(iOS 18.0, *) { return }
      guard window != nil else { return }
      lastMovement = CACurrentMediaTime()
      guard stopUpdates == nil else { return }
      let link = CADisplayLink(target: self, selector: #selector(step))
      link.add(to: .main, forMode: .common)
      stopUpdates = { link.invalidate() }
    }

    @objc private func step() {
      if measure() { lastMovement = CACurrentMediaTime() }
      if CACurrentMediaTime() - lastMovement > 0.25 {
        stopUpdates?()
        stopUpdates = nil
      }
    }

    private func measure() -> Bool {
      guard let window, let position, bounds.height > 0,
        let visible = layer.presentation(), let screen = window.layer.presentation()
      else { return false }
      // During direct manipulation, use the touch update from this frame.
      // After release the model already contains the final resting position.
      let target = convert(bounds.origin, to: window).y
      let presented = visible.convert(visible.bounds.origin, to: screen).y
      let tracking = RunLoop.current.currentMode == .tracking
      let top = tracking && abs(target - presented) < 60 ? target : presented
      guard top.isFinite else { return false }
      let height = max(0, window.bounds.maxY - top)
      let changed = position.coveredHeight.map { abs($0 - height) > 0.1 } ?? true
      if changed { position.coveredHeight = height }
      return changed || abs(target - presented) > 0.5
    }
  }
}
