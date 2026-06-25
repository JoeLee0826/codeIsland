import SwiftUI
import CodeIslandCore

/// Desktop pet view - container for the mascot with configurable size and direction
struct PetView: View {
    var appState: AppState
    let petSize: CGFloat

    @State private var direction: PetDirection = .stationary
    @State private var animationState: PetAnimationState = .idle
    @State private var lastInteractionTime = Date()
    @State private var stationaryStartTime: Date? = nil
    @State private var sleepCheckTimer: Timer?

    var body: some View {
        ZStack {
            petContent
        }
        .onReceive(NotificationCenter.default.publisher(for: .petDirectionChanged)) { notification in
            if let newDirection = notification.object as? PetDirection {
                // Update direction immediately without animation for responsiveness
                direction = newDirection

                // Update animation state based on direction
                updateAnimationState(for: newDirection)
            }
        }
        .onChange(of: direction) { oldValue, newValue in
            if newValue == .stationary && oldValue != .stationary {
                // Just became stationary - start sleep timer immediately
                scheduleSleepCheck()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .petSleepCheck)) { _ in
            // Check if we should switch to sleep
            // Only switch if still stationary and not already sleeping
            if direction == .stationary && animationState == .idle {
                withAnimation(.easeInOut(duration: 0.5)) {
                    animationState = .sleeping
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .petWaveGesture)) { _ in
            // Trigger wave animation on gesture
            withAnimation(.easeInOut(duration: 0.2)) {
                animationState = .waving
            }
            // Return to idle after animation
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if animationState == .waving {
                    animationState = .idle
                }
            }
        }
    }

    @ViewBuilder
    private var petContent: some View {
        // Get source and status
        let source: String = {
            if let activeId = appState.activeSessionId,
               let session = appState.sessions[activeId] {
                return session.source
            } else {
                return appState.primarySource.isEmpty ? "claude" : appState.primarySource
            }
        }()

        let status: AgentStatus = {
            if let activeId = appState.activeSessionId,
               let session = appState.sessions[activeId] {
                return session.status
            } else {
                return appState.status
            }
        }()

        // Use ClawdPetView for claude, fallback to original for others
        if source == "claude" || source.isEmpty {
            ClawdPetView(
                status: status,
                size: petSize,
                direction: direction,
                animationState: animationState
            )
        } else {
            // For other mascots, use original MascotView
            MascotView(
                source: source,
                status: status,
                size: petSize
            )
        }
    }

    private func updateAnimationState(for newDirection: PetDirection) {
        switch newDirection {
        case .stationary:
            // When stationary, show idle/front view
            // Wake up if was sleeping
            if animationState == .sleeping {
                animationState = .idle
            } else if animationState == .walking {
                animationState = .idle
            }
            // Sleep timer is managed in onChange

        case .left, .right:
            // When moving, show walking animation and cancel sleep timer
            sleepCheckTimer?.invalidate()
            sleepCheckTimer = nil
            if animationState == .sleeping {
                animationState = .idle  // Wake up first, then walking
            }
            animationState = .walking
        }
    }

    private func scheduleSleepCheck() {
        // Cancel existing timer
        sleepCheckTimer?.invalidate()

        // After 2 seconds of being stationary, switch to sleep
        sleepCheckTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { _ in
            NotificationCenter.default.post(name: .petSleepCheck, object: nil)
        }
    }
}

// MARK: - Additional Notifications

extension Notification.Name {
    static let petSleepCheck = Notification.Name("petSleepCheck")
}

// MARK: - Notification Extensions

extension Notification.Name {
    /// Notification sent when user makes a wave gesture at the pet
    static let petWaveGesture = Notification.Name("petWaveGesture")
}
