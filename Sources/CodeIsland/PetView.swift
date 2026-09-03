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
        petContent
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
            // Don't interrupt alert animation
            guard animationState != .alert else {
                print("[PetView] In alert animation, ignoring wave gesture")
                return
            }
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
        .onReceive(NotificationCenter.default.publisher(for: .fileDroppedOnPet)) { notification in
            // File dropped - show processing animation
            if let fileURL = notification.object as? URL {
                print("[PetView] File dropped: \(fileURL.lastPathComponent)")
                withAnimation(.easeInOut(duration: 0.3)) {
                    animationState = .processing
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mindmapProgressUpdate)) { notification in
            if let progress = notification.object as? [String: Any],
               let value = progress["progress"] as? Double,
               let filename = progress["filename"] as? String {
                print("[PetView] Progress: \(filename), \(Int(value * 100))%, state: \(animationState)")
                // Keep processing animation as long as we're getting progress updates
                if animationState != .processing && value < 1.0 {
                    animationState = .processing
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mindmapProcessingComplete)) { _ in
            // Processing complete - play alert animation then return to normal
            print("[PetView] Processing complete, current state: \(animationState)")
            withAnimation(.easeInOut(duration: 0.2)) {
                self.animationState = .alert
            }
            // Return to idle after alert animation (longer duration: 6 seconds)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
                print("[PetView] Alert animation done, switching to idle")
                if animationState == .alert {
                    withAnimation(.easeInOut(duration: 0.5)) {
                        self.animationState = .idle
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mindmapResultWindowShown)) { _ in
            // Result window shown - ignore if we're in alert animation
            print("[PetView] Result window shown, current animationState: \(animationState)")
            // Only switch to idle if we're not in alert animation
            if animationState != .alert {
                print("[PetView] Not in alert, switching to idle")
                withAnimation(.easeInOut(duration: 0.5)) {
                    self.animationState = .idle
                }
            } else {
                print("[PetView] In alert animation, will stay in alert for 6 seconds")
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
        let petView = Group {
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

        // Add simple click gesture for file selection
        petView.gesture(
            TapGesture()
                .onEnded { _ in
                    print("[PetView] Tapped, posting requestFileSelection notification")
                    try? "[PetView] Tapped".write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)
                    NotificationCenter.default.post(name: .requestFileSelection, object: nil)
                }
        )
    }

    private func updateAnimationState(for newDirection: PetDirection) {
        // Don't interrupt alert animation
        if animationState == .alert {
            print("[PetView] In alert animation, ignoring direction change")
            return
        }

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
