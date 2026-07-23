import AppKit
import UniformTypeIdentifiers

/// A window that receives drag events and forwards them
class FileDropReceiverWindow: NSWindowController, NSWindowDelegate {
    private var receiverWindow: NSWindow?
    private var dropView: DropReceiverView?
    var dragHandler: ((URL) -> Void)?

    convenience init() {
        // Larger, more visible drop zone
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 90),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        // Use popUpMenu level for highest visibility and proper event routing
        window.level = .popUpMenu  // Higher than floating, ensures drag events work
        window.backgroundColor = .clear  // Transparent background
        window.isOpaque = false
        window.ignoresMouseEvents = false  // CRITICAL: must accept mouse events for drag-drop
        window.acceptsMouseMovedEvents = true  // Also important for drag tracking

        self.init(window: window)

        // Set up window delegate
        window.delegate = self

        // Create a custom view that handles drops
        let dropView = DropReceiverView()
        dropView.frame = NSRect(x: 0, y: 0, width: 120, height: 90)  // Match window size
        dropView.autoresizingMask = [.width, .height]
        window.contentView = dropView
        self.dropView = dropView

        self.receiverWindow = window

        print("[FileDropReceiverWindow] Initialized with transparent window at popUpMenu level (\(window.level.rawValue))")
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        print("[FileDropReceiverWindow] Window became key")
    }

    func windowDidBecomeMain(_ notification: Notification) {
        print("[FileDropReceiverWindow] Window became main")
    }

    func window(_ window: NSWindow, shouldDragDocumentWith event: NSEvent, from dragOrigin: NSPoint, with pasteboard: NSPasteboard) -> Bool {
        print("[FileDropReceiverWindow] shouldDragDocumentWith called")
        return true
    }

    func positionOver(petFrame: NSRect) {
        guard let receiver = receiverWindow else { return }

        // Calculate drop zone frame to center over pet
        let zoneWidth = receiver.frame.width
        let zoneHeight = receiver.frame.height

        // Calculate pet center
        let petCenterX = petFrame.midX
        let petCenterY = petFrame.midY

        // Position drop zone centered on pet
        let zoneX = petCenterX - zoneWidth / 2
        let zoneY = petCenterY - zoneHeight / 2

        receiver.setFrameOrigin(NSPoint(x: zoneX, y: zoneY))

        // Debug logging
        let debugMsg = """
        [FileDropReceiverWindow] positionOver called:
        Pet frame: \(petFrame)
        Pet center: (\(petCenterX), \(petCenterY))
        Zone size: \(zoneWidth)x\(zoneHeight)
        New zone origin: (\(zoneX), \(zoneY))
        Zone frame after positioning: \(receiver.frame)
        Zone visible: \(receiver.isVisible)
        """
        print(debugMsg)
        try? debugMsg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
    }

    func show() {
        guard let window = receiverWindow else { return }
        print("[FileDropReceiverWindow] show() called")

        // CRITICAL: Force app activation to receive drag-drop events
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps: true)

        // CRITICAL: Ensure window can receive drag-drop events
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true

        // Order window front
        window.orderFrontRegardless()

        // Make window key to receive events
        window.makeKeyAndOrderFront(nil)

        // Double-check window is set up correctly
        if let contentView = window.contentView as? DropReceiverView {
            contentView.registerForDraggedTypes([.fileURL])
        }

        print("[FileDropReceiverWindow] Window shown with full activation, level: \(window.level.rawValue)")
        try? "[FileDropReceiverWindow] Window shown and activated".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
    }

    func hide() {
        receiverWindow?.orderOut(nil)
    }

    func updateDragHandler(_ handler: @escaping (URL) -> Void) {
        self.dragHandler = handler
        self.dropView?.dragHandler = handler
        print("[FileDropReceiverWindow] Drag handler updated")
    }
}

/// AppKit view that handles file drops using NSDraggingDestination
class DropReceiverView: NSView {
    var dragHandler: ((URL) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Register for drag types - do this in commonInit
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        // Register for drag types BEFORE any other setup
        registerForDraggedTypes([.fileURL])
        print("[DropReceiverView] Registered for drag types")

        // Transparent background
        self.wantsLayer = true
        self.layer?.backgroundColor = NSColor.clear.cgColor  // Transparent
        print("[DropReceiverView] Set transparent background")

        // Add tracking area for mouse events
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInActiveApp, .mouseMoved, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        print("[DropReceiverView] Added tracking area")
    }

    override var acceptsFirstResponder: Bool {
        return true
    }

    // Temporarily always return self to ensure drag events are received
    override func hitTest(_ point: NSPoint) -> NSView? {
        return self
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        print("[DropReceiverView] draggingEntered called!")
        try? "[DropReceiverView] draggingEntered called".write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        print("[DropReceiverView] draggingUpdated called!")
        return .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo?) -> Bool {
        print("[DropReceiverView] prepareForDragOperation called!")
        return true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        print("[DropReceiverView] performDragOperation called!")

        let pasteboard = sender.draggingPasteboard
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let fileURL = urls.first else {
            print("[DropReceiverView] Failed to get file URL from pasteboard")
            return false
        }

        print("[DropReceiverView] File dropped: \(fileURL.lastPathComponent)")
        print("[DropReceiverView] File path: \(fileURL.path)")

        // Call handler if set
        if let handler = dragHandler {
            print("[DropReceiverView] Calling dragHandler...")
            handler(fileURL)
        } else {
            print("[DropReceiverView] WARNING: dragHandler is nil!")
        }

        return true
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        print("[DropReceiverView] draggingExited called")
    }

    // Track mouse events for debugging
    override func mouseEntered(with event: NSEvent) {
        print("[DropReceiverView] mouseEntered called")
    }

    override func mouseMoved(with event: NSEvent) {
        // Log occasionally to avoid spam
        let timestamp = event.timestamp
        if Int(timestamp) % 5 == 0 {
            print("[DropReceiverView] mouseMoved at \(event.locationInWindow)")
        }
    }

    override func mouseExited(with event: NSEvent) {
        print("[DropReceiverView] mouseExited called")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        print("[DropReceiverView] acceptsFirstMouse called")
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let msg = "[DropReceiverView] mouseDown called at \(event.locationInWindow)\n"
        print(msg)
        try? msg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let msg = "[DropReceiverView] rightMouseDown called at \(event.locationInWindow)\n"
        print(msg)
        try? msg.write(toFile: "/tmp/drag_debug.log", atomically: true, encoding: .utf8)

        // Post notification to show file selection menu
        NotificationCenter.default.post(name: .requestFileSelection, object: nil)

        super.rightMouseDown(with: event)
    }
}
