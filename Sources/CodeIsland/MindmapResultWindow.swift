import AppKit
import SwiftUI
import os.log
import UniformTypeIdentifiers

private let log = Logger(subsystem: "com.codeisland", category: "MindmapResult")

// MARK: - Mindmap Result Models

/// Result of mindmap generation
struct MindmapResult: Identifiable, Equatable {
    let id: UUID = UUID()
    let filename: String
    let format: MindmapFormat
    let content: String
    let timestamp: Date

    enum MindmapFormat: String {
        case mermaid = "Mermaid"
        case markdown = "Markdown"
        case json = "JSON"
    }

    static func == (lhs: MindmapResult, rhs: MindmapResult) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Window Controller

/// Window controller for displaying mindmap generation results
@MainActor
class MindmapResultWindow: NSWindowController {
    private var contentHostingView: NSHostingView<MindmapResultView>?

    override init(window: NSWindow?) {
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    convenience init() {
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Mindmap Result"
        window.center()
        window.isFloatingPanel = false
        window.level = .floating  // Use floating level to ensure visibility

        self.init(window: window)
    }

    func show(result: MindmapResult) {
        print("[MindmapResultWindow] show() called for: \(result.filename)")
        try? "[MindmapResultWindow] show() called".write(toFile: "/tmp/mindmap_window_debug.log", atomically: true, encoding: .utf8)

        guard let window = self.window else {
            print("[MindmapResultWindow] ERROR: window is nil!")
            return
        }

        print("[MindmapResultWindow] Window exists, setting up content...")
        try? "[MindmapResultWindow] Window exists".write(toFile: "/tmp/mindmap_window_debug.log", atomically: true, encoding: .utf8)

        // Create or update content view
        let contentView = MindmapResultView(result: result)
        contentHostingView = NSHostingView(rootView: contentView)
        window.contentView = contentHostingView

        print("[MindmapResultWindow] Content view set, showing window...")
        try? "[MindmapResultWindow] Showing window".write(toFile: "/tmp/mindmap_window_debug.log", atomically: true, encoding: .utf8)

        // Set window title with filename
        window.title = "思维导图 - \(result.filename)"

        // Use pop-up menu level for highest visibility (above all other windows)
        window.level = .popUpMenu

        // Set window size to be prominent
        window.setContentSize(NSSize(width: 900, height: 700))

        // Ensure window is on screen
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let windowSize = window.frame.size
            // Center in visible frame
            let x = screenFrame.origin.x + (screenFrame.width - windowSize.width) / 2
            let y = screenFrame.origin.y + (screenFrame.height - windowSize.height) / 2
            window.setFrameOrigin(NSPoint(x: max(0, x), y: max(0, y)))
        }

        // Make the window key and bring to front immediately
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()

        // Activate app and bring to front
        NSApp.activate(ignoringOtherApps: true)

        print("[MindmapResultWindow] Window shown immediately, frame: \(window.frame)")
        print("[MindmapResultWindow] Window visible: \(window.isVisible)")
        print("[MindmapResultWindow] Window level: \(window.level.rawValue)")
        try? "[MindmapResultWindow] Window displayed successfully".write(toFile: "/tmp/mindmap_window_debug.log", atomically: true, encoding: .utf8)

        // CRITICAL: Send notification AFTER window is actually shown to sync PetView animation timing
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .mindmapResultWindowShown, object: result)
            print("[MindmapResultWindow] Posted mindmapResultWindowShown notification")
        }

        log.info("Mindmap result window displayed for \(result.filename)")

        print("[MindmapResultWindow] Window shown, frame: \(window.frame)")
        print("[MindmapResultWindow] Window visible: \(window.isVisible)")
        print("[MindmapResultWindow] Window level: \(window.level.rawValue)")
        try? "[MindmapResultWindow] Window displayed successfully".write(toFile: "/tmp/mindmap_window_debug.log", atomically: true, encoding: .utf8)

        log.info("Mindmap result window displayed for \(result.filename)")
    }
}

// MARK: - SwiftUI View

/// SwiftUI view for displaying mindmap results
struct MindmapResultView: View {
    let result: MindmapResult

    @State private var selectedFormat: FormatTab = .mermaid
    @Environment(\.colorScheme) private var colorScheme

    enum FormatTab: String, CaseIterable {
        case mermaid = "Mermaid"
        case markdown = "Markdown"
        case json = "JSON"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.filename)
                        .font(.headline)
                    Text(formatTimestamp(result.timestamp))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Format picker
                Picker("Format", selection: $selectedFormat) {
                    ForEach(FormatTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            .padding()
            .background(colorScheme == .dark ? Color(white: 0.15) : Color(white: 0.95))

            Divider()

            // Content
            ScrollView {
                Text(displayContent)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }

            Divider()

            // Footer actions
            HStack {
                Button("Copy") {
                    copyToClipboard()
                }
                .keyboardShortcut("c", modifiers: [.command])

                Button("Export...") {
                    exportToFile()
                }

                Spacer()

                Button("Close") {
                    closeWindow()
                }
                .keyboardShortcut(.escape)
            }
            .padding()
            .background(colorScheme == .dark ? Color(white: 0.15) : Color(white: 0.95))
        }
        .frame(minWidth: 400, minHeight: 300)
    }

    private var displayContent: String {
        // Determine content based on original format
        switch result.format {
        case .mermaid:
            return result.content
        case .markdown:
            return result.content
        case .json:
            return result.content
        }
    }

    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(displayContent, forType: .string)
        log.info("Mindmap content copied to clipboard")
    }

    private func exportToFile() {
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = result.filename.replacingOccurrences(of: ".", with: "-mindmap.")

        switch result.format {
        case .mermaid:
            savePanel.allowedContentTypes = [.plainText, .text]
            savePanel.nameFieldStringValue = result.filename.replacingOccurrences(of: ".", with: "-mindmap.mmd")
        case .markdown:
            savePanel.allowedContentTypes = [.text]
            savePanel.nameFieldStringValue = result.filename.replacingOccurrences(of: ".", with: "-mindmap.md")
        case .json:
            savePanel.allowedContentTypes = [.json]
            savePanel.nameFieldStringValue = result.filename.replacingOccurrences(of: ".", with: "-mindmap.json")
        }

        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else { return }

            do {
                try displayContent.write(to: url, atomically: true, encoding: .utf8)
                log.info("Mindmap exported to \(url.path)")
            } catch {
                log.error("Failed to export mindmap: \(error)")
            }
        }
    }

    private func formatTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func closeWindow() {
        if let window = NSApp.keyWindow as? NSPanel {
            window.close()
        }
    }
}
