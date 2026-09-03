import AppKit
import SwiftUI

/// Progress state model
class ProgressState: ObservableObject {
    @Published var filename: String = ""
    @Published var progress: Double = 0.0
}

extension NSRect {
    /// Screen containing the largest part of this rect, if any.
    var screen: NSScreen? {
        NSScreen.screens.first { $0.frame.intersects(self) }
    }
}

/// Floating window to show processing progress when pet is processing files
class PetProgressWindow: NSObject {
    private var progressWindow: NSPanel?
    private var hostingView: NSHostingView<PetProgressContentView>?
    private var petWindow: NSWindow?
    private let state = ProgressState()

    override init() {
        super.init()
    }

    /// Show progress window near the pet
    @MainActor
    func show(petWindow: NSWindow, filename: String, progress: Double) {
        print("[PetProgressWindow] show() called with filename: \(filename), progress: \(progress)")
        self.petWindow = petWindow
        self.state.filename = filename
        self.state.progress = progress

        // Create window if needed
        if progressWindow == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 60, height: 8),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .popUpMenu
            panel.hasShadow = false
            panel.ignoresMouseEvents = true

            self.progressWindow = panel
            print("[PetProgressWindow] Created new progress window")
        }

        guard let window = progressWindow else { return }

        // Create content view only once
        if hostingView == nil {
            let contentView = PetProgressContentView(state: state)
            hostingView = NSHostingView(rootView: contentView)
            hostingView?.translatesAutoresizingMaskIntoConstraints = false
            window.contentView = hostingView
        }

        // Position below the pet
        updatePosition()

        // Show window and bring to front
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: false)

        print("[PetProgressWindow] Window shown, frame: \(window.frame)")
    }

    /// Update progress without changing position
    @MainActor
    func update(filename: String, progress: Double) {
        print("[PetProgressWindow] update() called with filename: \(filename), progress: \(progress)")
        guard let window = progressWindow else {
            print("[PetProgressWindow] ERROR: progressWindow is nil in update()")
            return
        }

        // Update state - SwiftUI will auto-update
        self.state.filename = filename
        self.state.progress = progress

        print("[PetProgressWindow] Updated progress via state: \(filename), \(progress)")
    }

    /// Hide progress window
    @MainActor
    func hide() {
        print("[PetProgressWindow] hide() called, closing window")
        progressWindow?.close()
        progressWindow = nil
        hostingView = nil
        print("[PetProgressWindow] Hidden")
    }

    /// Update position based on current pet window frame (called from PetWindowController)
    @MainActor
    func updatePosition(petFrame: NSRect) {
        guard let window = progressWindow else { return }

        let windowSize = window.frame.size

        // Position above the pet, centered horizontally
        var x = petFrame.origin.x + (petFrame.width - windowSize.width) / 2
        var y = petFrame.origin.y + petFrame.height + 3  // 3px gap above pet

        // Clamp to screen so the bar never walks off-screen with the pet
        if let screen = petFrame.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            x = min(max(x, visible.minX), visible.maxX - windowSize.width)
            y = min(max(y, visible.minY), visible.maxY - windowSize.height)
        }

        window.setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// Update position based on stored pet window location
    @MainActor
    private func updatePosition() {
        guard let window = progressWindow, let pet = petWindow else { return }
        updatePosition(petFrame: pet.frame)
    }
}

/// SwiftUI view for progress content
struct PetProgressContentView: View {
    @ObservedObject var state: ProgressState

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                // Full background track (dark gray)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.5))

                // Progress fill (green, grows from left to right)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.green)
                    .frame(width: geometry.size.width * state.progress)

                // Percentage text (centered over entire bar)
                Text("\(Int(state.progress * 100))%")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.5), radius: 1)
                    .frame(width: geometry.size.width)
            }
        }
        .frame(height: 8)
        .onAppear {
            print("[PetProgressContentView] appeared: \(state.filename), \(state.progress)")
        }
    }
}
