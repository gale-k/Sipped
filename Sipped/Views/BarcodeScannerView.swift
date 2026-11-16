#if os(iOS) && !targetEnvironment(macCatalyst)
import AVFoundation
import Combine
import SwiftUI
import Vision
import VisionKit

// Permission is requested only by opening this screen. No app launch, manual lookup or model
// operation accesses the camera. The same capture gate is used by native and injected test events.
@MainActor final class BarcodeScannerSession: ObservableObject {
  enum Phase: Equatable { case checking, scanning(UUID), captured(RetailBarcode), paused, unavailable(String, Bool), closed }
  @Published private(set) var phase: Phase = .checking
  @Published private(set) var validationMessage: String?
  private var gate = BarcodeCaptureGate()
  private var permissionTask: Task<Void, Never>?
  private var closed = false
  private var captureToken: UUID?
  private var stopCapture: (() -> Void)?

  func attachCamera(token: UUID, stop: @escaping () -> Void) {
    guard gate.token == token, phase == .scanning(token) else { stop(); return }
    captureToken = token
    stopCapture = stop
  }

  func detachCamera(token: UUID) {
    guard captureToken == token else { return }
    releaseCamera()
  }

  private func releaseCamera() {
    // Stop synchronously on cancellation/backgrounding instead of waiting for SwiftUI teardown.
    stopCapture?()
    stopCapture = nil
    captureToken = nil
  }

  var fixture: String? {
    #if DEBUG
    let environment = ProcessInfo.processInfo.environment
    // Injection is opt-in only inside the app's existing isolated UI-test installation.
    if environment["SIPPED_UI_TESTING"] == "1", environment["SIPPED_TEST_SESSION_ID"] != nil {
      return environment["SIPPED_TEST_SCANNER"]
    }
    #endif
    return nil
  }

  func start() {
    guard !closed else { return }
    permissionTask?.cancel()
    releaseCamera()
    let token = gate.begin()
    validationMessage = nil
    phase = .checking
    permissionTask = Task { [weak self] in
      guard let self else { return }
      if let fixture {
        switch fixture {
        case "denied": finishUnavailable("Camera access is denied. Allow Camera in Settings or enter the digits manually.", settings: true, token: token)
        case "restricted": finishUnavailable("Camera access is restricted on this device. Enter the digits manually.", settings: false, token: token)
        case "startup-failure": finishUnavailable("The camera could not start. Retry scanning or enter digits manually.", settings: false, token: token)
        case "unsupported": finishUnavailable("Native scanning is not supported on this device. Enter the digits manually.", settings: false, token: token)
        default: if gate.token == token { phase = .scanning(token) }
        }
        return
      }
      // Check hardware before requesting a permission that cannot enable scanning on this target.
      guard DataScannerViewController.isSupported else {
        finishUnavailable("Native scanning is not supported on this device. Enter the digits manually.", settings: false, token: token)
        return
      }
      let status = AVCaptureDevice.authorizationStatus(for: .video)
      let allowed: Bool
      switch status {
      case .authorized: allowed = true
      case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
      case .denied: allowed = false
      case .restricted:
        finishUnavailable("Camera access is restricted on this device. Enter the digits manually.", settings: false, token: token)
        return
      @unknown default: allowed = false
      }
      guard !Task.isCancelled, gate.token == token, !closed else { return }
      guard allowed else {
        finishUnavailable("Camera access is denied. Allow Camera in Settings or enter the digits manually.", settings: true, token: token)
        return
      }
      guard DataScannerViewController.isAvailable else {
        finishUnavailable("The camera is unavailable right now. Retry scanning or enter the digits manually.", settings: false, token: token)
        return
      }
      phase = .scanning(token)
    }
  }

  @discardableResult func receive(payload: String?, format: String, token: UUID) -> Bool {
    guard !closed, phase == .scanning(token) else { return false }
    do {
      guard let barcode = try gate.accept(payload: payload, format: format, token: token) else { return false }
      releaseCamera()
      phase = .captured(barcode)
      validationMessage = nil
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      return true
    } catch {
      // An invalid optical read does not close the gate. The next complete recognition may succeed.
      validationMessage = error.localizedDescription
      return false
    }
  }

  func finishUnavailable(_ message: String, settings: Bool = false, token: UUID) {
    guard !closed, gate.token == token else { return }
    gate.invalidate()
    releaseCamera()
    phase = .unavailable(message, settings)
  }

  func pause() {
    guard !closed else { return }
    permissionTask?.cancel()
    gate.invalidate()
    releaseCamera()
    // A reviewed selection is a detached value and needs no camera when the app becomes inactive.
    if case .captured = phase { return }
    phase = .paused
  }

  func close() {
    closed = true
    permissionTask?.cancel()
    gate.invalidate()
    releaseCamera()
    phase = .closed
  }
}

struct BarcodeScannerView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL
  @StateObject private var session = BarcodeScannerSession()
  let onCapture: (RetailBarcode) -> Void

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text("Keep one barcode centred and hold the can steady. Turn the label to reduce glare; move farther away if it will not focus.")
          switch session.phase {
          case .checking: ProgressView("Checking camera access…")
          case .scanning(let token):
            if session.fixture != nil {
              injectedControls(token: token)
            } else {
              NativeBarcodeCamera(session: session, token: token)
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("Barcode camera preview")
              Text("Tap the barcode to focus or select it. Pinch the preview to zoom. Capture pauses after one valid code.")
                .font(.subheadline)
            }
          case .captured(let barcode):
            Label("Barcode captured", systemImage: "checkmark.circle.fill")
              .accessibilityIdentifier("barcode-scanner.captured")
            Text(barcode.digits).font(.title2.monospaced()).textSelection(.enabled)
            Text(barcode.symbology?.rawValue ?? "")
            Text("Check these digits against the can. Finding saved drinks does not change your collection.")
            Button("Use barcode") {
              guard case .captured(let selected) = session.phase else { return }
              session.close()
              onCapture(selected)
              dismiss()
            }
            .buttonStyle(.borderedProminent)
            // An inherited text style must not override contrast on the filled accent button.
            .foregroundStyle(SippedThemeColor.onAccent)
            .accessibilityIdentifier("barcode-scanner.use")
            Button("Scan again") { session.start() }
              .foregroundStyle(SippedThemeColor.accentText)
          case .paused:
            Text("Scanning paused while the app was inactive.")
            Button("Resume scanning") { session.start() }
              .foregroundStyle(SippedThemeColor.accentText)
              .accessibilityIdentifier("barcode-scanner.resume")
          case .unavailable(let message, let settings):
            Text(message).accessibilityIdentifier("barcode-scanner.unavailable")
            if settings {
              Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
              }
              .foregroundStyle(SippedThemeColor.accentText)
            }
            Button("Retry scanning") { session.start() }
              .foregroundStyle(SippedThemeColor.accentText)
          case .closed: EmptyView()
          }
          if let message = session.validationMessage {
            Text(message).accessibilityIdentifier("barcode-scanner.validation")
          }
          Button("Enter digits manually") { session.close(); dismiss() }
            .foregroundStyle(SippedThemeColor.accentText)
            .accessibilityIdentifier("barcode-scanner.manual")
        }
        // Camera availability, capture review and manual fallback share the parent's resolved
        // text palette, just as the backdrop and control tint already do.
        .foregroundStyle(SippedThemeColor.primaryText)
        .padding()
      }
      .sippedScreenBackground()
      .navigationTitle("Scan barcode")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { session.close(); dismiss() }
        }
      }
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
    // App Shortcuts may bring a scene forward while presentation is settling. Camera permission
    // and capture stay behind the same active-scene gate used by the explicit scanner button.
    .onAppear { if scenePhase == .active { session.start() } else { session.pause() } }
    .onDisappear { session.close() }
    .onChange(of: scenePhase) { _, phase in
      // Remove the native controller on inactivity and require an explicit resume on return. This
      // also invalidates an outstanding permission request without reviving a cancelled screen.
      if phase != .active { session.pause() }
    }
  }

  @ViewBuilder private func injectedControls(token: UUID) -> some View {
    #if DEBUG
    Text("Injected scanner events")
    Button("Inject repeated code") {
      for _ in 0..<3 { session.receive(payload: "0012345678905", format: "EAN13", token: token) }
    }
    Button("Inject UPC-E") { session.receive(payload: "01234565", format: "UPCE", token: token) }
    Button("Inject invalid code") { session.receive(payload: "0012345678904", format: "EAN13", token: token) }
    Button("Inject unavailable") { session.finishUnavailable("The camera became unavailable. Retry or enter digits manually.", token: token) }
    Button("Cancel with delayed code") {
      // Exercise an event that was already queued when dismissal invalidated the session.
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(250))
        session.receive(payload: "0012345678905", format: "EAN13", token: token)
      }
      session.close(); dismiss()
    }
    #endif
  }
}

// This adapter only captures payload + the actual Vision symbology. Product identification and
// all persistence remain in the existing lookup/editor flow. No photos or frames are stored.
private struct NativeBarcodeCamera: UIViewControllerRepresentable {
  @ObservedObject var session: BarcodeScannerSession
  let token: UUID

  func makeCoordinator() -> Coordinator { Coordinator(session: session, token: token) }

  func makeUIViewController(context: Context) -> CameraController {
    let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .itf14])],
      qualityLevel: .accurate, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
      isPinchToZoomEnabled: true, isGuidanceEnabled: true, isHighlightingEnabled: true)
    scanner.delegate = context.coordinator
    session.attachCamera(token: token) { [weak scanner] in scanner?.stopScanning() }
    let controller = CameraController(scanner: scanner)
    controller.shouldStart = { [weak session] in session?.phase == .scanning(token) }
    controller.onFailure = { [weak session] in
      session?.finishUnavailable("The camera could not start. Retry scanning or enter digits manually.", token: token)
    }
    return controller
  }

  func updateUIViewController(_ controller: CameraController, context: Context) {}

  static func dismantleUIViewController(_ controller: CameraController, coordinator: Coordinator) {
    coordinator.session.detachCamera(token: coordinator.token)
    controller.scanner.stopScanning()
    controller.scanner.delegate = nil
    controller.onFailure = nil
    controller.shouldStart = nil
  }

  // VisionKit's controller is non-open. Containment gives us an appearance boundary for starting
  // capture after presentation, without subclassing or replacing the framework lifecycle.
  final class CameraController: UIViewController {
    let scanner: DataScannerViewController
    var onFailure: (() -> Void)?
    var shouldStart: (() -> Bool)?
    init(scanner: DataScannerViewController) {
      self.scanner = scanner
      super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { return nil }
    override func viewDidLoad() {
      super.viewDidLoad()
      addChild(scanner)
      scanner.view.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(scanner.view)
      NSLayoutConstraint.activate([
        scanner.view.topAnchor.constraint(equalTo: view.topAnchor),
        scanner.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        scanner.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        scanner.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      ])
      scanner.didMove(toParent: self)
    }
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      guard shouldStart?() == true else { return }
      do { try scanner.startScanning() } catch { onFailure?() }
    }
    override func viewWillDisappear(_ animated: Bool) {
      scanner.stopScanning()
      super.viewWillDisappear(animated)
    }
  }

  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    let session: BarcodeScannerSession
    let token: UUID
    init(session: BarcodeScannerSession, token: UUID) { self.session = session; self.token = token }

    private func capture(_ items: [RecognizedItem], scanner: DataScannerViewController) {
      for item in items {
        guard case .barcode(let code) = item else { continue }
        // Map typed framework constants explicitly; do not infer formats from digit counts or
        // depend on Vision's opaque raw strings matching our capture policy's format labels.
        let format: String
        switch code.observation.symbology {
        case .ean13: format = "EAN13"
        case .ean8: format = "EAN8"
        case .upce: format = "UPCE"
        case .itf14: format = "ITF14"
        default: continue
        }
        if session.receive(payload: code.payloadStringValue, format: format, token: token) {
          // Stop immediately in the delegate, before SwiftUI removes the preview on its next update.
          scanner.stopScanning()
          break
        }
      }
    }
    func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) { capture(items, scanner: scanner) }
    func dataScanner(_ scanner: DataScannerViewController, didUpdate items: [RecognizedItem], allItems: [RecognizedItem]) { capture(items, scanner: scanner) }
    func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) { capture([item], scanner: scanner) }
    func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
      scanner.stopScanning()
      session.finishUnavailable("The camera became unavailable. Retry scanning or enter digits manually.", token: token)
    }
  }
}
#endif
