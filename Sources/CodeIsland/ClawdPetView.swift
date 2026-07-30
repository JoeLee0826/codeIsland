import SwiftUI
import CodeIslandCore
import AppKit

/// Clawd Desktop Pet - Uses existing ClawdView rendering with directional adjustments
/// Unified Canvas rendering to avoid transition artifacts
struct ClawdPetView: View {
    let status: AgentStatus
    let size: CGFloat
    let direction: PetDirection
    let animationState: PetAnimationState

    @State private var alive = false
    @Environment(\.mascotSpeed) private var speed

    var body: some View {
        ZStack {
            if animationState == .sleeping {
                // Special handling for sleep state with Z overlay
                sleepCanvasView
            } else {
                // Unified canvas for all other states
                unifiedCanvasView
            }
        }
        .frame(width: size, height: size * 0.75)  // 4:3 aspect ratio
        .onAppear { alive = true }
        .onChange(of: status) {
            alive = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { alive = true }
        }
    }

    // MARK: - Unified Canvas View (all states except sleep)

    private var unifiedCanvasView: some View {
        TimelineView(.periodic(from: .now, by: 0.03)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate * speed
            unifiedCanvas(t: t)
        }
    }

    // MARK: - Sleep View (with Z overlay)

    private var sleepCanvasView: some View {
        ZStack {
            // Character body
            TimelineView(.periodic(from: .now, by: 0.06)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate * speed
                unifiedCanvas(t: t)
            }

            // Z's overlay
            TimelineView(.periodic(from: .now, by: 0.05)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate * speed
                floatingZsView(t: t)
            }
        }
    }

    private func floatingZsView(t: Double) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                floatingZ(t: t, index: i)
            }
        }
    }

    private func floatingZ(t: Double, index: Int) -> some View {
        let ci = Double(index)
        let cycle = 2.8 + ci * 0.3
        let delay = ci * 0.9
        let phase = ((t - delay).truncatingRemainder(dividingBy: cycle)) / cycle
        let p = max(0, phase)
        let fontSize = max(6, size * CGFloat(0.18 + p * 0.10))
        let baseOpacity = 0.7 - ci * 0.1
        let opacity = p < 0.8 ? baseOpacity : (1.0 - p) * 3.5 * baseOpacity
        let xOff = size * CGFloat(0.08 + ci * 0.06 + sin(p * .pi * 2) * 0.03)
        let yOff = -size * CGFloat(0.15 + p * 0.38)
        return Text("z")
            .font(.system(size: fontSize, weight: .black, design: .monospaced))
            .foregroundStyle(.white.opacity(opacity))
            .offset(x: xOff, y: yOff)
    }

    // MARK: - Unified Canvas (all states in one renderer to avoid artifacts)

    private func unifiedCanvas(t: Double) -> some View {
        return Canvas { context, size in
            // Choose rendering based on animationState
            switch animationState {
            case .idle:
                drawIdle(context: context, size: size, t: t)
            case .walking:
                drawWalking(context: context, size: size, t: t)
            case .sleeping:
                drawSleeping(context: context, size: size, t: t)
            case .waving:
                drawWaving(context: context, size: size, t: t)
            case .jumping:
                drawJumping(context: context, size: size, t: t)
            case .processing:
                drawProcessing(context: context, size: size, t: t)
            case .alert:
                drawAlert(context: context, size: size, t: t)
            }
        }
    }

    // MARK: - Direction Config Helper

    /// Returns eye offset based on current direction
    /// - Moving LEFT (to left side of screen) → eyes look LEFT (negative offset)
    /// - Moving RIGHT (to right side of screen) → eyes look RIGHT (positive offset)
    /// - Stationary → eyes centered (zero offset, front view)
    private var eyeOffset: CGFloat {
        switch direction {
        case .left: return -1.5   // Moving left → eyes look left
        case .right: return 1.5   // Moving right → eyes look right
        case .stationary: return 0  // Not moving → eyes centered (front view)
        }
    }

    // MARK: - Idle/Resting State

    private func drawIdle(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 15, svgH: 11, svgY0: 5.5)
        let breathe = sin(t * 2 * .pi / 3.0) * 0.5
        let dy = breathe

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow
        let shadowW: CGFloat = 9
        context.fill(Path(v.r(3, 15, shadowW, 1)),
                   with: .color(.black.opacity(0.35)))

        // Legs
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 13, 1, 2)), with: .color(Self.bodyC))
        }

        // Torso
        context.fill(Path(v.r(2, 6, 11, 7, dy: dy)),
                   with: .color(Self.bodyC))

        // Eyes - positioned based on movement direction
        context.fill(Path(v.r(4 + eyeOffset, 8, 1, 2, dy: dy)), with: .color(Self.eyeC))
        context.fill(Path(v.r(10 + eyeOffset, 8, 1, 2, dy: dy)), with: .color(Self.eyeC))

        // Arms
        context.fill(Path(v.r(0, 9, 2, 2, dy: dy)), with: .color(Self.bodyC))
        context.fill(Path(v.r(13, 9, 2, 2, dy: dy)), with: .color(Self.bodyC))
    }

    // MARK: - Walking State

    private func drawWalking(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 15, svgH: 11, svgY0: 5.5)
        let bounce = abs(sin(t * 2 * .pi / 0.4)) * 1.5
        let breathe = sin(t * 2 * .pi / 3.0) * 0.3
        let dy = bounce + breathe

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow
        let shadowW: CGFloat = 9 - bounce * 0.3
        context.fill(Path(v.r(3 + (9 - shadowW) / 2, 15, shadowW, 1)),
                   with: .color(.black.opacity(0.35)))

        // Legs
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 13, 1, 2)), with: .color(Self.bodyC))
        }

        // Torso
        context.fill(Path(v.r(2, 6, 11, 7, dy: dy)), with: .color(Self.bodyC))

        // Eyes - positioned based on movement direction
        context.fill(Path(v.r(4 + eyeOffset, 8, 1, 2, dy: dy)), with: .color(Self.eyeC))
        context.fill(Path(v.r(10 + eyeOffset, 8, 1, 2, dy: dy)), with: .color(Self.eyeC))

        // Arms - slight swing
        let armSwing = sin(t * 2 * .pi / 0.4) * 0.3
        context.fill(Path(v.r(0, 9 + armSwing, 2, 2, dy: dy)), with: .color(Self.bodyC))
        context.fill(Path(v.r(13, 9 - armSwing, 2, 2, dy: dy)), with: .color(Self.bodyC))
    }

    // MARK: - Sleeping State (sploot pose)

    private func drawSleeping(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 17, svgH: 7, svgY0: 9)
        let phase = t.truncatingRemainder(dividingBy: 4.5) / 4.5
        let breathe: CGFloat = phase < 0.4 ? sin(phase / 0.4 * .pi) : 0

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow (wider for sploot)
        let shadowScale: CGFloat = 1.0 + breathe * 0.03
        context.fill(Path(v.r(-1, 15, 17 * shadowScale, 1)),
                   with: .color(.black.opacity(0.35 + breathe * 0.08)))

        // Legs pointing up from behind
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 8.5, 1, 1.5)), with: .color(Self.bodyC))
        }

        // Flattened torso — big puff on inhale
        let puff = max(0, breathe) * 0.25
        let torsoH: CGFloat = 5 * (1.0 + puff)
        let torsoY: CGFloat = 15 - torsoH
        let torsoW: CGFloat = 13 * (1.0 + breathe * 0.015)
        let torsoX: CGFloat = 1 - (torsoW - 13) / 2
        context.fill(Path(v.r(torsoX, torsoY, torsoW, torsoH)), with: .color(Self.bodyC))

        // Arms spread flat on the ground
        context.fill(Path(v.r(-1, 13, 2, 2)), with: .color(Self.bodyC))
        context.fill(Path(v.r(14, 13, 2, 2)), with: .color(Self.bodyC))

        // Shut eyes (move with puff)
        let eyeY: CGFloat = 12.2 - puff * 2.5
        context.fill(Path(v.r(3, eyeY, 2.5, 1.0)), with: .color(Self.eyeC))
        context.fill(Path(v.r(9.5, eyeY, 2.5, 1.0)), with: .color(Self.eyeC))

        // Note: Z's are drawn in a separate ZStack overlay (see sleepingView below)
    }

    private func drawWaving(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 17, svgH: 11, svgY0: 5.5)  // Wider for arm rotation clearance
        let bounce = sin(t * 2 * .pi / 0.4) * 0.5
        let waveAngle = sin(t * 2 * .pi / 0.3) * 20
        let dy = bounce

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow
        context.fill(Path(v.r(3, 15, 9, 1)), with: .color(.black.opacity(0.35)))

        // Legs
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 13, 1, 2)), with: .color(Self.bodyC))
        }

        // Torso
        context.fill(Path(v.r(2, 6, 11, 7, dy: dy)), with: .color(Self.bodyC))

        // Eyes
        context.fill(Path(v.r(4, 8, 1, 2, dy: dy)), with: .color(Self.eyeC))
        context.fill(Path(v.r(10, 8, 1, 2, dy: dy)), with: .color(Self.eyeC))

        // Left arm stationary
        context.fill(Path(v.r(0, 9, 2, 2, dy: dy)), with: .color(Self.bodyC))

        // Right arm waving
        context.fill(armPath(v, x: 13, y: 9, w: 2, h: 2,
                            pivotX: 13, pivotY: 10,
                            angle: waveAngle, dy: dy), with: .color(Self.bodyC))
    }

    // MARK: - Jumping State

    private func drawJumping(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 17, svgH: 12, svgY0: 4)  // Wider for arm rotation clearance
        let cycle = t.truncatingRemainder(dividingBy: 0.8)
        let pct = cycle / 0.8
        let jumpY: CGFloat = pct < 0.5 ? sin(pct / 0.5 * .pi) * -8 : 0

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow — reacts to jump height
        let shadowW: CGFloat = 9 * (1.0 - abs(min(0, jumpY)) * 0.04)
        let shadowOp = max(0.08, 0.5 - abs(min(0, jumpY)) * 0.04)
        context.fill(Path(v.r(3 + (9 - shadowW) / 2, 15, shadowW, 1)),
                   with: .color(.black.opacity(shadowOp)))

        // Legs
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 11, 1, 4)), with: .color(Self.bodyC))
        }

        // Torso
        context.fill(Path(v.r(2, 6, 11, 7, dy: jumpY)), with: .color(Self.bodyC))

        // Eyes (wide when jumping)
        let eyeScale: CGFloat = pct < 0.3 ? 1.3 : 1.0
        let eyeH = 2 * eyeScale
        let eyeYPos = 8 + (2 - eyeH) / 2
        context.fill(Path(v.r(4, eyeYPos, 1, eyeH, dy: jumpY)), with: .color(Self.eyeC))
        context.fill(Path(v.r(10, eyeYPos, 1, eyeH, dy: jumpY)), with: .color(Self.eyeC))

        // Arms raised
        context.fill(armPath(v, x: 0, y: 9, w: 2, h: 2,
                            pivotX: 2, pivotY: 10,
                            angle: pct < 0.5 ? -45 : 0, dy: jumpY), with: .color(Self.bodyC))
        context.fill(armPath(v, x: 13, y: 9, w: 2, h: 2,
                            pivotX: 13, pivotY: 10,
                            angle: pct < 0.5 ? 45 : 0, dy: jumpY), with: .color(Self.bodyC))
    }

    // MARK: - Processing State (typing/working - matches Dynamic Island workScene)

    private func drawProcessing(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 16, svgH: 11, svgY0: 5.5)

        // Body bounce: 0.35s cycle (matches workScene)
        let bounce = sin(t * 2 * .pi / 0.35) * 1.2
        let breathe = sin(t * 2 * .pi / 3.2)

        // Arm typing: fast, inward toward keyboard
        // Left: -10° to -55° (0.15s cycle), Right: 10° to 55° (0.12s cycle)
        let armLRaw = sin(t * 2 * .pi / 0.15)  // -1..1
        let armL = armLRaw * 22.5 - 32.5        // -55 to -10
        let armRRaw = sin(t * 2 * .pi / 0.12)
        let armR = armRRaw * 22.5 + 32.5        // 10 to 55

        // Eyes: squinted, occasional blink
        let blinkPhase = t.truncatingRemainder(dividingBy: 3.5)
        let finalEyeScale: CGFloat = (blinkPhase > 1.4 && blinkPhase < 1.55) ? 0.1 : 0.5

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow
        let shadowW: CGFloat = 9 - abs(bounce) * 0.3
        context.fill(Path(v.r(3 + (9 - shadowW) / 2, 15, shadowW, 1)),
                   with: .color(.black.opacity(max(0.1, 0.4 - abs(bounce) * 0.03))))

        // Legs
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 13, 1, 2)), with: .color(Self.bodyC))
        }

        // Torso with breathing
        let bScale = 1.0 + breathe * 0.015
        let torsoW = 11 * bScale
        context.fill(Path(v.r(2 - (torsoW - 11) / 2, 6, torsoW, 7, dy: bounce)),
                   with: .color(Self.bodyC))

        // Eyes (squinted when typing)
        let eyeH: CGFloat = 2 * finalEyeScale
        let eyeY: CGFloat = 8 + (2 - eyeH) / 2
        context.fill(Path(v.r(4, eyeY, 1, eyeH, dy: bounce)), with: .color(Self.eyeC))
        context.fill(Path(v.r(10, eyeY, 1, eyeH, dy: bounce)), with: .color(Self.eyeC))

        // Keyboard (in front of legs, behind arms)
        let kbBase = Color(red: 0.38, green: 0.44, blue: 0.50)
        let kbKey = Color(red: 0.60, green: 0.66, blue: 0.72)
        context.fill(Path(v.r(-0.5, 11.8, 16, 3.5)), with: .color(kbBase))

        // Key grid: 6 columns × 3 rows
        for row in 0..<3 {
            let ky = 12.2 + CGFloat(row) * 1.0
            for col in 0..<6 {
                let kx = 0.3 + CGFloat(col) * 2.5
                let w: CGFloat = (col == 2 && row == 1) ? 4.5 : 2.0
                context.fill(Path(v.r(kx, ky, w, 0.7)), with: .color(kbKey))
            }
        }

        // Key flashes synced with arm hits
        let leftHit = armLRaw > 0.3
        let rightHit = armRRaw > 0.3
        let leftKeyCol = Int(t / 0.15) % 3
        let rightKeyCol = 3 + Int(t / 0.12) % 3

        if leftHit {
            let row = leftKeyCol % 3
            let kx = 0.3 + CGFloat(leftKeyCol) * 2.5
            let ky = 12.2 + CGFloat(row) * 1.0
            context.fill(Path(v.r(kx, ky, 2.0, 0.7)), with: .color(.white.opacity(0.9)))
        }
        if rightHit {
            let row = (rightKeyCol - 3) % 3
            let kx = 0.3 + CGFloat(rightKeyCol) * 2.5
            let ky = 12.2 + CGFloat(row) * 1.0
            context.fill(Path(v.r(kx, ky, 2.0, 0.7)), with: .color(.white.opacity(0.9)))
        }

        // Arms typing on top
        context.fill(armPath(v, x: 0, y: 9, w: 2, h: 2, pivotX: 2, pivotY: 10,
                           angle: armL, dy: bounce), with: .color(Self.bodyC))
        context.fill(armPath(v, x: 13, y: 9, w: 2, h: 2, pivotX: 13, pivotY: 10,
                           angle: armR, dy: bounce), with: .color(Self.bodyC))
    }

    // MARK: - Alert State (completion/startle animation)

    private func drawAlert(context: GraphicsContext, size: CGSize, t: Double) {
        let v = V(size, svgW: 15, svgH: 12, svgY0: 4)

        // 3.5s cycle: startle → decaying jumps → rest
        let cycle = t.truncatingRemainder(dividingBy: 3.5)
        let pct = cycle / 3.5

        // Body jump — keyframe interpolation
        func lerp(_ keyframes: [(CGFloat, CGFloat)], at p: CGFloat) -> CGFloat {
            guard let first = keyframes.first else { return 0 }
            if p <= first.0 { return first.1 }
            for i in 1..<keyframes.count {
                if p <= keyframes[i].0 {
                    let t = (p - keyframes[i-1].0) / (keyframes[i].0 - keyframes[i-1].0)
                    return keyframes[i-1].1 + (keyframes[i].1 - keyframes[i-1].1) * t
                }
            }
            return keyframes.last?.1 ?? 0
        }

        let jumpY = lerp([
            (0, 0), (0.03, 0), (0.10, -1), (0.15, 1.5),
            (0.175, -10), (0.20, -10), (0.25, 1.5),
            (0.275, -8), (0.30, -8), (0.35, 1.2),
            (0.375, -5), (0.40, -5), (0.45, 1.0),
            (0.475, -3), (0.50, -3), (0.55, 0.5),
            (0.62, 0), (1.0, 0),
        ], at: pct)

        // Squash/stretch on landing
        let scaleX: CGFloat = jumpY > 0.5 ? 1.0 + jumpY * 0.05 : 1.0
        let scaleY: CGFloat = jumpY > 0.5 ? 1.0 - jumpY * 0.04 : 1.0

        // Arm waving
        let armL = lerp([
            (0, 0), (0.03, 0), (0.10, 25),
            (0.15, 30), (0.20, 155), (0.25, 115),
            (0.30, 140), (0.35, 100), (0.40, 115),
            (0.45, 80), (0.50, 80), (0.55, 40),
            (0.62, 0), (1.0, 0),
        ], at: pct)
        let armR = -lerp([
            (0, 0), (0.03, 0), (0.10, 30),
            (0.15, 30), (0.20, 155), (0.25, 115),
            (0.30, 140), (0.35, 100), (0.40, 115),
            (0.45, 80), (0.50, 80), (0.55, 40),
            (0.62, 0), (1.0, 0),
        ], at: pct)

        // Eye startle
        let eyeScale: CGFloat = (pct > 0.03 && pct < 0.15) ? 1.3 : 1.0
        let eyeDY: CGFloat = (pct > 0.03 && pct < 0.15) ? -0.5 : 0

        // ! mark
        let bangOpacity = lerp([
            (0, 0), (0.03, 1), (0.10, 1), (0.55, 1), (0.62, 0), (1.0, 0),
        ], at: pct)
        let bangScale = lerp([
            (0, 0.3), (0.03, 1.3), (0.10, 1.0), (0.55, 1.0), (0.62, 0.6), (1.0, 0.6),
        ], at: pct)

        // Clear background
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.clear))

        // Shadow — reacts to jump height
        let shadowW: CGFloat = 9 * (1.0 - abs(min(0, jumpY)) * 0.04)
        let shadowOp = max(0.08, 0.5 - abs(min(0, jumpY)) * 0.04)
        context.fill(Path(v.r(3 + (9 - shadowW) / 2, 15, shadowW, 1)),
                   with: .color(.black.opacity(shadowOp)))

        // Legs
        for x: CGFloat in [3, 5, 9, 11] {
            context.fill(Path(v.r(x, 11, 1, 4)), with: .color(Self.bodyC))
        }

        // Torso with squash/stretch
        let torsoW = 11 * scaleX
        let torsoH = 7 * scaleY
        let torsoX = 2 - (torsoW - 11) / 2
        let torsoY = 6 + (7 - torsoH)
        context.fill(Path(v.r(torsoX, torsoY, torsoW, torsoH, dy: jumpY)),
                   with: .color(Self.bodyC))

        // Eyes (startled = wider)
        let eyeH = 2 * eyeScale
        let eyeYPos = 8 + (2 - eyeH) / 2 + eyeDY
        context.fill(Path(v.r(4, eyeYPos, 1, eyeH, dy: jumpY)), with: .color(Self.eyeC))
        context.fill(Path(v.r(10, eyeYPos, 1, eyeH, dy: jumpY)), with: .color(Self.eyeC))

        // Arms waving
        context.fill(armPath(v, x: 0, y: 9, w: 2, h: 2, pivotX: 2, pivotY: 10,
                           angle: armL, dy: jumpY), with: .color(Self.bodyC))
        context.fill(armPath(v, x: 13, y: 9, w: 2, h: 2, pivotX: 13, pivotY: 10,
                           angle: armR, dy: jumpY), with: .color(Self.bodyC))

        // ! mark above head
        if bangOpacity > 0.01 {
            let alertC = Color(red: 1.0, green: 0.24, blue: 0.0)
            let bw: CGFloat = 2 * bangScale
            let bx: CGFloat = 13
            let by: CGFloat = 4.5 + jumpY * 0.15
            context.fill(Path(v.r(bx, by, bw, 3.5 * bangScale, dy: 0)),
                       with: .color(alertC.opacity(bangOpacity)))
            context.fill(Path(v.r(bx, by + 4.0 * bangScale, bw, 1.5 * bangScale, dy: 0)),
                       with: .color(alertC.opacity(bangOpacity)))
        }
    }

    // MARK: - Coordinate Helper (from ClawdView)

    private struct V {
        let ox: CGFloat, oy: CGFloat, s: CGFloat
        let y0: CGFloat

        init(_ sz: CGSize, svgW: CGFloat = 15, svgH: CGFloat = 10, svgY0: CGFloat = 6) {
            s = min(sz.width / svgW, sz.height / svgH)
            ox = (sz.width - svgW * s) / 2
            oy = (sz.height - svgH * s) / 2
            y0 = svgY0
        }

        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, dy: CGFloat = 0) -> CGRect {
            CGRect(x: ox + x * s, y: oy + (y - y0 + dy) * s, width: w * s, height: h * s)
        }
    }

    // MARK: - Arm Path Helper (from ClawdView)

    private func armPath(_ v: V, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
                        pivotX: CGFloat, pivotY: CGFloat, angle: CGFloat, dy: CGFloat) -> Path {
        let a = angle * .pi / 180
        let ca = cos(a), sa = sin(a)
        let corners: [(CGFloat, CGFloat)] = [
            (x - pivotX, y - pivotY),
            (x + w - pivotX, y - pivotY),
            (x + w - pivotX, y + h - pivotY),
            (x - pivotX, y + h - pivotY),
        ]
        var path = Path()
        for (i, (cx, cy)) in corners.enumerated() {
            let rx = cx * ca - cy * sa + pivotX
            let ry = cx * sa + cy * ca + pivotY
            let pt = CGPoint(x: v.ox + rx * v.s, y: v.oy + (ry - v.y0 + dy) * v.s)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    // MARK: - Colors (from ClawdView)

    private static var bodyC: Color { Color(red: 0.871, green: 0.533, blue: 0.427) }
    private static var eyeC: Color { .black }
}

// MARK: - Pet Animation State

enum PetAnimationState {
    case idle
    case walking
    case sleeping
    case waving
    case jumping
    case processing
    case alert
}
