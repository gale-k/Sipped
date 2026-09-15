import SwiftUI
import SwiftData
import Combine
#if os(iOS)
import UIKit
#endif

@MainActor
final class SipLoggingAnimationCoordinator: ObservableObject {
    struct Snapshot: Equatable {
        let photoData: Data?
        let cacheKey: String?
        let fallbackSystemImage: String
    }

    struct State: Equatable {
        let sourceID: PersistentIdentifier
        let sourceFrame: CGRect
        let destinationFrame: CGRect
        let snapshot: Snapshot
        var liftProgress: CGFloat = 0
        var flightProgress: CGFloat = 0
    }

    @Published private(set) var activeState: State?
    @Published private(set) var landingFrame: CGRect?
    @Published private(set) var presentationBounds: CGRect?

    func updateLandingFrame(_ frame: CGRect?) {
        // An open Drink Log sheet supplies a real timeline landing frame; other logging surfaces
        // use the root-owned fallback below without depending on a removed tab item.
        landingFrame = frame
    }

    func updatePresentationBounds(_ bounds: CGRect?) {
        // RootView owns the full-screen overlay, so it can publish the current container bounds
        // without relying on the deprecated global screen singleton.
        presentationBounds = bounds
    }

    func isAnimating(_ canID: PersistentIdentifier) -> Bool {
        activeState?.sourceID == canID
    }

    func play(
        sourceID: PersistentIdentifier,
        sourceFrame: CGRect?,
        snapshot: Snapshot
    ) async {
        // The coordinator is shared by the collection and detail surfaces. A concurrent valid log
        // is already saved by its caller, but it skips a second flight instead of replacing the
        // animation that is currently visible.
        guard activeState == nil else { return }
        guard let sourceFrame else { return }

        let destinationFrame = landingFrame ?? defaultLandingFrame(for: sourceFrame)
        let state = State(
            sourceID: sourceID,
            sourceFrame: sourceFrame,
            destinationFrame: destinationFrame,
            snapshot: snapshot
        )

        activeState = state

        // The can lifts first so the action reads as a single deliberate gesture before the copy leaves the card.
        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
            activeState?.liftProgress = 1
        }

        try? await Task.sleep(for: .milliseconds(120))

        // The flight starts after the lift settles, which keeps the motion readable instead of turning into a blur.
        withAnimation(.timingCurve(0.2, 0.85, 0.25, 1, duration: 0.48)) {
            activeState?.flightProgress = 1
        }

        try? await Task.sleep(for: .milliseconds(500))
        activeState = nil
    }

    private func defaultLandingFrame(for sourceFrame: CGRect) -> CGRect {
        // If the Drink Log sheet has not reported a live frame, finish near the bottom-centre
        // activity region rather than targeting the former Log tab's obsolete screen position.
        #if os(iOS)
        let screenBounds = presentationBounds ?? .zero
        return CGRect(
            x: screenBounds.width * 0.5,
            y: screenBounds.height - 10,
            width: 28,
            height: 28
        )
        #else
        return CGRect(
            x: sourceFrame.midX + 120,
            y: sourceFrame.midY - 80,
            width: 28,
            height: 28
        )
        #endif
    }
}

struct SipLogFlightOverlay: View {
    @EnvironmentObject private var coordinator: SipLoggingAnimationCoordinator

    var body: some View {
        GeometryReader { proxy in
            let bounds = CGRect(origin: .zero, size: proxy.size)

            // The overlay is already sized to the full screen, so it can keep the coordinator's
            // fallback geometry in sync with the actual visible container.
            Color.clear
                .onAppear {
                    coordinator.updatePresentationBounds(bounds)
                }
                .onChange(of: proxy.size) { _, newSize in
                    coordinator.updatePresentationBounds(CGRect(origin: .zero, size: newSize))
                }

            if let state = coordinator.activeState {
                let currentFrame = animationFrame(for: state)
                let liftOffset = state.liftProgress * -10
                let shrinkProgress = pow(max(0, min(state.flightProgress, 1)), 1.7)

                SipLogFlightToken(snapshot: state.snapshot)
                    .frame(width: currentFrame.width, height: currentFrame.height)
                    .position(x: currentFrame.midX, y: currentFrame.midY)
                    .scaleEffect(1 - (shrinkProgress * 0.92))
                    .rotationEffect(.degrees(Double(state.flightProgress * 8)))
                    .offset(y: liftOffset)
                    .shadow(color: SippedThemeColor.shadow.opacity(0.22), radius: 14, y: 8)
                    .opacity(proxy.size == .zero ? 0 : 1)
                    .animation(.easeOut(duration: 0.18), value: state.liftProgress)
                    .animation(.easeOut(duration: 0.28), value: state.flightProgress)
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func animationFrame(for state: SipLoggingAnimationCoordinator.State) -> CGRect {
        let start = state.sourceFrame
        let end = state.destinationFrame
        let progress = max(0, min(state.flightProgress, 1))

        let eased = progress * progress * (3 - 2 * progress)
        let x = lerp(start.midX, end.midX, eased)
        let arcLift = sin(progress * .pi) * 72
        let landingDip = progress > 0.86 ? pow((progress - 0.86) / 0.14, 2) * 14 : 0
        let y = lerp(start.midY, end.midY, eased) - arcLift + landingDip

        let width = lerp(58, 24, eased)
        let height = lerp(82, 24, eased)
        return CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
    }

    private func lerp(_ start: CGFloat, _ end: CGFloat, _ progress: CGFloat) -> CGFloat {
        start + ((end - start) * progress)
    }
}

private struct SipLogFlightToken: View {
    let snapshot: SipLoggingAnimationCoordinator.Snapshot

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(SippedThemeColor.elevatedCard.opacity(0.96))

            CachedDrinkThumbnail(
                photoData: snapshot.photoData,
                cacheKey: snapshot.cacheKey,
                maxPixelSize: 180
            ) {
                AnyView(
                    ZStack {
                        SippedLinearGradient(
                            colors: [SippedThemeColor.elevatedCard, SippedThemeColor.card],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: snapshot.fallbackSystemImage)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(SippedThemeColor.accentText)
                    }
                )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(SippedThemeColor.strongSurfaceStroke.opacity(0.9), lineWidth: 1)
        )
    }
}

// This preference key lets the Drink Log sheet publish a live landing frame to RootView.
struct SipLogLandingTargetPreferenceKey: PreferenceKey {
    static var defaultValue: CGRect?

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

extension View {
    func sipLogLandingTargetFrame(_ frame: CGRect?) -> some View {
        preference(key: SipLogLandingTargetPreferenceKey.self, value: frame)
    }
}
