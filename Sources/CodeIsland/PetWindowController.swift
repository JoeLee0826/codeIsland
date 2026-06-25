import AppKit
import SwiftUI
import os.log

private let log = Logger(subsystem: "com.codeisland", category: "PetWindow")

/// Desktop pet window controller - manages a floating mascot that walks along screen edges
@MainActor
class PetWindowController: NSObject, NSWindowDelegate {
    private var petWindow: NSPanel?
    private var hostingView: NSHostingView<PetView>?
    private let appState: AppState
    private var animationController: PetAnimationController
    private var dragMonitor: Any?
    private var settingsObserver: NSObjectProtocol?

    // Drag state
    private var dragStartMouseLocation: CGPoint?
    private var dragStartWindowOrigin: CGPoint?
    private var isDragging = false
    private let dragThreshold: CGFloat = 5
    private var clickStartTime: Date?

    // Settings
    @ObservationIgnored
    private var petEnabled = false {
        didSet {
            if petEnabled {
                showPet()
            } else {
                hidePet()
            }
        }
    }
    @ObservationIgnored
    private var petSize: CGFloat = PetWindowConfig.baseSize
    @ObservationIgnored
    private var movementSpeed: Double = 60.0
    @ObservationIgnored
    private var edgePosition: PetEdgePosition = .auto

    init(appState: AppState) {
        self.appState = appState
        self.animationController = PetAnimationController()
        super.init()

        loadSettings()
        observeSettingsChanges()
    }

    // MARK: - Public Methods

    func showPet() {
        print("[PetWindowController] showPet() called, petEnabled: \(self.petEnabled)")
        print("[PetWindowController] petSize: \(self.petSize)")
        log.info("showPet() called, petEnabled: \(self.petEnabled)")
        guard petWindow == nil else {
            log.info("Pet window already exists, skipping")
            print("[PetWindowController] Pet window already exists")
            return
        }

        let screen = chosenScreen()
        let contentView = makeHostingView()
        self.hostingView = contentView

        // Use correct aspect ratio (32:24 = 4:3)
        let size = NSSize(width: petSize, height: petSize * 0.75)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)) + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = contentView
        panel.delegate = self

        self.petWindow = panel

        // Initialize position - near notch/status bar
        let screenVisibleFrame = screen.visibleFrame

        // Define movement bounds around the notch/status bar (extended range)
        let notchArea = ScreenDetector.notchHeight
        let horizontalMargin: CGFloat = 300  // Extended movement range horizontally
        let verticalMargin: CGFloat = 50      // Movement range vertically

        // Bounds centered around notch
        let bounds = CGRect(
            x: screenVisibleFrame.midX - horizontalMargin / 2,
            y: screenVisibleFrame.maxY - notchArea - verticalMargin,
            width: horizontalMargin,
            height: verticalMargin + 20
        )

        // Initial position at the notch (status bar)
        let initialPosition = CGPoint(
            x: screenVisibleFrame.midX - petSize / 2,
            y: screenVisibleFrame.maxY - notchArea - petSize * 0.75 - 10
        )

        // Set position to notch area
        panel.setFrameOrigin(initialPosition)

        // Setup drag monitor
        setupDragMonitor()

        // Enable auto-movement
        animationController.start(in: bounds, currentPos: initialPosition)

        // Start position update timer to sync window position with animation
        startPositionUpdateTimer()

        panel.orderFrontRegardless()
        print("[PetWindowController] Pet window displayed at position: \(initialPosition)")

        // Start position update timer (disabled - pet stays where placed)
        // startPositionUpdateTimer()
    }

    private var positionUpdateTimer: Timer?

    private func startPositionUpdateTimer() {
        positionUpdateTimer?.invalidate()
        positionUpdateTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.updatePosition()
            }
        }
    }

    func hidePet() {
        guard let panel = petWindow else { return }

        positionUpdateTimer?.invalidate()
        animationController.stop()
        panel.orderOut(nil)

        // Clean up
        if let monitor = dragMonitor {
            NSEvent.removeMonitor(monitor)
            dragMonitor = nil
        }

        petWindow = nil
        hostingView = nil

        log.info("Desktop pet hidden")
    }

    func updatePosition() {
        guard let panel = petWindow else { return }
        panel.setFrameOrigin(animationController.currentPosition)
    }

    private func handlePetClick() {
        // Toggle main panel
        if appState.surface.isExpanded {
            withAnimation(NotchAnimation.close) {
                appState.surface = .collapsed
            }
        } else {
            withAnimation(NotchAnimation.open) {
                appState.surface = .sessionList
                appState.cancelCompletionQueue()
                if appState.activeSessionId == nil {
                    appState.activeSessionId = appState.sessions.keys.sorted().first
                }
            }
        }
    }

    // MARK: - Private Methods

    private func makeHostingView() -> NSHostingView<PetView> {
        let rootView = PetView(
            appState: appState,
            petSize: petSize
        )
        let contentView = NSHostingView(rootView: rootView)
        contentView.sizingOptions = []
        contentView.translatesAutoresizingMaskIntoConstraints = true
        return contentView
    }

    private func setupDragMonitor() {
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self, let window = self.petWindow else { return event }

            switch event.type {
            case .leftMouseDown:
                if event.window === window {
                    self.dragStartMouseLocation = NSEvent.mouseLocation
                    self.dragStartWindowOrigin = window.frame.origin
                    self.isDragging = false
                    // Mark click start time to distinguish click from drag
                    self.clickStartTime = Date()
                }

            case .leftMouseDragged:
                guard let startMouse = self.dragStartMouseLocation,
                      let startOrigin = self.dragStartWindowOrigin else { return event }

                let deltaX = NSEvent.mouseLocation.x - startMouse.x
                let deltaY = NSEvent.mouseLocation.y - startMouse.y

                // Only start moving after exceeding threshold
                if !self.isDragging {
                    let distance = sqrt(deltaX * deltaX + deltaY * deltaY)
                    guard distance > self.dragThreshold else { return event }
                    self.isDragging = true
                    self.animationController.isDragging = true
                }

                let newPos = CGPoint(x: startOrigin.x + deltaX, y: startOrigin.y + deltaY)
                window.setFrameOrigin(newPos)

            case .leftMouseUp:
                if self.isDragging, let window = self.petWindow {
                    let currentPos = window.frame.origin
                    // Just stay at current position after drag
                    self.animationController.jumpToPosition(currentPos)
                } else if let clickStart = self.clickStartTime, !self.isDragging {
                    // Check if this was a quick click (not a drag)
                    let clickDuration = Date().timeIntervalSince(clickStart)
                    if clickDuration < 0.3, event.window === self.petWindow {
                        // Handle click - toggle panel
                        self.handlePetClick()
                    }
                }

                self.dragStartMouseLocation = nil
                self.dragStartWindowOrigin = nil
                self.isDragging = false
                self.animationController.isDragging = false
                self.clickStartTime = nil

            default:
                break
            }

            return event
        }
    }

    private func chosenScreen() -> NSScreen {
        // Auto mode: follow active window
        if edgePosition == .auto {
            return ScreenDetector.preferredScreen
        }

        // For MVP, always use preferred screen
        // TODO: Add specific screen selection per edge
        return ScreenDetector.preferredScreen
    }

    private func loadSettings() {
        // Use default value if key doesn't exist
        if UserDefaults.standard.object(forKey: SettingsKey.petEnabled) == nil {
            petEnabled = SettingsDefaults.petEnabled
        } else {
            petEnabled = UserDefaults.standard.bool(forKey: SettingsKey.petEnabled)
        }
        petSize = CGFloat(UserDefaults.standard.integer(forKey: SettingsKey.petSize))
        if petSize < PetWindowConfig.minSize || petSize == 0 {
            petSize = PetWindowConfig.baseSize  // Use larger default
        } else if petSize > PetWindowConfig.maxSize {
            petSize = PetWindowConfig.maxSize
        }
        movementSpeed = UserDefaults.standard.double(forKey: SettingsKey.petMovementSpeed)
        if movementSpeed == 0 {
            movementSpeed = 60.0
        }

        let edgeRaw = UserDefaults.standard.string(forKey: SettingsKey.petShowOnEdge) ?? "auto"
        edgePosition = PetEdgePosition(rawValue: edgeRaw) ?? .auto
    }

    private func observeSettingsChanges() {
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let wasEnabled = self.petEnabled
                self.loadSettings()

                // Handle enable/disable toggle
                if !wasEnabled && self.petEnabled {
                    self.showPet()
                } else if wasEnabled && !self.petEnabled {
                    self.hidePet()
                }

                // Update existing window if visible
                if self.petEnabled, let window = self.petWindow {
                    // Update size with correct aspect ratio (4:3)
                    let newSize = NSSize(width: self.petSize, height: self.petSize * 0.75)
                    window.setContentSize(newSize)

                    // Update animation speed
                    self.animationController.movementSpeed = self.movementSpeed
                }
            }
        }
    }

    deinit {
        // Clean up resources
        positionUpdateTimer?.invalidate()
        if let monitor = dragMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

// MARK: - Pet Settings (moved to Settings.swift)
// petEnabled, petSize, petMovementSpeed, petShowOnEdge are now defined in Settings.swift
