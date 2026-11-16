import SwiftUI

#if canImport(UIKit)
import UIKit

// This scene-local, weak window probe lets queued shortcuts wait for any existing sheet/editor,
// including nested presentations owned outside RootView. It never dismisses an unsaved workflow.
@MainActor final class SippedRoutePresentationGate {
  weak var window: UIWindow?

  var isReady: Bool {
    guard let window, window.windowScene?.activationState == .foregroundActive else { return false }
    return window.rootViewController.map { !hasPresentation($0) } ?? false
  }

  private func hasPresentation(_ controller: UIViewController) -> Bool {
    // SwiftUI can present from a child navigation/tab host rather than the window's root host.
    // Traversing the entire containment tree also covers a form opened from a pushed detail.
    controller.presentedViewController != nil || controller.isBeingPresented || controller.isBeingDismissed
      || controller.children.contains(where: hasPresentation)
  }
}

struct SippedRoutePresentationProbe: UIViewRepresentable {
  let gate: SippedRoutePresentationGate
  func makeUIView(context: Context) -> ProbeView { ProbeView(gate: gate) }
  func updateUIView(_ view: ProbeView, context: Context) { gate.window = view.window }

  final class ProbeView: UIView {
    let gate: SippedRoutePresentationGate
    init(gate: SippedRoutePresentationGate) {
      self.gate = gate
      super.init(frame: .zero)
      isUserInteractionEnabled = false
      accessibilityElementsHidden = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    override func didMoveToWindow() { super.didMoveToWindow(); gate.window = window }
  }
}
#elseif canImport(AppKit)
import AppKit

@MainActor final class SippedRoutePresentationGate {
  weak var window: NSWindow?

  var isReady: Bool {
    guard let window, window.isVisible, NSApp.isActive else { return false }
    return window.attachedSheet == nil && window.contentViewController.map { !hasPresentation($0) } == true
  }

  private func hasPresentation(_ controller: NSViewController) -> Bool {
    controller.presentedViewControllers?.isEmpty == false || controller.children.contains(where: hasPresentation)
  }
}

struct SippedRoutePresentationProbe: NSViewRepresentable {
  let gate: SippedRoutePresentationGate
  func makeNSView(context: Context) -> ProbeView { ProbeView(gate: gate) }
  func updateNSView(_ view: ProbeView, context: Context) { gate.window = view.window }

  final class ProbeView: NSView {
    let gate: SippedRoutePresentationGate
    init(gate: SippedRoutePresentationGate) {
      self.gate = gate
      super.init(frame: .zero)
      setAccessibilityElement(false)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); gate.window = window }
  }
}
#endif
