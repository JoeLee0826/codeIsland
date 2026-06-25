import SwiftUI
import CodeIslandCore

/// Side profile version of Clawd - Claude mascot for walking animation
/// Precisely matches original ClawdView pixel art style from side view
struct SideClawdView: View {
    let status: AgentStatus
    let size: CGFloat
    let facing: PetDirection  // .left or .right
    @State private var alive = false
    @Environment(\.mascotSpeed) private var speed

    // Exact colors from clawd-on-desk
    private static let bodyC  = Color(red: 0.871, green: 0.533, blue: 0.427) // #DE886D
    private static let eyeC   = Color.black
    private static let alertC = Color(red: 1.0, green: 0.24, blue: 0.0)     // #FF3D00
    private static let kbBase = Color(red: 0.38, green: 0.44, blue: 0.50)
    private static let kbKey  = Color(red: 0.60, green: 0.66, blue: 0.72)
    private static let kbHi   = Color.white

    var body: some View {
        ZStack {
            switch status {
            case .idle:                 sideSleepScene
            case .processing, .running: sideWorkScene
            case .waitingApproval, .waitingQuestion: sideAlertScene
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .onAppear { alive = true }
        .onChange(of: status) {
            alive = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { alive = true }
        }
    }

    // Coordinate helper matching ClawdView exactly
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

    // Arm rotation helper - same as ClawdView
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
            let ry = cx * sin(a) + cy * cos(a) + pivotY
            let pt = CGPoint(x: v.ox + rx * v.s, y: v.oy + (ry - v.y0 + dy) * v.s)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    // SLEEP — side view sploot pose
    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    private var sideSleepScene: some View {
        ZStack {
            TimelineView(.periodic(from: .now, by: 0.06)) { ctx in
                sleepCanvas(t: ctx.date.timeIntervalSince1970 * speed)
            }
        }
    }

    private func sleepCanvas(t: Double) -> some View {
        let phase = t.truncatingRemainder(dividingBy: 4.5) / 4.5
        let breathe: CGFloat = phase < 0.4 ? sin(phase / 0.4 * .pi) : 0

        return Canvas { c, sz in
            let v = V(sz, svgW: 17, svgH: 10, svgY0: 8)
            drawSideSleeping(c, v: v, breathe: breathe, t: t)
        }
    }

    private func drawSideSleeping(_ ctx: GraphicsContext, v: V, breathe: CGFloat, t: Double) {
        // Shadow (wider for sploot, pulses with breath)
        let shadowScale: CGFloat = 1.0 + breathe * 0.03
        ctx.fill(Path(v.r(-1, 15, 17 * shadowScale, 1)),
                 with: .color(.black.opacity(0.35 + breathe * 0.08)))

        // Legs pointing up from behind (side view - 2 visible legs)
        for i in 0..<2 {
            let legX: CGFloat = 4 + CGFloat(i) * 7  // Spaced apart
            ctx.fill(Path(v.r(legX, 8.5, 1, 1.5)), with: .color(Self.bodyC))
        }

        // Flattened torso — big puff on inhale
        let puff = max(0, breathe) * 0.25
        let torsoH: CGFloat = 5 * (1.0 + puff)
        let torsoY: CGFloat = 15 - torsoH
        let torsoW: CGFloat = 11 * (1.0 + breathe * 0.015)
        let torsoX: CGFloat = 3 - (torsoW - 11) / 2
        ctx.fill(Path(v.r(torsoX, torsoY, torsoW, torsoH)), with: .color(Self.bodyC))

        // Arms spread flat on the ground (one visible from side)
        let armX: CGFloat = facing == .left ? -1 : 14
        ctx.fill(Path(v.r(armX, 13, 2, 2)), with: .color(Self.bodyC))

        // Head (side profile - slightly narrower)
        let headW: CGFloat = 7 + puff * 0.2
        let headH: CGFloat = 6 + puff * 0.15
        let headX: CGFloat = 4 - puff * 0.1
        let headY: CGFloat = torsoY - headH + 1
        let headRect = v.r(headX, headY, headW, headH)
        ctx.fill(Path(roundedRect: headRect, cornerSize: CGSize(width: 2.5, height: 2.5)), with: .color(Self.bodyC))

        // Eye (closed for sleep - horizontal line)
        let eyeY: CGFloat = headY + headH * 0.45 - puff * 2
        let eyeX: CGFloat = headX + (facing == .left ? 1.5 : headW - 3)
        ctx.fill(Path(v.r(eyeX, eyeY, 2, 0.8)), with: .color(Self.eyeC))

        // Z's for sleep animation
        let zPhase = t.truncatingRemainder(dividingBy: 2.8)
        let zOpacity = max(0, (1 - zPhase / 2.8) * 0.7)
        let zX = headX + headW / 2
        let zY = headY - 2 - zPhase * 2
        Text("z")
            .font(.system(size: 10, weight: .black, design: .monospaced))
            .foregroundStyle(.white.opacity(zOpacity))
            .position(x: v.ox + zX * v.s, y: v.oy + zY * v.s)
    }

    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    // WORK — typing pose from side
    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    private var sideWorkScene: some View {
        TimelineView(.periodic(from: .now, by: 0.03)) { timeline in
            let t = timeline.date.timeIntervalSince1970 * speed
            workCanvas(t: t)
        }
    }

    private func workCanvas(t: Double) -> some View {
        // Body bounce: 0.35s
        let bounce = sin(t * 2 * .pi / 0.35) * 1.2
        let breathe = sin(t * 2 * .pi / 3.2)

        // Arm typing: single arm from side view
        let armRaw = sin(t * 2 * .pi / 0.15)
        let armAngle = armRaw * 22.5 - 32.5  // -9 to -55 degrees

        // Eye scan
        let scanPhase = t.truncatingRemainder(dividingBy: 10.0)
        let eyeScale: CGFloat = (scanPhase > 5.7 && scanPhase < 6.9) ? 1.0 : 0.5
        let eyeDY: CGFloat = eyeScale < 0.8 ? 1.0 : -0.5
        let blinkPhase = t.truncatingRemainder(dividingBy: 3.5)
        let finalEyeScale = (blinkPhase > 1.4 && blinkPhase < 1.55) ? 0.1 : eyeScale

        return Canvas { c, sz in
            let v = V(sz, svgW: 16, svgH: 11, svgY0: 5.5)
            let dy = bounce

            // 1. Shadow
            let shadowW: CGFloat = 9 - abs(dy) * 0.3
            c.fill(Path(v.r(3 + (9 - shadowW) / 2, 15, shadowW, 1)),
                   with: .color(.black.opacity(max(0.1, 0.4 - abs(dy) * 0.03))))

            // 2. Short legs (side view - 2 visible)
            for i in 0..<2 {
                let x = 3 + CGFloat(i) * 8
                c.fill(Path(v.r(x, 13, 1, 2, dy: dy)), with: .color(Self.bodyC))
            }

            // 3. Torso (side profile)
            let bScale = 1.0 + breathe * 0.015
            let torsoW = 9 * bScale  // Slightly narrower for side view
            let torsoX = 3.5 - (torsoW - 9) / 2
            c.fill(Path(v.r(torsoX, 6, torsoW, 7, dy: dy)),
                   with: .color(Self.bodyC))

            // 4. Eye (squinted - single eye from side)
            let eyeH: CGFloat = 2 * finalEyeScale
            let eyeY: CGFloat = 8 + (2 - eyeH) / 2 + eyeDY
            let eyeX: CGFloat = facing == .left ? 4 : 10
            c.fill(Path(v.r(eyeX, eyeY, 1.2, eyeH, dy: dy)), with: .color(Self.eyeC))

            // 5. Keyboard (side view - narrower)
            let kbX: CGFloat = facing == .left ? -0.5 : 7.5
            c.fill(Path(v.r(kbX, 11.8, 8, 3.5, dy: dy)), with: .color(Self.kbBase))
            // Key grid (fewer keys visible from side)
            for row in 0..<3 {
                let ky = 12.2 + CGFloat(row) * 1.0
                for col in 0..<3 {
                    let kx = kbX + 0.3 + CGFloat(col) * 2.5
                    c.fill(Path(v.r(kx, ky, 2.0, 0.7, dy: dy)), with: .color(Self.kbKey))
                }
            }

            // 6. Arm on top — single arm from side
            let armBase: CGFloat = facing == .left ? 2 : 13
            c.fill(armPath(v, x: armBase - 2, y: 9, w: 2, h: 2,
                          pivotX: armBase, pivotY: 10,
                          angle: armAngle, dy: dy), with: .color(Self.bodyC))

            // 7. Head (on top of body)
            let headW: CGFloat = 5.5
            let headH: CGFloat = 5
            let headX: CGFloat = 5.25
            let headY: CGFloat = 1
            let headRect = v.r(headX, headY, headW, headH)
            c.fill(Path(roundedRect: headRect, cornerSize: CGSize(width: 2.5, height: 2.5)), with: .color(Self.bodyC))

            // 8. Ear/antenna
            c.fill(Path(v.r(8.5, 0, 2, 3)), with: .color(Self.bodyC))
        }
    }

    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    // ALERT — jumping alert from side
    // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    private var sideAlertScene: some View {
        ZStack {
            Circle()
                .fill(Self.alertC.opacity(alive ? 0.12 : 0))
                .frame(width: size * 0.8)
                .blur(radius: size * 0.05)
                .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: alive)

            TimelineView(.periodic(from: .now, by: 0.03)) { ctx in
                alertCanvas(t: ctx.date.timeIntervalSince1970 * speed)
            }
        }
    }

    private func alertCanvas(t: Double) -> some View {
        let cycle = t.truncatingRemainder(dividingBy: 3.5)
        let pct = cycle / 3.5

        // Body jump — smooth interpolation from SVG keyframes
        let jumpY = lerp([
            (0, 0), (0.03, 0), (0.10, -1), (0.15, 1.5),
            (0.175, -10), (0.20, -10), (0.25, 1.5),
            (0.275, -8), (0.30, -8), (0.35, 1.2),
            (0.375, -5), (0.40, -5), (0.45, 1.0),
            (0.475, -3), (0.50, -3), (0.55, 0.5),
            (0.62, 0), (1.0, 0),
        ], at: pct)

        // Arm waving
        let armL = lerp([
            (0, 0), (0.03, 0), (0.10, 25),
            (0.15, 30), (0.20, 155), (0.25, 115),
            (0.30, 140), (0.35, 100), (0.40, 115),
            (0.45, 80), (0.50, 80), (0.55, 40),
            (0.62, 0), (1.0, 0),
        ], at: pct)

        return Canvas { c, sz in
            let v = V(sz, svgW: 16, svgH: 11, svgY0: 5.5)
            let dy = jumpY

            // 1. Shadow
            c.fill(Path(v.r(3, 15, 9, 1)),
                   with: .color(.black.opacity(max(0.1, 0.3 - abs(dy) * 0.02))))

            // 2. Legs
            for i in 0..<2 {
                let x = 3 + CGFloat(i) * 8
                c.fill(Path(v.r(x, 13, 1, 2, dy: dy)), with: .color(Self.bodyC))
            }

            // 3. Body
            c.fill(Path(v.r(3.5, 6, 9, 7, dy: dy)), with: .color(Self.bodyC))

            // 4. Alert eye (larger with red outline)
            let eyeX: CGFloat = facing == .left ? 3.5 : 10.5
            let eyeY = 8 + dy
            c.fill(Path(ellipseIn: v.r(eyeX, eyeY, 1.8, 2.2)), with: .color(Self.alertC))
            c.fill(Path(ellipseIn: v.r(eyeX + 0.4, eyeY + 0.4, 1, 1.4)), with: .color(.white))

            // 5. Arm (waving)
            let armBase: CGFloat = facing == .left ? 2 : 13
            let finalArm = facing == .left ? armL : -armL
            c.fill(armPath(v, x: armBase - 2, y: 9, w: 2, h: 2,
                          pivotX: armBase, pivotY: 10,
                          angle: finalArm, dy: dy), with: .color(Self.bodyC))

            // 6. Head
            let headW: CGFloat = 5.5
            let headH: CGFloat = 5
            let headX: CGFloat = 5.25
            let headRect = v.r(headX, 1, headW, headH)
            c.fill(Path(roundedRect: headRect, cornerSize: CGSize(width: 2.5, height: 2.5)), with: .color(Self.bodyC))

            // 7. Ear/antenna
            c.fill(Path(v.r(8.5, 0, 2, 3)), with: .color(Self.bodyC))
        }
    }

    // Interpolate between keyframes
    private func lerp(_ keyframes: [(CGFloat, CGFloat)], at pct: CGFloat) -> CGFloat {
        guard let first = keyframes.first else { return 0 }
        if pct <= first.0 { return first.1 }
        for i in 1..<keyframes.count {
            if pct <= keyframes[i].0 {
                let t = (pct - keyframes[i-1].0) / (keyframes[i].0 - keyframes[i-1].0)
                return keyframes[i-1].1 + (keyframes[i].1 - keyframes[i-1].1) * t
            }
        }
        return keyframes.last?.1 ?? 0
    }
}
