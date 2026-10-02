import AVFoundation
import Combine
import SwiftUI

#if os(macOS)
import AppKit
#endif

@MainActor
final class VoiceNoteSessionController: NSObject, ObservableObject, AVAudioRecorderDelegate,
  AVAudioPlayerDelegate {
  enum RecordingState: Equatable {
    case idle
    case recording
    case preparing
    case interrupted(String)
  }

  @Published private(set) var recordingState: RecordingState = .idle
  @Published private(set) var elapsed: TimeInterval = 0
  @Published private(set) var isPlaying = false
  @Published private(set) var playbackTime: TimeInterval = 0
  @Published private(set) var playbackDuration: TimeInterval = 0
  @Published var message: String?

  var onRecordingPrepared: ((CanVoiceNotePolicy.PreparedRecording) -> Void)?

  // Saving or replacing must wait until the captured file has passed the background decoder.
  var isBusy: Bool { recordingState == .recording || recordingState == .preparing }

  private var recorder: AVAudioRecorder?
  private var player: AVAudioPlayer?
  private var timerTask: Task<Void, Never>?
  private var playbackTimerTask: Task<Void, Never>?
  private var preparationTask: Task<Void, Never>?
  private var preparationID: UUID?
  private var recordingURL: URL?
  private var playbackURL: URL?
  private let permissionRequest: (() async -> Bool)?

  // Tests can supply a deterministic permission result without opening the system prompt. The
  // production path leaves this nil and always consults the platform's current microphone status.
  init(permissionRequest: (() async -> Bool)? = nil) {
    self.permissionRequest = permissionRequest
    super.init()
    purgeAbandonedTemporaryFiles()
    #if os(iOS)
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(audioInterrupted(_:)),
      name: AVAudioSession.interruptionNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(audioRouteChanged(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )
    #endif
  }

  deinit {
    timerTask?.cancel()
    playbackTimerTask?.cancel()
    preparationTask?.cancel()
    if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
    if let playbackURL { try? FileManager.default.removeItem(at: playbackURL) }
  }

  func startRecording() async {
    guard !isBusy else { return }
    stopPlayback()
    guard await requestMicrophonePermission() else {
      message = "Microphone access is needed only to record a private voice note. You can enable it in System Settings."
      return
    }
    do {
      #if os(iOS)
      try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .spokenAudio,
                                                       options: [.defaultToSpeaker])
      try AVAudioSession.sharedInstance().setActive(true)
      #endif
      let url = try temporaryURL(prefix: "recording")
      recordingURL = url
      let settings: [String: Any] = [
        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
        AVSampleRateKey: 44_100,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 96_000,
        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
      ]
      let recorder = try AVAudioRecorder(url: url, settings: settings)
      recorder.delegate = self
      recorder.isMeteringEnabled = true
      guard recorder.prepareToRecord(), recorder.record(forDuration: CanVoiceNotePolicy.maximumDuration)
      else { throw CanVoiceNoteError.corruptRecording }
      self.recorder = recorder
      elapsed = 0
      recordingState = .recording
      startTimer()
    } catch {
      message = error.localizedDescription
      discardTemporaryRecording()
    }
  }

  func stopRecording(interruptionMessage: String? = nil) {
    guard recordingState == .recording else { return }
    // AVAudioRecorder.currentTime is only valid while recording. Capture it before stop() closes
    // the file, and keep the timer value as a fallback for a recorder that reports zero at the
    // final callback on a physical device.
    let duration = Self.resolvedRecordingDuration(
      recorderCurrentTime: recorder?.currentTime ?? 0,
      elapsed: elapsed
    )
    // AVAudioRecorder normally calls its delegate from stop(). Detaching first keeps the manual
    // path from finalising the same temporary file a second time in that callback.
    recorder?.delegate = nil
    recorder?.stop()
    finishRecording(interruptionMessage: interruptionMessage, capturedDuration: duration)
  }

  func play(_ value: CanVoiceNoteValue) {
    guard let data = value.playableData else { return }
    do {
      if let player {
        guard player.play() else { throw CanVoiceNoteError.corruptRecording }
        isPlaying = true
        startPlaybackTimer()
        return
      }
      stopPlayback()
      let url = try temporaryURL(prefix: "playback")
      try data.write(to: url, options: [.atomic])
      playbackURL = url
      let player = try AVAudioPlayer(contentsOf: url)
      player.delegate = self
      guard player.prepareToPlay(), player.play() else { throw CanVoiceNoteError.corruptRecording }
      self.player = player
      isPlaying = true
      playbackTime = 0
      playbackDuration = player.duration
      startPlaybackTimer()
    } catch {
      message = error.localizedDescription
      stopPlayback()
    }
  }

  func pausePlayback() {
    player?.pause()
    playbackTime = player?.currentTime ?? playbackTime
    isPlaying = false
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
  }

  func restartPlayback(_ value: CanVoiceNoteValue) {
    guard let player else {
      play(value)
      return
    }
    player.currentTime = 0
    playbackTime = 0
    if player.play() {
      isPlaying = true
      startPlaybackTimer()
    }
  }

  func seekPlayback(to time: TimeInterval) {
    guard let player else { return }
    player.currentTime = min(max(0, time), player.duration)
    playbackTime = player.currentTime
  }

  func stopPlayback() {
    playbackTimerTask?.cancel()
    playbackTimerTask = nil
    player?.stop()
    player = nil
    isPlaying = false
    playbackTime = 0
    playbackDuration = 0
    if let playbackURL { try? FileManager.default.removeItem(at: playbackURL) }
    playbackURL = nil
  }

  func cancelAll() {
    // Invalidate the completion as well as cancelling its worker: a decoder can finish just as
    // the editor closes, and that obsolete result must never replace the person's saved note.
    preparationID = nil
    preparationTask?.cancel()
    preparationTask = nil
    if recordingState == .recording {
      recorder?.delegate = nil
      recorder?.stop()
    }
    discardTemporaryRecording()
    stopPlayback()
  }

  nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder,
                                                    successfully flag: Bool) {
    let recorderID = ObjectIdentifier(recorder)
    Task { @MainActor in
      // A queued delegate callback from a discarded recorder cannot finalise a newer session.
      guard let current = self.recorder, ObjectIdentifier(current) == recorderID else { return }
      if flag {
        finishRecording(
          interruptionMessage: nil,
          capturedDuration: elapsed
        )
      }
      else {
        message = "Recording stopped before a playable voice note could be made."
        discardTemporaryRecording()
      }
    }
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in stopPlayback() }
  }

  private func finishRecording(
    interruptionMessage: String?,
    capturedDuration: TimeInterval? = nil
  ) {
    timerTask?.cancel()
    timerTask = nil
    elapsed = Self.resolvedRecordingDuration(
      recorderCurrentTime: 0,
      elapsed: elapsed,
      capturedDuration: capturedDuration
    )
    recorder = nil
    deactivateRecordingSession()
    guard let url = recordingURL else { return }
    recordingURL = nil
    recordingState = .preparing
    let requestID = UUID()
    preparationID = requestID
    preparationTask = Task { [weak self] in
      // This task owns the closed recorder file until decoding finishes, including cancellation.
      defer { try? FileManager.default.removeItem(at: url) }
      do {
        let recording = try await CanVoiceNotePolicy.prepareRecording(at: url)
        guard !Task.isCancelled, let self, self.preparationID == requestID else { return }
        self.preparationID = nil
        self.preparationTask = nil
        self.recordingState = interruptionMessage.map(RecordingState.interrupted) ?? .idle
        self.elapsed = TimeInterval(recording.durationMilliseconds) / 1_000
        self.message = interruptionMessage
        self.onRecordingPrepared?(recording)
      } catch {
        guard !Task.isCancelled, let self, self.preparationID == requestID else { return }
        self.preparationID = nil
        self.preparationTask = nil
        self.recordingState = .idle
        self.message = error.localizedDescription
      }
    }
  }

  private func discardTemporaryRecording() {
    timerTask?.cancel()
    timerTask = nil
    recorder = nil
    deactivateRecordingSession()
    recordingState = .idle
    elapsed = 0
    if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
    recordingURL = nil
  }

  private func startTimer() {
    timerTask?.cancel()
    timerTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
        guard let self, self.recordingState == .recording else { return }
        self.elapsed = self.recorder?.currentTime ?? self.elapsed
      }
    }
  }

  private func startPlaybackTimer() {
    playbackTimerTask?.cancel()
    playbackTimerTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
        guard let self, let player = self.player, player.isPlaying else { return }
        self.playbackTime = player.currentTime
      }
    }
  }

  nonisolated static func resolvedRecordingDuration(
    recorderCurrentTime: TimeInterval,
    elapsed: TimeInterval,
    capturedDuration: TimeInterval? = nil
  ) -> TimeInterval {
    // The largest observed value is the safest duration because currentTime can reset after
    // stop(), while the timer can lag the final audio frame by at most one tick.
    max(recorderCurrentTime, max(elapsed, capturedDuration ?? 0))
  }

  private func temporaryURL(prefix: String) throws -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedVoiceNotes", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    return directory.appendingPathComponent("\(prefix)-\(UUID().uuidString).\(CanVoiceNotePolicy.fileExtension)")
  }

  private func purgeAbandonedTemporaryFiles() {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("SippedVoiceNotes", isDirectory: true)
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: [.contentModificationDateKey]
    ) else { return }
    let recoveryCutoff = Date.now.addingTimeInterval(-24 * 60 * 60)
    for file in files {
      let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
      if modified.map({ $0 < recoveryCutoff }) ?? true {
        try? FileManager.default.removeItem(at: file)
      }
    }
  }

  private func requestMicrophonePermission() async -> Bool {
    if let permissionRequest {
      return await permissionRequest()
    }
    #if os(iOS)
    switch AVAudioApplication.shared.recordPermission {
    case .granted: return true
    case .denied: return false
    case .undetermined: return await AVAudioApplication.requestRecordPermission()
    @unknown default: return false
    }
    #else
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
    default: return false
    }
    #endif
  }

  private func deactivateRecordingSession() {
    #if os(iOS)
    try? AVAudioSession.sharedInstance().setActive(
      false,
      options: [.notifyOthersOnDeactivation]
    )
    #endif
  }

  #if os(iOS)
  @objc private func audioInterrupted(_ notification: Notification) {
    guard recordingState == .recording,
          Self.interruptionRequiresStoppingRecording(notification) else { return }
    stopRecording(interruptionMessage: "Recording stopped because the audio session was interrupted. Review the captured portion before saving.")
  }

  @objc private func audioRouteChanged(_ notification: Notification) {
    guard recordingState == .recording,
          Self.routeChangeRequiresStoppingRecording(notification) else { return }
    stopRecording(interruptionMessage: "Recording stopped because the microphone route changed. Review the captured portion before saving.")
  }

  nonisolated static func interruptionRequiresStoppingRecording(
    _ notification: Notification
  ) -> Bool {
    let rawValue = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?
      .uintValue
    // An ended notification reports that audio is available again; only the beginning of an
    // interruption means an active recording must be finalised.
    return rawValue == AVAudioSession.InterruptionType.began.rawValue
  }

  nonisolated static func routeChangeRequiresStoppingRecording(
    _ notification: Notification
  ) -> Bool {
    guard let rawValue = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?
      .uintValue,
          let reason = AVAudioSession.RouteChangeReason(rawValue: rawValue) else { return false }
    // Starting Sipped's own play-and-record session emits category/override route changes. Keep
    // recording through those normal transitions and stop only when the input actually vanishes.
    return reason == .oldDeviceUnavailable || reason == .noSuitableRouteForCategory
  }
  #endif
}

struct VoiceNoteEditorSection: View {
  @Binding var value: CanVoiceNoteValue?
  @ObservedObject var controller: VoiceNoteSessionController
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Recordings are private, stay attached to this drink, and can be up to five minutes.")
        .font(.caption)
        .foregroundStyle(SippedThemeColor.secondaryText)

      if controller.recordingState == .preparing {
        // The old note stays staged until this finishes; controls cannot race the new result.
        ProgressView("Checking voice note…")
          .accessibilityIdentifier("can-form.voice-note.preparing")
      } else if controller.recordingState == .recording {
        Text("Recording · \(Duration.seconds(controller.elapsed).formatted(.time(pattern: .minuteSecond)))")
          .accessibilityIdentifier("can-form.voice-note.recording-state")
        Button(role: .destructive) { controller.stopRecording() } label: {
          Label("Stop Recording", systemImage: "stop.circle.fill")
        }
        .controlSize(.large)
        .keyboardShortcut(.return, modifiers: [])
      } else if let currentValue = value, currentValue.playableData != nil {
        Text("Voice note · \(Duration.seconds(currentValue.duration).formatted(.time(pattern: .minuteSecond)))")
          .accessibilityIdentifier("can-form.voice-note.duration")
        HStack {
          Button(controller.isPlaying ? "Pause" : "Play") {
            controller.isPlaying ? controller.pausePlayback() : controller.play(currentValue)
          }
          Button("Restart") { controller.restartPlayback(currentValue) }
          Button("Replace") { Task { await controller.startRecording() } }
          Button("Remove", role: .destructive) {
            value = CanVoiceNoteStore.stagedRemoval(replacing: currentValue)
            controller.stopPlayback()
          }
        }
        VoiceNoteScrubber(value: currentValue, controller: controller)
      } else {
        Button { Task { await controller.startRecording() } } label: {
          Label("Record Voice Note", systemImage: "mic.circle.fill")
        }
        .controlSize(.large)
        .accessibilityIdentifier("can-form.voice-note.record")
      }

      if let message = controller.message {
        Text(message).font(.caption).foregroundStyle(SippedThemeColor.secondaryText)
          .accessibilityIdentifier("can-form.voice-note.message")
      }
    }
    .onAppear {
      controller.onRecordingPrepared = { recording in
        value = CanVoiceNoteStore.stagedReplacement(recording, replacing: value)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active, controller.recordingState == .recording {
        controller.stopRecording(
          interruptionMessage: "Recording stopped when Sipped became inactive. Review the captured portion before saving."
        )
      }
    }
  }
}

private struct VoiceNoteScrubber: View {
  let value: CanVoiceNoteValue
  @ObservedObject var controller: VoiceNoteSessionController

  var body: some View {
    HStack {
      Text(Duration.seconds(controller.playbackTime).formatted(.time(pattern: .minuteSecond)))
      Slider(
        value: Binding(
          get: { controller.playbackTime },
          set: { controller.seekPlayback(to: $0) }
        ),
        in: 0...max(0.001, controller.playbackDuration > 0
                    ? controller.playbackDuration : value.duration)
      )
      .accessibilityLabel("Voice note playback position")
      Text(Duration.seconds(value.duration).formatted(.time(pattern: .minuteSecond)))
    }
    .font(.caption.monospacedDigit())
  }
}

struct VoiceNotePlaybackCard: View {
  let value: CanVoiceNoteValue
  @StateObject private var controller = VoiceNoteSessionController()

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Voice Note", systemImage: "waveform")
        .font(.headline)
      Text(Duration.seconds(value.duration).formatted(.time(pattern: .minuteSecond)))
        .font(.caption)
      HStack {
        Button(controller.isPlaying ? "Pause" : "Play") {
          controller.isPlaying ? controller.pausePlayback() : controller.play(value)
        }
        Button("Restart") { controller.restartPlayback(value) }
      }
      VoiceNoteScrubber(value: value, controller: controller)
    }
    .accessibilityIdentifier("can-detail.voice-note")
    .onDisappear { controller.stopPlayback() }
  }
}
