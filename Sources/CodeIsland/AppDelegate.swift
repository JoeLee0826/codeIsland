import AppKit
import SwiftUI
import os.log
import CodeIslandCore
import Combine

// MARK: - Notification Names

extension Notification.Name {
    static let fileDroppedOnPet = Notification.Name("fileDroppedOnPet")
    static let mindmapProcessingComplete = Notification.Name("mindmapProcessingComplete")
    static let mindmapResultWindowShown = Notification.Name("mindmapResultWindowShown")
    static let mindmapProgressUpdate = Notification.Name("mindmapProgressUpdate")
    static let requestFileSelection = Notification.Name("requestFileSelection")
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    nonisolated private static let log = Logger(subsystem: "com.codeisland", category: "AppDelegate")

    var panelController: PanelWindowController?
    var petController: PetWindowController?
    private var hookServer: HookServer?
    private var hookRecoveryTimer: Timer?
    private var lastHookCheck: Date = .distantPast
    private var globalShortcutMonitor: Any?
    private var localShortcutMonitor: Any?
    let appState = AppState()

    // File drop handling
    private var fileDropHandler: FileDropHandler?
    private var mindmapResultWindow: MindmapResultWindow?
    private var lastShownResultId: UUID?  // Prevent duplicate popups
    private var lastProcessedFile: URL?  // Prevent duplicate processing
    private var processingFile: URL?  // Track currently processing file
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Create menu bar menu for file processing
        setupMenuBarMenu()

        ProcessInfo.processInfo.disableAutomaticTermination("CodeIsland must stay running")
        ProcessInfo.processInfo.disableSuddenTermination()
        // Pre-set app icon so Dock/menu bar use the packaged bundle icon.
        NSApp.applicationIconImage = SettingsWindowController.bundleAppIcon()
        SettingsWindowController.shared.appState = appState
        StatusItemController.shared.startObserving()
        // Start HookServer BEFORE installing hooks into CLI configs.
        // If we write settings.json first, Claude Code picks up the new hooks
        // immediately but the socket isn't listening yet — PermissionRequest
        // hooks get no response and Claude Code denies them.
        hookServer = HookServer(appState: appState)
        hookServer?.start()
        RemoteManager.shared.onDisconnect = { [weak appState] hostId in
            appState?.removeRemoteSessions(hostId: hostId)
        }

        // Hook installation does subprocess version detection plus disk I/O —
        // keep it off the main thread so app launch isn't blocked even when a
        // CLI binary hangs. See #139.
        Task.detached(priority: .userInitiated) {
            if ConfigInstaller.install() {
                Self.log.info("Hooks installed")
            } else {
                Self.log.warning("Failed to install hooks")
            }
        }

        panelController = PanelWindowController(appState: appState)
        panelController?.showPanel()

        // Desktop pet (optional feature)
        print("[AppDelegate] Creating PetWindowController")
        petController = PetWindowController(appState: appState)
        print("[AppDelegate] PetWindowController created")
        // Use register(defaults:) for first launch, but also check if not set (defaults to false when missing)
        let petEnabled = UserDefaults.standard.object(forKey: SettingsKey.petEnabled) == nil
            ? SettingsDefaults.petEnabled
            : UserDefaults.standard.bool(forKey: SettingsKey.petEnabled)
        print("[AppDelegate] Desktop pet enabled: \(petEnabled)")
        Self.log.info("Desktop pet enabled: \(petEnabled)")
        if petEnabled {
            Self.log.info("Calling showPet()")
            print("[AppDelegate] Calling showPet()...")
            petController?.showPet()
            print("[AppDelegate] showPet() returned")
        }

        // Initialize file drop handler for mindmap generation
        print("[AppDelegate] Creating FileDropHandler...")
        fileDropHandler = FileDropHandler()
        print("[AppDelegate] FileDropHandler created: \(fileDropHandler != nil)")
        mindmapResultWindow = MindmapResultWindow()
        setupFileDropHandling()

        // Pre-request TCC permission for common folders so drag-drop
        // doesn't trigger a security prompt mid-processing.
        preconditionTCCAccess()

        appState.startSessionDiscovery()
        appState.startCodexAppServerWatcher()
        RemoteManager.shared.startup()

        // Buddy bridge (opt-in): mirrors the Dynamic Island onto the companion
        // device and routes its button press back to TerminalActivator.
        ESP32StatePublisher.shared.attach(appState)
        ESP32BridgeManager.shared.onFocusRequest = { [weak appState] mascot in
            guard let appState else { return }
            ESP32FocusCoordinator.handle(mascot: mascot, appState: appState)
        }
        ESP32BridgeManager.shared.onControlCommand = { [weak appState] command in
            guard let appState else { return }
            appState.handleBuddyControlCommand(command)
        }
        let buddyEnabled = UserDefaults.standard.bool(forKey: SettingsKey.esp32BridgeEnabled)
        let buddySyncInterval = UserDefaults.standard.double(forKey: SettingsKey.esp32HeartbeatSeconds)
        let buddyBrightness = UserDefaults.standard.double(forKey: SettingsKey.buddyScreenBrightnessPercent)
        let buddyScreenOrientation = BuddyScreenOrientation(
            settingsValue: UserDefaults.standard.string(forKey: SettingsKey.buddyScreenOrientation)
        )
        ESP32StatePublisher.shared.configure(
            enabled: buddyEnabled,
            heartbeatSeconds: buddySyncInterval > 0 ? buddySyncInterval : SettingsDefaults.esp32HeartbeatSeconds,
            brightnessPercent: buddyBrightness > 0 ? buddyBrightness : SettingsDefaults.buddyScreenBrightnessPercent,
            screenOrientation: buddyScreenOrientation
        )

        // Hooks auto-recovery: periodic + app activation trigger
        hookRecoveryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkAndRepairHooks()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.checkAndRepairHooks()
            }
        }

        #if DEBUG
        // Preview mode: inject mock data if --preview flag is present
        if let scenario = DebugHarness.requestedScenario() {
            Self.log.debug("Loading scenario: \(scenario.rawValue)")
            DebugHarness.apply(scenario, to: appState)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                if appState.surface == .collapsed {
                    withAnimation(NotchAnimation.pop) {
                        appState.surface = .sessionList
                    }
                }
            }
            return
        }
        #endif

        // Sparkle runs scheduled checks itself on the cadence declared in
        // Info.plist (SUScheduledCheckInterval). Start the updater once — it
        // no-ops for Homebrew-installed builds (brew owns those upgrades).
        UpdateChecker.shared.start()

        SoundManager.shared.playBoot()
        setupGlobalShortcut()

        // Boot animation: brief expand to confirm app is running
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard appState.surface == .collapsed else { return }
            withAnimation(NotchAnimation.pop) {
                appState.surface = .sessionList
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if case .sessionList = appState.surface {
                withAnimation(NotchAnimation.close) {
                    appState.surface = .collapsed
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hookRecoveryTimer?.invalidate()
        teardownGlobalShortcut()
        appState.saveSessions()
        RemoteManager.shared.shutdown()
        hookServer?.stop()
        appState.stopCodexAppServerWatcher()
        appState.stopSessionDiscovery()
    }

    // MARK: - Global Shortcuts

    func setupGlobalShortcut() {
        teardownGlobalShortcut()

        // Collect all enabled shortcut bindings, skip duplicates (first wins)
        var bindings: [(keyCode: UInt16, mods: NSEvent.ModifierFlags, action: ShortcutAction)] = []
        var seen: Set<String> = []
        for action in ShortcutAction.allCases {
            guard action.isEnabled else { continue }
            let b = action.binding
            let key = "\(b.keyCode)-\(b.modifiers.rawValue)"
            guard seen.insert(key).inserted else { continue }
            bindings.append((b.keyCode, b.modifiers, action))
        }
        guard !bindings.isEmpty else { return }

        let handler: (NSEvent) -> Bool = { [weak self] event in
            let eventMods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            for b in bindings where event.keyCode == b.keyCode && eventMods == b.mods {
                Task { @MainActor in self?.executeShortcut(b.action) }
                return true
            }
            return false
        }

        globalShortcutMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            _ = handler(event)
        }
        localShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handler(event) ? nil : event
        }
    }

    private func teardownGlobalShortcut() {
        if let m = globalShortcutMonitor { NSEvent.removeMonitor(m) }
        if let m = localShortcutMonitor { NSEvent.removeMonitor(m) }
        globalShortcutMonitor = nil
        localShortcutMonitor = nil
    }

    private func executeShortcut(_ action: ShortcutAction) {
        switch action {
        case .togglePanel:
            if appState.surface.isExpanded {
                withAnimation(NotchAnimation.close) { appState.surface = .collapsed }
            } else {
                withAnimation(NotchAnimation.open) {
                    appState.surface = .sessionList
                    appState.cancelCompletionQueue()
                    if appState.activeSessionId == nil {
                        appState.activeSessionId = appState.sessions.keys.sorted().first
                    }
                }
            }
        case .approve:
            appState.approvePermission()
        case .approveAlways:
            appState.approvePermission(always: true)
        case .deny:
            appState.denyPermission()
        case .skipQuestion:
            appState.skipQuestion()
        case .jumpToTerminal:
            if let id = appState.activeSessionId, let session = appState.sessions[id] {
                TerminalActivator.activate(session: session, sessionId: id)
            }
        }
    }

    private func checkAndRepairHooks() {
        guard Date().timeIntervalSince(lastHookCheck) > 60 else { return }
        lastHookCheck = Date()
        // verifyAndRepair walks every enabled CLI and rewrites settings on
        // disk — keep it off the main thread so the activation observer (fires
        // on every app switch) can't stutter the UI. See #139.
        Task.detached(priority: .background) {
            let repaired = ConfigInstaller.verifyAndRepair()
            if !repaired.isEmpty {
                Self.log.info("Auto-repaired hooks for: \(repaired.joined(separator: ", "))")
            }
        }
    }

    // MARK: - File Drop Handling

    /// Touch files in common folders once at startup so TCC records the grant,
    /// instead of prompting mid-drag-drop processing.
    private func preconditionTCCAccess() {
        let folders: [URL] = [
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
            FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first,
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
        ].compactMap { $0 }

        DispatchQueue.global(qos: .utility).async {
            for folder in folders {
                if let contents = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                    // Touch the first entry to establish TCC grant for the folder
                    _ = contents.first.map { try? FileManager.default.attributesOfItem(atPath: $0.path) }
                    Self.log.info("TCC precheck OK: \(folder.path)")
                } else {
                    Self.log.warning("TCC precheck failed for \(folder.path)")
                }
            }
        }
    }

    private func setupFileDropHandling() {
        let timestamp = Date()
        print("[AppDelegate] setupFileDropHandling called at \(timestamp)")
        try? "[AppDelegate] setupFileDropHandling called at \(timestamp)".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

        // Listen for file drops on pet
        NotificationCenter.default.addObserver(
            forName: .fileDroppedOnPet,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            print("[AppDelegate] FileDroppedOnPet notification received!")
            guard let self, let fileURL = notification.object as? URL else {
                print("[AppDelegate] Failed to extract fileURL from notification")
                return
            }

            // Prevent duplicate processing
            if self.lastProcessedFile == fileURL {
                print("[AppDelegate] Skipping duplicate file: \(fileURL.lastPathComponent)")
                return
            }

            // Prevent processing if already processing
            if self.processingFile != nil {
                print("[AppDelegate] Already processing a file, skipping: \(fileURL.lastPathComponent)")
                return
            }

            Self.log.info("File dropped on pet: \(fileURL.lastPathComponent)")
            print("[AppDelegate] File dropped on pet: \(fileURL.path)")
            print("[AppDelegate] FileDropHandler exists: \(self.fileDropHandler != nil)")

            try? "[AppDelegate] Processing file: \(fileURL.lastPathComponent)".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

            // Mark as processing
            self.processingFile = fileURL

            // Process file
            Task { @MainActor in
                print("[AppDelegate] Calling processFile...")
                try? "[AppDelegate] Calling processFile...".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)
                await self.fileDropHandler?.processFile(fileURL)
                print("[AppDelegate] processFile returned")
                try? "[AppDelegate] processFile returned".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

                // Mark as processed
                self.lastProcessedFile = fileURL
                self.processingFile = nil
            }
        }

        // Listen for file selection requests (double-click on pet)
        NotificationCenter.default.addObserver(
            forName: .requestFileSelection,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            print("[AppDelegate] File selection requested via double-click")
            self.selectFileForMindmap()
        }

        // Listen for processing completion using traditional observer (more reliable than Combine)
        NotificationCenter.default.addObserver(
            forName: .mindmapProcessingComplete,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self else { return }

            let timestamp = Date()
            print("[AppDelegate] ======================= MindmapProcessingComplete notification received at \(timestamp)!")
            try? "[AppDelegate] Notification received at \(timestamp)".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

            guard let result = notification.object as? MindmapResult else {
                print("[AppDelegate] Failed to extract MindmapResult from notification")
                try? "[AppDelegate] ERROR: Failed to extract MindmapResult".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)
                return
            }

            print("[AppDelegate] Result ID: \(result.id)")
            print("[AppDelegate] Last shown ID: \(self.lastShownResultId?.uuidString ?? "nil")")

            // Prevent duplicate popups for the same result
            // TEMPORARILY DISABLED for debugging
            // if self.lastShownResultId == result.id {
            //     print("[AppDelegate] Skipping duplicate popup for result: \(result.id)")
            //     try? "[AppDelegate] SKIPPED duplicate popup".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)
            //     return
            // }
            self.lastShownResultId = result.id

            print("[AppDelegate] NEW popup - setting lastShownResultId to: \(result.id)")
            try? "[AppDelegate] NEW popup - ID: \(result.id.uuidString)".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

            Self.log.info("Mindmap processing complete: \(result.filename)")
            print("[AppDelegate] Showing result window for: \(result.filename)")

            // Show result window
            self.mindmapResultWindow?.show(result: result)
            print("[AppDelegate] show() called")
        }

        print("[AppDelegate] Notification observers registered")
        try? "[AppDelegate] setupFileDropHandling complete".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)
    }

    // MARK: - Menu Bar Menu

    private func setupMenuBarMenu() {
        // Create main app menu
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = mainMenu

        let fileMenu = NSMenu()
        let fileMenuItem = NSMenuItem(title: "文件", action: nil, keyEquivalent: "")
        fileMenuItem.submenu = fileMenu

        let selectFileItem = NSMenuItem(title: "选择文件生成思维导图...", action: #selector(selectFileForMindmap), keyEquivalent: "o")
        selectFileItem.target = self  // Important: set target to self
        fileMenu.addItem(selectFileItem)
        fileMenu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "退出", action: #selector(terminateApp), keyEquivalent: "q")
        quitItem.target = self  // Important: set target to self
        fileMenu.addItem(quitItem)

        mainMenu.addItem(fileMenuItem)

        NSApp.mainMenu = mainMenu

        print("[AppDelegate] Main menu created with File menu")
    }

    @objc private func selectFileForMindmap() {
        print("[AppDelegate] selectFileForMindmap called")
        try? "[AppDelegate] selectFileForMindmap called".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        panel.begin { [weak self] response in
            if response == .OK, let url = panel.url {
                print("[AppDelegate] File selected: \(url.lastPathComponent)")
                try? "[AppDelegate] File selected: \(url.lastPathComponent)".write(toFile: "/tmp/app_delegate_debug.log", atomically: true, encoding: .utf8)

                // CRITICAL: Send notification on MAIN THREAD to trigger animation and progress UI
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .fileDroppedOnPet, object: url)
                    print("[AppDelegate] Posted fileDroppedOnPet notification on main thread")
                }

                // Then process file
                Task { @MainActor in
                    print("[AppDelegate] Calling FileDropHandler...")
                    await self?.fileDropHandler?.processFile(url)
                    print("[AppDelegate] processFile returned")
                }
            }
        }
    }

    @objc private func terminateApp() {
        NSApp.terminate(nil)
    }

}
