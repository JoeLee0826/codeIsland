import AppKit
import SwiftUI
import os.log
import UniformTypeIdentifiers

private let log = Logger(subsystem: "com.codeisland", category: "PetWindow")

/// Desktop pet window controller - manages a floating mascot that walks along screen edges
@MainActor
class PetWindowController: NSObject, NSWindowDelegate {
    private var petWindow: NSPanel?
    private var hostingView: NSHostingView<PetView>?
    private var dropContainer: FileDropContainerView?
    private var dropZoneWindow: NSWindow?  // Larger drop zone window
    private let appState: AppState
    private var animationController: PetAnimationController
    private var dragMonitor: Any?
    private var hoverMonitor: Any?
    private var settingsObserver: NSObjectProtocol?
    private var isInitializing = true  // Flag to prevent actions during init

    // Auxiliary window for receiving drag events at normal level
    private var dragReceiverWindow: FileDropReceiverWindow?

    // Progress window for showing file processing status
    private var progressWindow: PetProgressWindow?

    // Drag state
    private var dragStartMouseLocation: CGPoint?
    private var dragStartWindowOrigin: CGPoint?
    private var isDragging = false
    private let dragThreshold: CGFloat = 5
    private var clickStartTime: Date?
    private var isHovering = false  // Track mouse hover state
    private var isProcessingFile = false  // Track if file is being processed

    // Settings
    @ObservationIgnored
    private var petEnabled = false {
        didSet {
            // Skip actions during initialization
            guard !isInitializing else { return }
            // Only act when value actually changes
            guard petEnabled != oldValue else { return }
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
        self.progressWindow = PetProgressWindow()
        super.init()

        // Debug log - use a different file to check if init is called
        let initMsg = "[PetWindowController] INIT called at \(Date()), petWindow is nil: \(self.petWindow == nil)"
        print(initMsg)

        do {
            try initMsg.write(toFile: "/tmp/pet_init.log", atomically: true, encoding: .utf8)
            try "Init completed".write(toFile: "/tmp/pet_init.log", atomically: true, encoding: .utf8)
        } catch {
            print("Failed to write init log: \(error)")
        }

        loadSettings()
        observeSettingsChanges()
        setupProgressNotifications()
        isInitializing = false  // Init complete, enable didSet actions
    }

    // MARK: - Public Methods

    func showPet() {
        let msg = "[PetWindowController] showPet() called, petEnabled: \(self.petEnabled), petSize: \(self.petSize), petWindow is nil: \(petWindow == nil)"
        print(msg)
        log.info("showPet() called, petEnabled: \(self.petEnabled)")

        // Write to debug file
        try? msg.write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)

        guard petWindow == nil else {
            let skipMsg = "[PetWindowController] Pet window already exists (not nil)"
            print(skipMsg)
            try? skipMsg.write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)
            return
        }

        let screen = chosenScreen()
        let contentView = makeHostingView()

        // Use correct aspect ratio (32:24 = 4:3)
        // Force a minimum size for testing (at least 100x75)
        let effectiveSize = max(petSize, 30)
        let size = NSSize(width: effectiveSize, height: effectiveSize * 0.75)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],  // Removed .nonactivatingPanel to allow drag-drop
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.acceptsMouseMovedEvents = true
        panel.level = .floating  // Use floating level (3) for better drag-drop support
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.worksWhenModal = true
        panel.contentView = contentView
        panel.delegate = self

        // Note: FileDropContainerView (contentView) handles drag-drop via NSDraggingDestination protocol
        // No need to register on the panel itself

        self.petWindow = panel

        // Debug: log window setup
        print("[PetWindowController] Window created:")
        print("  Level: \(panel.level.rawValue)")
        print("  Frame: \(panel.frame)")
        print("  Drag handling via FileDropContainerView (contentView)")
        print("[PetWindowController] Window level set to: \(panel.level.rawValue) (floating level)")

        // Setup file processing
        setupFileProcessing()

        // Initialize position - near notch/status bar
        let screenVisibleFrame = screen.visibleFrame

        // Define movement bounds around the notch/status bar (extended range)
        let notchArea = ScreenDetector.notchHeight
        let horizontalMargin: CGFloat = 300  // Extended movement range horizontally
        let verticalMargin: CGFloat = 200    // Increased movement range vertically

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

        // Setup mouse tracking for hover pause
        setupTrackingArea()

        // Enable auto-movement
        animationController.start(in: bounds, currentPos: initialPosition)

        // Start position update timer to sync window position with animation
        startPositionUpdateTimer()

        panel.orderFrontRegardless()

        // Activate the app to ensure it can receive events
        NSApp.activate(ignoringOtherApps: true)

        // Create and position the drop receiver window for file drops
        setupDropReceiverWindow(petSize: effectiveSize)

        print("[PetWindowController] Pet window displayed at position: \(initialPosition)")
        print("[PetWindowController] Window created successfully:")
        print("  Level: \(panel.level.rawValue) (popUpMenu = 101)")
        print("  Frame: \(panel.frame)")
        print("  Is visible: \(panel.isVisible)")

        // Write to debug file
        let debugText = "Window visible: \(panel.isVisible), frame: \(panel.frame)\n"
        do {
            if let handle = FileHandle(forWritingAtPath: "/tmp/pet_window_debug.log") {
                handle.seekToEndOfFile()
                handle.write(debugText.data(using: .utf8)!)
                handle.closeFile()
            } else {
                try debugText.write(toFile: "/tmp/pet_window_debug.log", atomically: true, encoding: String.Encoding.utf8)
            }
        } catch {
            print("Failed to write window debug: \(error)")
        }
    }

    private var positionUpdateTimer: Timer?
    private var positionLogCount = 0

    private func startPositionUpdateTimer() {
        positionUpdateTimer?.invalidate()
        positionUpdateTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.updatePosition()
            }
        }
    }

    private func setupDropReceiverWindow(petSize: CGFloat) {
        print("[PetWindowController] setupDropReceiverWindow called")
        do {
            try "[PetWindowController] setupDropReceiverWindow called".write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)
        } catch {}

        // Create drop receiver window - make it larger than pet for easier targeting
        let receiver = FileDropReceiverWindow()
        receiver.updateDragHandler { [weak self] fileURL in
            guard let self else { return }
            self.handleFileDrop(fileURL)
        }

        // Show the window
        receiver.show()

        self.dragReceiverWindow = receiver
        print("[PetWindowController] Drop receiver window created")
        do {
            try "[PetWindowController] Drop receiver window created".write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)
        } catch {}

        // Also set up drag-drop directly on pet window as fallback
        if let petWindow = self.petWindow {
            petWindow.registerForDraggedTypes([.fileURL])
            print("[PetWindowController] Pet window registered for drag types")
        }
    }

    func hidePet() {
        guard let panel = petWindow else { return }

        positionUpdateTimer?.invalidate()
        animationController.stop()
        panel.orderOut(nil)

        // Clean up drop receiver window
        dragReceiverWindow?.hide()
        dragReceiverWindow = nil

        // Clean up drop zone window if it exists
        dropZoneWindow?.close()
        dropZoneWindow = nil

        // Clean up
        if let monitor = dragMonitor {
            NSEvent.removeMonitor(monitor)
            dragMonitor = nil
        }
        if let monitor = hoverMonitor {
            NSEvent.removeMonitor(monitor)
            hoverMonitor = nil
        }

        petWindow = nil
        hostingView = nil

        log.info("Desktop pet hidden")
    }

    func updatePosition() {
        guard let panel = petWindow else { return }
        let newPos = animationController.currentPosition
        panel.setFrameOrigin(newPos)

        // Update drop receiver window position to follow pet
        if let receiver = dragReceiverWindow {
            receiver.positionOver(petFrame: panel.frame)
        }

        // Update progress window position to follow pet (if visible)
        if let progress = progressWindow {
            progress.updatePosition(petFrame: panel.frame)
        }

        // Debug: log position changes
        positionLogCount += 1
        if positionLogCount % 60 == 0 {  // Log every second
            print("[PetWindowController] Position: \(newPos), State: \(animationController.state)")
            let debugText = "Position: \(newPos), State: \(String(describing: animationController.state))"
            try? debugText.write(toFile: "/tmp/pet_position_debug.log", atomically: true, encoding: .utf8)
        }
    }

    private func showFileSelectionMenu(at location: CGPoint) {
        let menu = NSMenu()
        let menuItem = NSMenuItem(title: "选择文件生成思维导图...", action: #selector(selectFileForMindmap), keyEquivalent: "")
        menuItem.target = self  // Set target to self
        menu.addItem(menuItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "取消", action: nil, keyEquivalent: ""))

        if let window = self.petWindow {
            menu.popUp(positioning: nil, at: location, in: window.contentView)
        }
    }

    @objc private func terminateApp() {
        NSApp.terminate(nil)
    }

    @objc public func selectFileForMindmap() {
        print("[PetWindowController] selectFileForMindmap called")
        try? "[PetWindowController] selectFileForMindmap called".write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        panel.begin { response in
            if response == .OK, let url = panel.url {
                print("[PetWindowController] File selected via menu: \(url.lastPathComponent)")
                try? "[PetWindowController] File selected: \(url.lastPathComponent)".write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)
                self.handleFileDrop(url)
            }
        }
    }

    // Add global test method
    @objc public func testFileProcessing() {
        print("[PetWindowController] testFileProcessing called")
        let testFile = URL(fileURLWithPath: "/tmp/test-mindmap.md")
        self.handleFileDrop(testFile)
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

    private func makeHostingView() -> NSView {
        // Create the SwiftUI hosting view
        let rootView = PetView(
            appState: appState,
            petSize: petSize
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        self.hostingView = hostingView

        // Create the drop container view with initial frame
        let container = FileDropContainerView(frame: NSRect(x: 0, y: 0, width: 100, height: 75))
        container.translatesAutoresizingMaskIntoConstraints = false

        // Debug: verify container was created
        print("[PetWindowController] FileDropContainerView created")

        // Set up drag handler
        container.dragHandler = { [weak self] fileURL in
            guard let self else { return }
            self.handleFileDrop(fileURL)
        }

        // Add hosting view to container
        container.addSubview(hostingView)

        // Set up constraints
        NSLayoutConstraint.activate([
            hostingView.topAnchor.constraint(equalTo: container.topAnchor),
            hostingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hostingView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        // IMPORTANT: Re-register for drag types after adding subview to ensure we receive events
        container.registerForDraggedTypes([.fileURL])

        self.dropContainer = container
        return container
    }

    private func handleFileDrop(_ fileURL: URL) {
        print("[PetWindowController] handleFileDrop called: \(fileURL.lastPathComponent)")
        let logMsg = "[PetWindowController] File dropped: \(fileURL.lastPathComponent), path: \(fileURL.path)"
        try? logMsg.write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)

        // DEBUG: Verify notification is actually sent
        print("[PetWindowController] About to post fileDroppedOnPet notification")
        try? "[PetWindowController] About to post notification".write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)

        // Check if file format is supported
        let supportedExtensions = ["md", "docx", "txt", "text"]
        let ext = fileURL.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else {
            print("[PetWindowController] Unsupported file format: .\(ext)")
            try? "[PetWindowController] Unsupported format".write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)
            // Don't show alert, just log
            return
        }

        print("[PetWindowController] Supported file format: .\(ext), processing")
        try? "[PetWindowController] Supported format, processing".write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)

        // Post notification for processing (AppDelegate will handle it)
        DispatchQueue.main.async {
            print("[PetWindowController] Posting fileDroppedOnPet notification on main thread")
            NotificationCenter.default.post(name: .fileDroppedOnPet, object: fileURL)
            print("[PetWindowController] Notification posted")
            try? "[PetWindowController] Notification posted on main thread".write(toFile: "/tmp/handleDrop_debug.log", atomically: true, encoding: .utf8)
        }
    }

    // Add direct file processing as backup
    private var fileDropHandler: FileDropHandler?

    func setupFileProcessing() {
        // File processing is handled by AppDelegate
        // Pet window handles file drops directly via FileDropContainerView
        print("[PetWindowController] File processing delegated to AppDelegate")
    }

    private func setupProgressNotifications() {
        print("[PetWindowController] Setting up progress notifications...")

        // Show progress window when file is dropped
        NotificationCenter.default.addObserver(
            forName: .fileDroppedOnPet,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            print("[PetWindowController] fileDroppedOnPet notification received!")
            guard let self else { return }
            guard let fileURL = notification.object as? URL else {
                print("[PetWindowController] ERROR: Could not extract fileURL from notification")
                return
            }
            guard let petWindow = self.petWindow else {
                print("[PetWindowController] ERROR: petWindow is nil")
                return
            }
            guard self.progressWindow != nil else {
                print("[PetWindowController] ERROR: progressWindow is nil")
                return
            }

            print("[PetWindowController] About to show progress window for: \(fileURL.lastPathComponent)")

            // Call directly on main actor without Task wrapper since we're already on main queue
            self.progressWindow?.show(
                petWindow: petWindow,
                filename: fileURL.lastPathComponent,
                progress: 0.1
            )

            print("[PetWindowController] Progress window show() called")
        }

        // Update progress when processing updates
        NotificationCenter.default.addObserver(
            forName: .mindmapProgressUpdate,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            print("[PetWindowController] mindmapProgressUpdate notification received!")
            guard let self, let progress = notification.object as? [String: Any] else {
                print("[PetWindowController] ERROR: Could not extract progress dict")
                return
            }
            guard let value = progress["progress"] as? Double,
                  let filename = progress["filename"] as? String else {
                print("[PetWindowController] ERROR: Could not extract progress values")
                return
            }

            print("[PetWindowController] Updating progress: \(filename), \(value)")

            // Call directly on main actor without Task wrapper since we're already on main queue
            self.progressWindow?.update(filename: filename, progress: value)
        }

        // Hide progress window when result is shown
        NotificationCenter.default.addObserver(
            forName: .mindmapResultWindowShown,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            print("[PetWindowController] mindmapResultWindowShown notification received!")
            guard let self else { return }

            // Call directly on main actor
            self.progressWindow?.hide()
        }

        print("[PetWindowController] Progress notifications setup complete")
    }

    private func setupDragMonitor() {
        // Menu bar icon removed as per user request

        // Add global keyboard shortcut Cmd+O for file selection
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Check for Cmd+O
            if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "o" {
                self?.selectFileForMindmap()
                return nil  // Consume the event
            }
            return event
        }

        print("[PetWindowController] Keyboard shortcut Cmd+O registered for file selection")

        // Monitor right-click for context menu
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown]) { [weak self] event in
            guard let self, let window = self.petWindow else { return event }

            if event.window === window {
                print("[PetWindowController] Right mouse down detected")
                self.showFileSelectionMenu(at: event.locationInWindow)
                return nil  // Consume the event
            }
            return event
        }
    }

    private func setupDropZoneWindow(petOrigin: CGPoint, petSize: CGFloat) {
        // petOrigin is the pet window's origin (bottom-left corner)
        let petWidth = petSize
        let petHeight = petSize * 0.75

        // Make drop zone exactly 1.8x pet size for better centering
        let zoneScale: CGFloat = 1.8
        let zoneWidth = petWidth * zoneScale
        let zoneHeight = petHeight * zoneScale

        // Calculate pet center from its origin
        let petCenterX = petOrigin.x + petWidth / 2
        let petCenterY = petOrigin.y + petHeight / 2

        // Calculate zone origin so that zone center equals pet center
        let zoneX = petCenterX - zoneWidth / 2
        let zoneY = petCenterY - zoneHeight / 2

        // Shift zone to the left by half its width
        let shiftedZoneX = zoneX - zoneWidth / 2

        let zoneFrame = NSRect(
            x: shiftedZoneX,
            y: zoneY,
            width: zoneWidth,
            height: zoneHeight
        )

        // Use NSPanel for better behavior
        let dropZone = NSPanel(
            contentRect: zoneFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        // Use same level as pet window
        dropZone.level = .floating
        dropZone.isFloatingPanel = true
        // Semi-transparent red background
        dropZone.backgroundColor = NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 0.4)
        dropZone.isOpaque = false
        dropZone.alphaValue = 1.0
        dropZone.hasShadow = false
        dropZone.hidesOnDeactivate = false
        dropZone.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        dropZone.acceptsMouseMovedEvents = true
        dropZone.ignoresMouseEvents = true  // Ignore mouse events so pet window can be dragged

        // Create a drop view
        let dropView = FileDropContainerView(frame: NSRect(origin: .zero, size: zoneFrame.size))
        dropView.autoresizingMask = [.width, .height]
        dropView.dragHandler = { [weak self] fileURL in
            guard let self else { return }
            self.handleFileDrop(fileURL)
        }
        dropZone.contentView = dropView

        dropZone.orderFrontRegardless()
        self.dropZoneWindow = dropZone

        let debugMsg = """
        [PetWindowController] Drop zone INFO:
        Pet: \(petWidth)x\(petHeight) at origin \(petOrigin)
        Pet center: (\(petCenterX), \(petCenterY))
        Zone: \(zoneWidth)x\(zoneHeight) at (\(zoneX), \(zoneY))
        Zone center: (\(zoneX + zoneWidth/2), \(zoneY + zoneHeight/2))
        """
        print(debugMsg)

        // Write to file for debugging
        try? debugMsg.write(toFile: "/tmp/dropzone_debug.txt", atomically: true, encoding: .utf8)
    }

    private func setupTrackingArea() {
        // Use global mouse moved event to detect hover
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            guard let self, let window = self.petWindow else { return }

            let mouseLocation = NSEvent.mouseLocation
            let windowFrame = window.frame

            // Check if mouse is over the window
            let isOver = windowFrame.contains(mouseLocation)

            if isOver && !self.isHovering {
                // Mouse entered
                self.isHovering = true
                print("[PetWindowController] Mouse entered - pausing animation")
                self.animationController.stop()
            } else if !isOver && self.isHovering {
                // Mouse exited
                self.isHovering = false
                print("[PetWindowController] Mouse exited - resuming animation")
                // Resume animation
                let screen = self.chosenScreen()
                let screenVisibleFrame = screen.visibleFrame
                let notchArea = ScreenDetector.notchHeight
                let horizontalMargin: CGFloat = 300
                let verticalMargin: CGFloat = 200
                let bounds = CGRect(
                    x: screenVisibleFrame.midX - horizontalMargin / 2,
                    y: screenVisibleFrame.maxY - notchArea - verticalMargin,
                    width: horizontalMargin,
                    height: verticalMargin + 20
                )
                self.animationController.start(in: bounds, currentPos: window.frame.origin)
            }
        }

        print("[PetWindowController] Hover monitor setup")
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
        let rawPetSize = UserDefaults.standard.integer(forKey: SettingsKey.petSize)
        petSize = CGFloat(rawPetSize)
        print("[PetWindowController] loadSettings: rawPetSize=\(rawPetSize), petSize=\(petSize)")
        if petSize < PetWindowConfig.minSize || petSize == 0 {
            petSize = PetWindowConfig.baseSize  // Use larger default
            print("[PetWindowController] loadSettings: using baseSize \(PetWindowConfig.baseSize)")
        } else if petSize > PetWindowConfig.maxSize {
            petSize = PetWindowConfig.maxSize
            print("[PetWindowController] loadSettings: limited to maxSize \(PetWindowConfig.maxSize)")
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

// MARK: - File Dragging Support

/// Wrapper view that handles file drops by containing the hosting view
class FileDropContainerView: NSView {
    var dragHandler: ((URL) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        // Register for drag types
        registerForDraggedTypes([.fileURL])
        print("[FileDropContainerView] Registered for drag types")
        print("[FileDropContainerView] Frame: \(frame)")
        print("[FileDropContainerView] Window: \(String(describing: self.window))")
        try? "[FileDropContainerView] Initialized with frame: \(frame), window: \(String(describing: self.window))".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)

        // Add a tracking area to ensure we receive mouse events
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInActiveApp, .mouseMoved, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        print("[FileDropContainerView] Added tracking area")
    }

    // Check for active drag session to properly handle hit testing
    override func hitTest(_ point: NSPoint) -> NSView? {
        // Always check for drag operations first - return self to receive drag events
        if let currentEvent = NSApp.currentEvent {
            let isDragEvent = currentEvent.type == .leftMouseDragged ||
                             currentEvent.type == .leftMouseUp ||
                             currentEvent.type == .leftMouseDragged ||
                             currentEvent.type == .leftMouseDown
            if isDragEvent {
                print("[FileDropContainerView] hitTest - drag event detected, returning self")
                return self  // Receive all drag events
            }
        }
        // Otherwise, use default hit test so clicks reach PetView
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true  // Ensure we receive first mouse events
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        print("[FileDropContainerView] draggingEntered called!")
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let msg = "[FileDropContainerView] draggingEntered called at \(timestamp)\n"
        print(msg)
        try? msg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)

        // Try to extract file info
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            print("[FileDropContainerView] Dragging URLs: \(urls.map { $0.lastPathComponent })")
            try? "[FileDropContainerView] Dragging files: \(urls.map { $0.lastPathComponent }.joined(separator: ", "))".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
        }

        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        print("[FileDropContainerView] performDragOperation called!")
        let msg = "[FileDropContainerView] performDragOperation at \(Date())"
        try? msg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)

        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let fileURL = urls.first else {
            print("[FileDropContainerView] Failed to get file URL from pasteboard")
            try? "[FileDropContainerView] Failed to get URL".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
            return false
        }

        print("[FileDropContainerView] File dropped: \(fileURL.lastPathComponent)")
        print("[FileDropContainerView] File path: \(fileURL.path)")
        let fileMsg = "[FileDropContainerView] File: \(fileURL.lastPathComponent), path: \(fileURL.path)"
        try? fileMsg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)

        // Call handler if set
        if let dragHandler = dragHandler {
            print("[FileDropContainerView] Calling dragHandler...")
            try? "[FileDropContainerView] Calling dragHandler...".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
            dragHandler(fileURL)
            try? "[FileDropContainerView] dragHandler returned".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
        } else {
            print("[FileDropContainerView] ERROR: dragHandler is nil!")
            try? "[FileDropContainerView] ERROR: dragHandler is nil".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
        }

        return true
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        print("[FileDropContainerView] draggingExited called")
    }

    override func mouseDown(with event: NSEvent) {
        let msg = "[FileDropContainerView] mouseDown called at \(event.locationInWindow)\n"
        print(msg)
        try? msg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let msg = "[FileDropContainerView] rightMouseDown called at \(event.locationInWindow)\n"
        print(msg)
        try? msg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)

        // Post notification to show file selection menu
        NotificationCenter.default.post(name: .requestFileSelection, object: nil)
        super.rightMouseDown(with: event)
    }
}

extension PetWindowController: NSDraggingDestination {
    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let msg = "[PetWindowController] draggingEntered called at \(Date())"
        print(msg)
        try? msg.write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)

        guard let fileURL = extractFileURL(from: sender),
              isSupportedFile(fileURL) else {
            let errMsg = "[PetWindowController] Unsupported file or extraction failed"
            print(errMsg)
            try? errMsg.write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)
            return []
        }
        let okMsg = "[PetWindowController] File supported, returning .copy"
        print(okMsg)
        try? okMsg.write(toFile: "/tmp/pet_debug.log", atomically: true, encoding: .utf8)
        return .copy
    }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let fileURL = extractFileURL(from: sender),
              isSupportedFile(fileURL) else {
            return []
        }
        return .copy
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        print("[PetWindowController] performDragOperation called at \(Date())")

        guard let fileURL = extractFileURL(from: sender) else {
            print("[PetWindowController] Failed to extract file URL")
            return false
        }

        if !isSupportedFile(fileURL) {
            log.error("Unsupported file type: \(fileURL.pathExtension)")
            print("[PetWindowController] Unsupported file type: \(fileURL.pathExtension)")
            return false
        }

        log.info("File dropped on pet: \(fileURL.lastPathComponent)")
        print("[PetWindowController] File dropped: \(fileURL.lastPathComponent)")
        print("[PetWindowController] File path: \(fileURL.path)")

        // Handle the file drop (posts notification)
        handleFileDrop(fileURL)

        return true
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        print("[PetWindowController] draggingExited called")
    }

    private func extractFileURL(from sender: NSDraggingInfo) -> URL? {
        let pasteboard = sender.draggingPasteboard

        // Try to get file URLs from the pasteboard
        let options = [NSPasteboard.ReadingOptionKey.urlReadingFileURLsOnly: true]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              let fileURL = urls.first else {
            return nil
        }

        return fileURL as URL
    }

    private func isSupportedFile(_ url: URL) -> Bool {
        let supportedExtensions = ["md", "docx", "txt", "text"]
        let ext = url.pathExtension.lowercased()
        return supportedExtensions.contains(ext)
    }
}
