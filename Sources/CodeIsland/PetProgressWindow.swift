import AppKit
import SwiftUI

/// Floating window to show processing progress when pet is processing files
class PetProgressWindow: NSObject {
    private var progressWindow: NSPanel?
    private var hostingView: NSHostingView<PetProgressContentView>?
    private var petWindow: NSWindow?
    private var currentFilename: String = ""
    private var currentProgress: Double = 0.0

    override init() {
        super.init()
    }

    /// Show progress window near the pet
    @MainActor
    func show(petWindow: NSWindow, filename: String, progress: Double) {
        print("[PetProgressWindow] show() called with filename: \(filename), progress: \(progress)")
        self.petWindow = petWindow
        self.currentFilename = filename
        self.currentProgress = progress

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
            // Use higher level than pet window (pet uses .floating = 3)
            panel.level = .popUpMenu  // 101
            panel.hasShadow = false
            panel.ignoresMouseEvents = true  // Let clicks pass through

            self.progressWindow = panel
            print("[PetProgressWindow] Created new progress window")
        }

        guard let window = progressWindow else { return }

        // Create/update content view
        let contentView = PetProgressContentView(
            filename: filename,
            progress: progress
        )
        hostingView = NSHostingView(rootView: contentView)
        hostingView?.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = hostingView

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

        self.currentFilename = filename
        self.currentProgress = progress

        let contentView = PetProgressContentView(
            filename: filename,
            progress: progress
        )
        let newHostingView = NSHostingView(rootView: contentView)
        newHostingView.translatesAutoresizingMaskIntoConstraints = false
        self.hostingView = newHostingView
        window.contentView = newHostingView

        print("[PetProgressWindow] Updated progress: \(filename), \(progress)")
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
        let x = petFrame.origin.x + (petFrame.width - windowSize.width) / 2
        let y = petFrame.origin.y + petFrame.height + 3  // 3px gap above pet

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
    var filename: String
    var progress: Double

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                // Progress fill (left-aligned, grows from left to right)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.green)
                    .frame(width: geometry.size.width * progress)

                // Remaining background (dark gray)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: geometry.size.width * (1.0 - progress))
            }
            .overlay {
                // Percentage text (centered over entire bar)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.white)
                    .shadow(color: .black.opacity(0.5), radius: 1)
            }
        }
        .frame(height: 8)
        .onAppear {
            print("[PetProgressContentView] appeared: \(filename), \(progress)")
        }
    }
}
