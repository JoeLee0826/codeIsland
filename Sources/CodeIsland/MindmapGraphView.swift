import SwiftUI

// MARK: - Mermaid Mindmap Parsing

/// A node in the parsed mindmap tree.
struct MindmapNode: Identifiable {
    let id: Int
    let label: String
    let depth: Int
    var children: [MindmapNode] = []

    /// Layout position (assigned by layout pass)
    var x: CGFloat = 0
    var y: CGFloat = 0

    /// Subtree height, needed for layout
    var subtreeHeight: CGFloat = 0
}

/// Parses mermaid mindmap indent-based syntax into a tree.
enum MermaidParser {
    static func parse(_ code: String) -> MindmapNode? {
        var lines: [(indent: Int, text: String)] = []
        for rawLine in code.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("%%") else { continue }
            if trimmed == "mindmap" { continue }
            let indent = rawLine.count - rawLine.drop(while: { $0 == " " }).count
            lines.append((indent, cleanLabel(trimmed)))
        }
        guard !lines.isEmpty else { return nil }

        var counter = 0
        func build(from index: Int, depth: Int) -> (MindmapNode, Int) {
            let (indent, text) = lines[index]
            var node = MindmapNode(id: counter, label: text, depth: depth)
            counter += 1
            var i = index + 1
            while i < lines.count, lines[i].indent > indent {
                let (child, next) = build(from: i, depth: depth + 1)
                node.children.append(child)
                i = next
            }
            return (node, i)
        }

        let (root, _) = build(from: 0, depth: 0)
        return root
    }

    /// Strip mermaid shape syntax and decoration from a label.
    private static func cleanLabel(_ raw: String) -> String {
        var text = raw
        // Remove <br/> variants first — they'd break shape-prefix/suffix matching
        text = text.replacingOccurrences(
            of: "<br\\s*/?>",
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        if text.hasPrefix("root((") && text.hasSuffix("))") {
            text = String(text.dropFirst(6).dropLast(2))
        } else if text.hasPrefix("((") && text.hasSuffix("))") {
            text = String(text.dropFirst(2).dropLast(2))
        } else if (text.hasPrefix("(") && text.hasSuffix(")"))
            || (text.hasPrefix("[") && text.hasSuffix("]"))
            || (text.hasPrefix("{") && text.hasSuffix("}")) {
            text = String(text.dropFirst().dropLast())
        }
        text = text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
        return text.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Radial Layout

enum MindmapLayout {
    /// Node width per depth.
    static func nodeWidth(for depth: Int) -> CGFloat {
        switch depth {
        case 0: return 190
        case 1: return 132
        default: return 116
        }
    }

    /// Classic mindmap layout: root centered, first-level branches split
    /// left/right (balanced by subtree height), deeper levels stack outward.
    static func layout(root: inout MindmapNode, nodeHeight: CGFloat,
                       hGap: CGFloat, vGap: CGFloat) -> CGSize {
        let nodeH = nodeHeight
        measure(&root, nodeHeight: nodeHeight, vGap: vGap)

        let firstLevel = root.children
        if firstLevel.count <= 1 {
            var y: CGFloat = 0
            for i in root.children.indices {
                placeSubtree(&root.children[i], x: nodeWidth(for: 0) + hGap,
                             startY: &y, side: .right,
                             nodeHeight: nodeHeight, vGap: vGap)
            }
        } else {
            // Largest-branch-first greedy: keeps both sides balanced so the
            // root stays visually centered and connection lines stay short.
            let sorted = firstLevel.enumerated()
                .map { ($0.offset, $0.element.subtreeHeight) }
                .sorted { $0.1 > $1.1 }
            var rightSide: [Int] = []
            var leftSide: [Int] = []
            var rightH: CGFloat = 0
            var leftH: CGFloat = 0
            for (idx, _) in sorted {
                if rightH <= leftH {
                    rightSide.append(idx)
                    rightH += firstLevel[idx].subtreeHeight
                } else {
                    leftSide.append(idx)
                    leftH += firstLevel[idx].subtreeHeight
                }
            }

            var yRight: CGFloat = 0
            for i in rightSide.sorted() {
                placeSubtree(&root.children[i], x: nodeWidth(for: 0) + hGap,
                             startY: &yRight, side: .right,
                             nodeHeight: nodeHeight, vGap: vGap)
            }
            var yLeft: CGFloat = 0
            for i in leftSide.sorted() {
                placeSubtree(&root.children[i], x: -hGap - nodeWidth(for: 1),
                             startY: &yLeft, side: .left,
                             nodeHeight: nodeHeight, vGap: vGap)
            }
        }

        // Center root vertically on its children, then normalize to positive coords
        if !root.children.isEmpty {
            let ys = root.children.map(\.y)
            root.y = (ys.min()! + ys.max()!) / 2
        }
        root.x = 0

        var minX = root.x, maxX = root.x + nodeWidth(for: 0)
        var minY = root.y, maxY = root.y + nodeH
        normalize(&root, &minX, &maxX, &minY, &maxY, nodeHeight: nodeH)
        shift(&root, dx: -minX, dy: -minY)

        return CGSize(width: maxX - minX, height: maxY - minY)
    }

    private enum Side { case right, left }

    private static func measure(_ node: inout MindmapNode, nodeHeight: CGFloat, vGap: CGFloat) {
        if node.children.isEmpty {
            node.subtreeHeight = nodeHeight + vGap
        } else {
            var total: CGFloat = 0
            for i in node.children.indices {
                measure(&node.children[i], nodeHeight: nodeHeight, vGap: vGap)
                total += node.children[i].subtreeHeight
            }
            node.subtreeHeight = max(total, nodeHeight + vGap)
        }
    }

    /// Place a subtree; parent ends vertically centered over its children span.
    private static func placeSubtree(_ node: inout MindmapNode, x: CGFloat,
                                     startY: inout CGFloat, side: Side,
                                     nodeHeight: CGFloat, vGap: CGFloat) {
        let ownW = nodeWidth(for: node.depth)
        if node.children.isEmpty {
            node.y = startY
            node.x = x
            startY += nodeHeight + vGap
        } else {
            let childX: CGFloat
            switch side {
            case .right: childX = x + ownW + childHGap(depth: node.depth)
            case .left: childX = x - childHGap(depth: node.depth) - nodeWidth(for: node.depth + 1)
            }
            var y = startY
            for i in node.children.indices {
                placeSubtree(&node.children[i], x: childX, startY: &y, side: side,
                             nodeHeight: nodeHeight, vGap: vGap)
            }
            node.x = x
            let ys = node.children.map(\.y)
            node.y = (ys.min()! + ys.max()!) / 2
            // Write back consumed height so the next sibling starts BELOW
            // this subtree instead of overlapping it.
            startY = y
        }
    }

    private static func childHGap(depth: Int) -> CGFloat {
        depth == 0 ? 56 : 44
    }

    private static func normalize(_ node: inout MindmapNode, _ minX: inout CGFloat, _ maxX: inout CGFloat,
                                  _ minY: inout CGFloat, _ maxY: inout CGFloat,
                                  nodeHeight: CGFloat) {
        minX = min(minX, node.x)
        maxX = max(maxX, node.x + nodeWidth(for: node.depth))
        minY = min(minY, node.y)
        maxY = max(maxY, node.y + nodeHeight)
        for i in node.children.indices {
            normalize(&node.children[i], &minX, &maxX, &minY, &maxY, nodeHeight: nodeHeight)
        }
    }

    private static func shift(_ node: inout MindmapNode, dx: CGFloat, dy: CGFloat) {
        node.x += dx
        node.y += dy
        for i in node.children.indices {
            shift(&node.children[i], dx: dx, dy: dy)
        }
    }
}

// MARK: - Graphical View

/// Native SwiftUI mindmap renderer: radial layout + pan/zoom canvas.
/// Interactions: drag to pan, pinch or ⌘+wheel to zoom, double-click to reset.
struct MindmapGraphicalView: View {
    let mermaidCode: String
    @Environment(\.colorScheme) private var colorScheme

    private let nodeHeight: CGFloat = 36
    private let hGap: CGFloat = 60
    private let vGap: CGFloat = 12
    private let padding: CGFloat = 48

    // Pan/zoom state
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Group {
            if let parsed = MermaidParser.parse(stripCodeFence(mermaidCode)) {
                canvasView(root: parsed)
                    .overlay(alignment: .bottomTrailing) { zoomControls }
            } else {
                Text("无法解析思维导图结构")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func stripCodeFence(_ content: String) -> String {
        if let range = content.range(of: "```mermaid", options: .caseInsensitive) {
            let start = content[range.upperBound...]
            if let endRange = start.range(of: "```", options: .caseInsensitive) {
                return String(start[..<endRange.lowerBound])
            }
        }
        return content
    }

    /// Palette for first-level branches
    private static let branchColors: [Color] = [
        Color(red: 0.95, green: 0.45, blue: 0.35),  // coral
        Color(red: 0.95, green: 0.65, blue: 0.25),  // amber
        Color(red: 0.35, green: 0.75, blue: 0.45),  // green
        Color(red: 0.30, green: 0.62, blue: 0.92),  // blue
        Color(red: 0.62, green: 0.48, blue: 0.88),  // purple
        Color(red: 0.90, green: 0.48, blue: 0.72),  // pink
        Color(red: 0.30, green: 0.75, blue: 0.78),  // teal
    ]

    private func branchColor(_ branchIndex: Int) -> Color {
        Self.branchColors[branchIndex % Self.branchColors.count]
    }

    private func canvasView(root: MindmapNode) -> some View {
        var rootNode = root
        let contentSize = MindmapLayout.layout(
            root: &rootNode,
            nodeHeight: nodeHeight, hGap: hGap, vGap: vGap
        )
        let canvasSize = CGSize(
            width: contentSize.width + padding * 2,
            height: contentSize.height + padding * 2
        )
        let allNodes = flatten(rootNode)
        let branchOf = buildBranchMap(rootNode)

        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    var ctx = context
                    ctx.translateBy(x: padding, y: padding)
                    drawConnections(rootNode, in: &ctx, branchOf: branchOf)
                }
                .frame(width: canvasSize.width, height: canvasSize.height)

                ForEach(allNodes) { node in
                    nodeView(node, branchIndex: branchOf[node.id])
                        .frame(width: MindmapLayout.nodeWidth(for: node.depth),
                               height: nodeHeight)
                        .position(
                            x: padding + node.x + MindmapLayout.nodeWidth(for: node.depth) / 2,
                            y: padding + node.y + nodeHeight / 2
                        )
                }
            }
            // Center content; scale around its center; pan via offset
            .scaleEffect(scale)
            .offset(offset)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .contentShape(Rectangle())
            .gesture(panGesture)
            .simultaneousGesture(zoomGesture)
            .onTapGesture(count: 2) { resetView() }
        }
        .clipped()
        .background(colorScheme == .dark ? Color(white: 0.11) : Color(white: 0.985))
        .overlay {
            // Transparent catcher for scroll-wheel events (pan) and ⌘+scroll (zoom)
            WheelHandlerView { deltaX, deltaY, isZoom in
                if isZoom {
                    setScale(lastScale * (1 - deltaY * 0.012))
                } else {
                    offset.width -= deltaX
                    offset.height -= deltaY
                    lastOffset = offset
                }
            }
            .frame(width: 1, height: 1)
            .opacity(0.0001)
        }
    }

    // MARK: Gestures

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                offset = CGSize(width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                setScale(lastScale * value.magnification)
            }
            .onEnded { _ in lastScale = scale }
    }

    private func setScale(_ value: CGFloat) {
        scale = min(3.0, max(0.25, value))
    }

    private func resetView() {
        withAnimation(.easeInOut(duration: 0.25)) {
            scale = 1.0
            lastScale = 1.0
            offset = .zero
            lastOffset = .zero
        }
    }

    // MARK: Zoom controls

    private var zoomControls: some View {
        HStack(spacing: 8) {
            controlButton("minus", "缩小") { setScale(scale - 0.2); lastScale = scale }
            Text("\(Int(scale * 100))%")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 38)
            controlButton("plus", "放大") { setScale(scale + 0.2); lastScale = scale }
            controlButton("arrow.counterclockwise", "重置视图") { resetView() }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(12)
    }

    private func controlButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(label)
    }

    // MARK: Node rendering

    private func nodeView(_ node: MindmapNode, branchIndex: Int?) -> some View {
        let isRoot = node.depth == 0
        let isBranch = node.depth == 1
        let accent = branchIndex.map { branchColor($0) } ?? .blue

        let shape = RoundedRectangle(cornerRadius: nodeHeight / 2)
        return Text(node.label)
            .font(isRoot ? .system(size: 15, weight: .bold)
                  : isBranch ? .system(size: 12.5, weight: .semibold)
                  : .system(size: 11.5))
            .foregroundColor(isRoot ? .white : (colorScheme == .dark ? .primary : Color(white: 0.2)))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .frame(width: MindmapLayout.nodeWidth(for: node.depth),
                   height: nodeHeight)
            .background(
                shape.fill(isRoot ? AnyShapeStyle(accent)
                           : isBranch ? AnyShapeStyle(accent.opacity(colorScheme == .dark ? 0.28 : 0.16))
                           : AnyShapeStyle(colorScheme == .dark ? Color(white: 0.18) : Color(white: 0.98)))
            )
            .overlay(
                shape.strokeBorder(
                    isRoot ? Color.clear : accent.opacity(colorScheme == .dark ? 0.55 : 0.45),
                    lineWidth: isBranch ? 1.5 : 1
                )
            )
            .shadow(color: accent.opacity(colorScheme == .dark ? 0.35 : 0.18),
                    radius: isRoot ? 8 : 3, y: isRoot ? 3 : 1)
    }

    // MARK: Helpers

    private func assignBranch(_ node: MindmapNode, index: Int, to map: inout [Int: Int]) {
        map[node.id] = index
        for child in node.children {
            assignBranch(child, index: index, to: &map)
        }
    }

    private func buildBranchMap(_ root: MindmapNode) -> [Int: Int] {
        var map: [Int: Int] = [:]
        for (bi, branch) in root.children.enumerated() {
            assignBranch(branch, index: bi, to: &map)
        }
        return map
    }

    private func flatten(_ node: MindmapNode) -> [MindmapNode] {
        [node] + node.children.flatMap(flatten)
    }

    /// Bezier connections: leave parent horizontally, enter child horizontally.
    private func drawConnections(_ node: MindmapNode, in context: inout GraphicsContext,
                                 branchOf: [Int: Int]) {
        for child in node.children {
            let color = branchOf[child.id].map { branchColor($0).opacity(0.6) }
                ?? Color.gray.opacity(0.4)

            let goingRight = child.x > node.x
            let startW = MindmapLayout.nodeWidth(for: node.depth)
            let startX = goingRight ? node.x + startW : node.x
            let startY = node.y + nodeHeight / 2
            let endX = goingRight ? child.x : child.x + MindmapLayout.nodeWidth(for: child.depth)
            let endY = child.y + nodeHeight / 2
            let dx = endX - startX
            let bend = dx * 0.42

            var path = Path()
            path.move(to: CGPoint(x: startX, y: startY))
            path.addCurve(
                to: CGPoint(x: endX, y: endY),
                control1: CGPoint(x: startX + bend, y: startY),
                control2: CGPoint(x: endX - bend, y: endY)
            )
            context.stroke(path, with: .color(color),
                           style: StrokeStyle(lineWidth: node.depth == 0 ? 2.5 : 1.8,
                                              lineCap: .round))
            drawConnections(child, in: &context, branchOf: branchOf)
        }
    }
}

// MARK: - Wheel Handler (scroll = pan, ⌘+scroll = zoom)

private struct WheelHandlerView: NSViewRepresentable {
    let handler: (CGFloat, CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> WheelCatcherView {
        let view = WheelCatcherView()
        view.onWheel = handler
        return view
    }

    func updateNSView(_ nsView: WheelCatcherView, context: Context) {
        nsView.onWheel = handler
    }

    final class WheelCatcherView: NSView {
        var onWheel: ((CGFloat, CGFloat, Bool) -> Void)?

        override func scrollWheel(with event: NSEvent) {
            let isZoom = event.modifierFlags.contains(.command)
            onWheel?(event.scrollingDeltaX, event.scrollingDeltaY, isZoom)
        }
    }
}
