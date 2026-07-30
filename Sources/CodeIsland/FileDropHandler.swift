import Foundation
import AppKit
import os.log

private let log = Logger(subsystem: "com.codeisland", category: "FileDrop")

/// Append debug log to file (helper function)
private func appendLog(_ message: String) {
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let logMessage = "[\(timestamp)] \(message)\n"
    if let data = logMessage.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: "/tmp/fileDropHandler_debug.log") {
            if let handle = try? FileHandle(forWritingTo: URL(fileURLWithPath: "/tmp/fileDropHandler_debug.log")) {
                handle.seekToEndOfFile()
                handle.write(data)
                handle.closeFile()
            }
        } else {
            try? data.write(to: URL(fileURLWithPath: "/tmp/fileDropHandler_debug.log"))
        }
    }
    print(message)  // Also print to console
}

/// Handles file drops on the desktop pet and coordinates mindmap generation
@MainActor
@Observable
class FileDropHandler {
    var processingState: ProcessingState = .idle
    var lastResult: MindmapResult?
    private var isProcessing = false  // Flag to prevent concurrent processing

    enum ProcessingState: Equatable {
        case idle
        case processing(filename: String, progress: Double)
        case completed(result: MindmapResult)
        case error(message: String)

        static func == (lhs: ProcessingState, rhs: ProcessingState) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle):
                return true
            case (.processing(let lFile, let lProg), .processing(let rFile, let rProg)):
                return lFile == rFile && lProg == rProg
            case (.completed(let lRes), .completed(let rRes)):
                return lRes.id == rRes.id
            case (.error(let lMsg), .error(let rMsg)):
                return lMsg == rMsg
            default:
                return false
            }
        }
    }

    private let processQueue = DispatchQueue(label: "com.codeisland.fileProcessing", qos: .userInitiated)

    func processFile(_ url: URL, preferredFormat: MindmapResult.MindmapFormat = .mermaid) async {
        // Prevent concurrent processing
        guard !isProcessing else {
            print("[FileDropHandler] Already processing, rejecting new file: \(url.lastPathComponent)")
            appendLog("[FileDropHandler] Already processing, rejecting: \(url.lastPathComponent)")
            return
        }

        let filename = url.lastPathComponent
        print("[FileDropHandler] ===== Starting processFile for: \(filename) =====")
        log.info("Processing file: \(filename)")
        appendLog("[FileDropHandler] Processing file: \(filename)")

        isProcessing = true
        processingState = .processing(filename: filename, progress: 0.0)

        // Ensure isProcessing is always reset
        defer {
            print("[FileDropHandler] ===== processFile completed, resetting isProcessing =====")
            isProcessing = false
        }

        // CRITICAL: Send immediate progress notification to trigger UI animation
        await MainActor.run {
            print("[FileDropHandler] Sending initial progress notification")
            NotificationCenter.default.post(
                name: .mindmapProgressUpdate,
                object: ["filename": filename, "progress": 0.0]
            )
        }

        do {
            let content = try await processMindmap(for: url, format: preferredFormat)
            appendLog("[FileDropHandler] Content generated, length: \(content.count)")

            let result = MindmapResult(
                filename: filename,
                format: preferredFormat,
                content: content,
                timestamp: Date()
            )

            processingState = .completed(result: result)
            lastResult = result

            // Post notification on main thread to ensure observer receives it
            let timestamp = Date()
            print("[FileDropHandler] Posting mindmapProcessingComplete at \(timestamp), result ID: \(result.id)")
            appendLog("[FileDropHandler] Posting notification at \(timestamp), ID: \(result.id)")

            await MainActor.run {
                NotificationCenter.default.post(
                    name: .mindmapProcessingComplete,
                    object: result
                )
                print("[FileDropHandler] Notification posted on main thread")
                appendLog("[FileDropHandler] Notification posted on main thread")
            }

            log.info("Mindmap generation completed for \(filename)")
            print("[FileDropHandler] Notification posted for \(filename)")
            appendLog("[FileDropHandler] Notification posted")
            appendLog("[FileDropHandler] Mindmap generation completed, posting notification")
        } catch {
            print("[FileDropHandler] Mindmap generation failed: \(error)")
            appendLog("[FileDropHandler] ERROR: \(error.localizedDescription)")
            processingState = .error(message: error.localizedDescription)
            log.error("Mindmap generation failed: \(error)")
        }
        // Note: isProcessing reset via defer block
    }

    private func processMindmap(for url: URL, format: MindmapResult.MindmapFormat) async throws -> String {
        print("[FileDropHandler] Starting mindmap processing for: \(url.lastPathComponent)")

        let filename = url.lastPathComponent

        // Start with initial progress
        updateProgressForFile(filename, 0.05)
        try await Task.sleep(nanoseconds: 200_000_000)  // 0.2s

        // Start continuous progress simulation in background
        startContinuousProgress(filename: filename)

        updateProgressForFile(filename, 0.1)
        try await Task.sleep(nanoseconds: 200_000_000)  // 0.2s

        // Read file content directly
        let fileContent: String
        do {
            fileContent = try String(contentsOf: url, encoding: .utf8)
            print("[FileDropHandler] File content loaded, length: \(fileContent.count)")
        } catch {
            print("[FileDropHandler] Failed to read file: \(error)")
            throw FileDropError.cliError("无法读取文件: \(error.localizedDescription)")
        }

        // Call Claude Code CLI with mindmap-generator skill
        let formatInstruction: String
        switch format {
        case .mermaid:
            formatInstruction = "请使用 Mermaid 格式输出思维导图"
        case .markdown:
            formatInstruction = "请使用 Markdown 列表格式输出思维导图"
        case .json:
            formatInstruction = "请使用 JSON 格式输出思维导图"
        }

        print("[FileDropHandler] Calling Claude Code CLI with content (length: \(fileContent.count))")

        let result = try await callClaudeCLI(
            fileContent: fileContent,
            formatInstruction: formatInstruction,
            filename: filename
        )

        // Stop continuous progress and smoothly finish
        stopContinuousProgress()

        // Smooth completion animation
        let currentProgress = getCurrentProgress()
        let remaining = 1.0 - currentProgress
        let steps = 5  // Fewer steps for faster completion
        for i in 1...steps {
            let newProgress = currentProgress + (remaining * Double(i) / Double(steps))
            updateProgressForFile(filename, min(newProgress, 1.0))
            try await Task.sleep(nanoseconds: 50_000_000)  // 0.05s per step (faster)
        }

        // Final update to ensure exactly 100%
        updateProgressForFile(filename, 1.0)

        return result
    }

    private var progressTimer: Timer?

    private func startContinuousProgress(filename: String) {
        // Stop any existing timer
        progressTimer?.invalidate()

        var currentProgress = 0.12  // Start from 12% (after initial 0.1)
        let targetProgress = 0.95  // Increase to 95% to cover CLI call time
        let increment = 0.02
        let interval: TimeInterval = 0.15

        print("[FileDropHandler] Starting continuous progress from \(currentProgress) to \(targetProgress)")

        // Use RunLoop.main to ensure timer runs on main thread
        progressTimer = Timer.scheduledTimer(
            withTimeInterval: interval,
            repeats: true
        ) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }

            currentProgress = min(targetProgress, currentProgress + increment)
            self.updateProgressForFile(filename, currentProgress)

            if currentProgress >= targetProgress {
                print("[FileDropHandler] Continuous progress reached target \(targetProgress)")
                timer.invalidate()
            }
        }

        // Ensure timer is added to main runloop
        RunLoop.main.add(progressTimer!, forMode: .common)

        // Run immediately for first increment
        updateProgressForFile(filename, currentProgress)
        print("[FileDropHandler] Initial progress: \(currentProgress)")
    }

    private func stopContinuousProgress() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    /// Get current progress value from processing state
    private func getCurrentProgress() -> Double {
        if case .processing(_, let progress) = processingState {
            return progress
        }
        return 0.5
    }

    private func updateProgressForFile(_ filename: String, _ progress: Double) {
        self.processingState = .processing(filename: filename, progress: progress)
        print("[FileDropHandler] Progress: \(filename), \(Int(progress * 100))%")
        appendLog("[FileDropHandler] Progress: \(Int(progress * 100))%")
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .mindmapProgressUpdate,
                object: ["filename": filename, "progress": progress]
            )
        }
    }

    private func callClaudeCLI(fileContent: String, formatInstruction: String, filename: String) async throws -> String {
        return try await withCheckedThrowingContinuation { continuation in
            processQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: "")
                    return
                }

                // Find Claude CLI path
                guard let cliPath = self.findClaudeCLI() else {
                    print("[FileDropHandler] Claude CLI not found!")
                    let error = FileDropError.cliError("Claude CLI not found. Please install Claude Code.")
                    continuation.resume(throwing: error)
                    return
                }

                print("[FileDropHandler] Using Claude CLI at: \(cliPath)")

                let process = Process()
                process.executableURL = URL(fileURLWithPath: cliPath)

                let outputPipe = Pipe()
                let errorPipe = Pipe()
                let inputPipe = Pipe()

                process.standardOutput = outputPipe
                process.standardError = errorPipe
                process.standardInput = inputPipe

                // Build arguments: skill instruction as command line argument
                let skillPrompt = "/mindmap-generator \(formatInstruction)。请分析以下文件内容并生成结构化的思维导图。"
                let args = ["--print", "--no-session-persistence", skillPrompt]

                process.arguments = args

                print("[FileDropHandler] Claude CLI args: \(args)")
                print("[FileDropHandler] File content length: \(fileContent.count) bytes")
                print("[FileDropHandler] File content preview: \(String(fileContent.prefix(200)))")

                do {
                    // Write file content to stdin BEFORE running process
                    guard let data = fileContent.data(using: .utf8) else {
                        throw FileDropError.cliError("Failed to convert file content to data")
                    }

                    inputPipe.fileHandleForWriting.write(data)
                    inputPipe.fileHandleForWriting.closeFile()

                    print("[FileDropHandler] Wrote \(data.count) bytes to stdin")

                    try process.run()
                    process.waitUntilExit()

                    let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
                    let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()

                    if process.terminationStatus != 0 {
                        let stderr = String(data: errorData, encoding: .utf8) ?? "Unknown error"
                        print("[FileDropHandler] Claude CLI failed with exit code \(process.terminationStatus)")
                        print("[FileDropHandler] Error output: \(stderr)")
                        throw FileDropError.cliError("Claude CLI failed: \(stderr)")
                    }

                    guard let output = String(data: outputData, encoding: .utf8) else {
                        throw FileDropError.cliError("Failed to decode CLI output")
                    }

                    print("[FileDropHandler] Claude CLI output received, length: \(output.count)")

                    // Validate output contains expected mindmap format
                    let expectedFormats = ["```mermaid", "mindmap", "# ", "- ", "* "]
                    let isValid = expectedFormats.contains { output.contains($0) }
                    if !isValid {
                        print("[FileDropHandler] Warning: Output doesn't contain expected mindmap format")
                        print("[FileDropHandler] Output preview: \(String(output.prefix(500)))")
                    }

                    // Log first 200 chars for debugging
                    let preview = String(output.prefix(200))
                    print("[FileDropHandler] Output preview: \(preview)")
                    appendLog("[FileDropHandler] CLI output preview: \(preview)")

                    continuation.resume(returning: output)

                } catch {
                    print("[FileDropHandler] Claude CLI execution error: \(error)")
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Finds the Claude Code CLI executable path
    private func findClaudeCLI() -> String? {
        // Check common installation paths
        let commonPaths = [
            "/usr/local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/bin/claude"
        ]

        for path in commonPaths {
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }

        // Try using 'which' command to find in PATH
        if let whichPath = shellCommand("/bin/sh", ["-c", "which claude"]) {
            let trimmed = whichPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && FileManager.default.fileExists(atPath: trimmed) {
                return trimmed
            }
        }

        return nil
    }

    private func readDocxFile(url: URL) throws -> String {
        // Try using pandoc first
        if let pandocPath = self.findPandoc() {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: pandocPath)
            process.arguments = [url.path, "-t", "markdown"]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()

                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let markdown = String(data: data, encoding: .utf8) {
                    return markdown
                }
            } catch {
                log.warning("pandoc conversion failed, trying python-docx: \(error)")
            }
        }

        // Fallback to python-docx
        return try readDocxWithPython(url: url)
    }

    private func findPandoc() -> String? {
        let paths = [
            "/usr/local/bin/pandoc",
            "/opt/homebrew/bin/pandoc",
            "/opt/local/bin/pandoc"
        ]

        for path in paths {
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }

        // Try which command
        if let whichPath = shellCommand("/bin/sh", ["-c", "which pandoc"]) {
            return whichPath.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return nil
    }

    private func readDocxWithPython(url: URL) throws -> String {
        let path = url.deletingPathExtension().path.replacingOccurrences(of: "'", with: "\\'")
        let script = """
        import sys
        from docx import Document

        try:
            doc = Document('\(path)')
            for para in doc.paragraphs:
                print(para.text)
        except Exception as e:
            print(f"ERROR: {e}", file=sys.stderr)
            sys.exit(1)
        """

        let pythonPath = findPython()
        let output = shellCommand(pythonPath, ["-c", script])

        guard let output = output, !output.hasPrefix("ERROR:") else {
            throw FileDropError.docxReadFailed
        }

        return output
    }

    private func findPython() -> String {
        if let python3 = shellCommand("/bin/sh", ["-c", "which python3"]) {
            return python3.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "/usr/bin/python3"
    }

    private func shellCommand(_ command: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = args

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()

            let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: outputData, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func updateProgress(_ progress: Double) {
        print("[FileDropHandler] Update progress: \(progress)")
        appendLog("[FileDropHandler] Update progress: \(progress)")

        // Get filename from current processing state
        let filename: String
        if case .processing(let fname, _) = self.processingState {
            filename = fname
        } else {
            print("[FileDropHandler] Not in processing state, using default filename")
            filename = "文件"
        }

        // Update processing state immediately on main thread
        Task { @MainActor [weak self] in
            self?.processingState = .processing(filename: filename, progress: progress)
        }

        // CRITICAL: Post progress notification IMMEDIATELY without Task delay
        DispatchQueue.main.async {
            print("[FileDropHandler] Posting progress notification: \(filename), \(progress)")
            appendLog("[FileDropHandler] Posting progress notification: \(filename), \(progress)")
            NotificationCenter.default.post(
                name: .mindmapProgressUpdate,
                object: ["filename": filename, "progress": progress]
            )
        }
    }

    private func generateMindmap(from content: String, format: MindmapResult.MindmapFormat, filename: String) -> String {
        // Extract title from first heading or use filename
        let lines = content.components(separatedBy: .newlines)
        let title: String
        if let firstLine = lines.first, firstLine.hasPrefix("#") {
            title = firstLine.dropFirst(firstLine.prefix(while: { $0 == "#" }).count)
                                   .trimmingCharacters(in: .whitespaces)
        } else {
            title = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        }

        switch format {
        case .mermaid:
            return generateMermaidMindmap(from: content, title: title)
        case .markdown:
            return generateMarkdownMindmap(from: content, title: title)
        case .json:
            return generateJSONMindmap(from: content, title: title)
        }
    }

    private func generateMermaidMindmap(from content: String, title: String) -> String {
        var result = "```mermaid\nmindmap\n  root((\(escapeMermaid(title))))\n"

        var currentLevel = 0
        var levelStack: [Int] = []

        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#") else { continue }

            let level = countLeadingHashes(trimmed)
            let text = String(trimmed.dropFirst(countLeadingHashes(trimmed))).trimmingCharacters(in: .whitespaces)

            // Adjust level stack
            while levelStack.count > level {
                levelStack.removeLast()
            }
            while levelStack.count <= level {
                levelStack.append(0)
            }
            levelStack[level] = (levelStack[level] ?? 0) + 1

            // Generate indentation
            let indent = String(repeating: "  ", count: level + 1)
            result += "\(indent)\(escapeMermaid(text))\n"
        }

        result += "```"
        return result
    }

    private func generateMarkdownMindmap(from content: String, title: String) -> String {
        var result = "# \(title)\n\n"

        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#") else { continue }

            let level = countLeadingHashes(trimmed)
            let text = String(trimmed.dropFirst(countLeadingHashes(trimmed))).trimmingCharacters(in: .whitespaces)

            let indent = String(repeating: "  ", count: max(0, level - 1))
            result += "\(indent)- \(text)\n"
        }

        return result
    }

    private func generateJSONMindmap(from content: String, title: String) -> String {
        // Simple JSON structure
        var dict: [String: Any] = ["text": title, "children": []]

        var current: [String: Any] = dict
        var stack: [[String: Any]] = []

        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#") else { continue }

            let level = countLeadingHashes(trimmed)
            let text = String(trimmed.dropFirst(countLeadingHashes(trimmed))).trimmingCharacters(in: .whitespaces)

            let node: [String: Any] = ["text": text, "children": []]

            if level == 1 {
                if var children = dict["children"] as? [[String: Any]] {
                    children.append(node)
                    dict["children"] = children
                }
            } else {
                // Add to last node at appropriate level (simplified)
            }
        }

        if let jsonData = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted),
           let json = String(data: jsonData, encoding: .utf8) {
            return json
        }

        return "{}"
    }

    private func countLeadingHashes(_ string: String) -> Int {
        var count = 0
        for char in string {
            if char == "#" {
                count += 1
            } else {
                break
            }
        }
        return min(count, 6)
    }

    private func escapeMermaid(_ string: String) -> String {
        string.replacingOccurrences(of: ")", with: "\\)")
               .replacingOccurrences(of: "(", with: "\\(")
    }
}

enum FileDropError: LocalizedError {
    case unsupportedFormat(String)
    case docxReadFailed
    case cliError(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "Unsupported file format: .\(ext)"
        case .docxReadFailed:
            return "Failed to read .docx file. Please install python-docx: pip3 install python-docx"
        case .cliError(let message):
            return "Claude CLI error: \(message)"
        }
    }
}
