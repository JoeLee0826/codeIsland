import AppKit
import SwiftUI
import os.log
import UniformTypeIdentifiers

private let log = Logger(subsystem: "com.codeisland", category: "MindmapResult")

// MARK: - Mindmap Result Models

/// Result of mindmap generation
struct MindmapResult: Identifiable, Equatable {
    let id = UUID()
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
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        window.title = "Mindmap Result"
        window.center()
        window.isFloatingPanel = false
        window.level = .normal
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .clear

        self.init(window: window)
    }

    func show(result: MindmapResult) {
        print("[MindmapResultWindow] show() called for: \(result.filename)")

        guard let window = self.window else {
            print("[MindmapResultWindow] ERROR: window is nil!")
            return
        }

        // Create content view
        let contentView = MindmapResultView(result: result)
        contentHostingView = NSHostingView(rootView: contentView)
        window.contentView = contentHostingView

        // Set window title
        window.title = "思维导图 - \(result.filename)"

        // Center window
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let windowSize = window.frame.size
            let x = screenFrame.origin.x + (screenFrame.width - windowSize.width) / 2
            let y = screenFrame.origin.y + (screenFrame.height - windowSize.height) / 2
            window.setFrameOrigin(NSPoint(x: max(0, x), y: max(0, y)))
        }

        // Show window
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)

        print("[MindmapResultWindow] Window shown")

        // Send notification after window is shown
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .mindmapResultWindowShown, object: result)
        }

        log.info("Mindmap result window displayed for \(result.filename)")
    }
}

// MARK: - SwiftUI View

/// SwiftUI view for displaying mindmap results
struct MindmapResultView: View {
    let result: MindmapResult

    @State private var selectedTab: ViewTab = .graphical
    @Environment(\.colorScheme) private var colorScheme

    enum ViewTab: String, CaseIterable {
        case graphical = "图形化"
        case code = "源码"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                // Colored dot accent
                Circle()
                    .fill(
                        LinearGradient(colors: [.blue, .purple],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                    Text(result.filename)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(formatTimestamp(result.timestamp))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // View picker — labelsHidden fixes the vertical "视图" squeeze
                Picker(selection: $selectedTab) {
                    ForEach(ViewTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(colorScheme == .dark ? AnyShapeStyle(Color(white: 0.13)) : AnyShapeStyle(Color(white: 0.97)))

            Divider()

            // Content
            Group {
                switch selectedTab {
                case .graphical:
                    MindmapGraphicalView(mermaidCode: result.content)
                case .code:
                    ScrollView {
                        Text(result.content)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Footer actions
            HStack(spacing: 10) {
                Button {
                    copyToClipboard()
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .keyboardShortcut("c", modifiers: [.command])

                Button {
                    exportToFile()
                } label: {
                    Label("导出...", systemImage: "square.and.arrow.up")
                }

                Spacer()

                Button("关闭") {
                    closeWindow()
                }
                .keyboardShortcut(.escape)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(colorScheme == .dark ? AnyShapeStyle(Color(white: 0.13)) : AnyShapeStyle(Color(white: 0.97)))
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(colorScheme == .dark ? Color(white: 0.09) : Color(white: 1))
    }

    private func copyToClipboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(result.content, forType: .string)
        log.info("Mindmap content copied to clipboard")
    }

    private func exportToFile() {
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = result.filename.replacingOccurrences(of: ".", with: "-mindmap.")
        savePanel.allowedContentTypes = [.plainText, .text]
        savePanel.nameFieldStringValue = result.filename.replacingOccurrences(of: ".", with: "-mindmap.mmd")

        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else { return }

            do {
                try self.result.content.write(to: url, atomically: true, encoding: .utf8)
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

