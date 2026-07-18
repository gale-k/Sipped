import SwiftUI

#if canImport(UIKit)
import UIKit

// SwiftUI scenePhase can report more than one iPad window as active. This zero-sized bridge marks
// the scene whose real UIWindow became key so untargeted notification routes choose user focus.
struct SippedSceneFocusReporter: UIViewRepresentable {
  let didBecomeFocused: () -> Void

  func makeUIView(context: Context) -> FocusReportingView {
    FocusReportingView(didBecomeFocused: didBecomeFocused)
  }

  func updateUIView(_ view: FocusReportingView, context: Context) {
    view.didBecomeFocused = didBecomeFocused
  }

  final class FocusReportingView: UIView {
    var didBecomeFocused: () -> Void
    private var observer: NSObjectProtocol?

    init(didBecomeFocused: @escaping () -> Void) {
      self.didBecomeFocused = didBecomeFocused
      super.init(frame: .zero)
      isUserInteractionEnabled = false
      accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      installObserver()
    }

    private func installObserver() {
      if let observer { NotificationCenter.default.removeObserver(observer) }
      guard let window else { return }
      if window.isKeyWindow {
        // `didMoveToWindow` can run inside SwiftUI's representable update. Report initial focus on
        // the next run-loop turn so the inbox publication never rebuilds NavigationStack mid-pass.
        DispatchQueue.main.async { [weak self, weak window] in
          guard let self, let window, self.window === window, window.isKeyWindow else { return }
          self.didBecomeFocused()
        }
      }
      observer = NotificationCenter.default.addObserver(
        forName: UIWindow.didBecomeKeyNotification,
        object: window,
        queue: .main
      ) { [weak self] _ in
        self?.didBecomeFocused()
      }
    }

    deinit {
      if let observer { NotificationCenter.default.removeObserver(observer) }
    }
  }
}

#elseif canImport(AppKit)
import AppKit

// macOS keeps several app windows active simultaneously, so key-window notifications provide the
// focus signal that scenePhase alone cannot distinguish.
struct SippedSceneFocusReporter: NSViewRepresentable {
  let didBecomeFocused: () -> Void

  func makeNSView(context: Context) -> FocusReportingView {
    FocusReportingView(didBecomeFocused: didBecomeFocused)
  }

  func updateNSView(_ view: FocusReportingView, context: Context) {
    view.didBecomeFocused = didBecomeFocused
  }

  final class FocusReportingView: NSView {
    var didBecomeFocused: () -> Void
    private var observer: NSObjectProtocol?

    init(didBecomeFocused: @escaping () -> Void) {
      self.didBecomeFocused = didBecomeFocused
      super.init(frame: .zero)
      setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      installObserver()
    }

    private func installObserver() {
      if let observer { NotificationCenter.default.removeObserver(observer) }
      guard let window else { return }
      if window.isKeyWindow {
        // AppKit may attach this representable during SwiftUI's update pass as well. Deferring the
        // first focus signal avoids publishing observable route state during that pass.
        DispatchQueue.main.async { [weak self, weak window] in
          guard let self, let window, self.window === window, window.isKeyWindow else { return }
          self.didBecomeFocused()
        }
      }
      observer = NotificationCenter.default.addObserver(
        forName: NSWindow.didBecomeKeyNotification,
        object: window,
        queue: .main
      ) { [weak self] _ in
        self?.didBecomeFocused()
      }
    }

    deinit {
      if let observer { NotificationCenter.default.removeObserver(observer) }
    }
  }
}
#endif
