import AppKit
import HousekeepingCore
import SwiftUI

extension View {
    /// Light travelling around a card's edge while `active` work runs in it. It says that work is happening, never
    /// how much is done: every lap looks the same. Where decorative motion is off (`\.ambientMotionAllowed`), the
    /// edge is lit evenly instead. Uses the engine of the window's own beam (`WindowWorkEdge`).
    func scanBeam(active: Bool, cornerRadius: CGFloat, tint: Color) -> some View {
        overlay {
            EdgeBeam(active: active, cornerRadius: cornerRadius, tint: tint, inset: 0.75, delay: .milliseconds(120))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The beam as a view: `inset` moves the light inside the edge, `delay` keeps very short work from flashing it.
struct EdgeBeam: NSViewRepresentable {
    let active: Bool
    let cornerRadius: CGFloat
    var tint: Color = Palette.pool
    var inset: CGFloat = 0
    var delay: Duration = .zero
    /// Below 1 while something else on screen already shows the work.
    var strength: Float = 1
    var reduced = false
    /// A faint outline while nothing runs (the window's edge).
    var restingRim = false

    func makeNSView(context: Context) -> EdgeBeamView { EdgeBeamView(frame: .zero) }

    func updateNSView(_ view: EdgeBeamView, context: Context) {
        view.configure(self, moves: context.environment.ambientMotionAllowed && !reduced)
    }

    static func dismantleNSView(_ view: EdgeBeamView, coordinator: ()) { view.tearDown() }
}

/// The engine. Small soft sprites follow one keyframed lap; `CAReplicatorLayer` repeats each a moment later along the
/// same lap, which draws the tail. The render server does all of it, on quads a few points across: no view update,
/// no mask and no full-window redraw per frame.
final class EdgeBeamView: ActivityLayerView {
    private enum Look { case off, moving, still }

    /// One run of sprites behind the head. `reach` is its share of a lap.
    private struct Trail {
        let reach: Double, thickness: CGFloat, spacing: CGFloat, alpha: CGFloat, bright: Bool, reflection: CGFloat
    }

    /// Soft bloom, long tail, denser middle and the bright head. Their straight fades add up to an eased one.
    private static let trails = [
        Trail(reach: 0.20, thickness: 9, spacing: 13, alpha: 0.20, bright: false, reflection: 0),
        Trail(reach: 0.36, thickness: 1.5, spacing: 7, alpha: 0.55, bright: false, reflection: 0.24),
        Trail(reach: 0.17, thickness: 2.0, spacing: 7, alpha: 0.75, bright: false, reflection: 0.20),
        Trail(reach: 0.045, thickness: 2.6, spacing: 5, alpha: 1, bright: true, reflection: 0.30),
    ]
    private static let lapKey = "hk.lap"
    private static let surge: CGFloat = 0.28

    private let rim = CAShapeLayer()
    /// The even edge light: faint under the beam, full where motion is off.
    private let lit = CALayer()
    private let litLine = CAShapeLayer()
    private let litBloom = CAShapeLayer()
    /// Opacity lives on `stage` and time on `clock`, so the beam can fade while its clock is stopped.
    private let stage = CALayer()
    private let clock = CALayer()

    private var beam: EdgeBeam?
    private var moves = false
    private var look = Look.off
    private var pending: Task<Void, Never>?
    private var track: BeamTrack?
    private var period: Double = 4
    /// The clock time at which the current lap began; nil while no sprites exist.
    private var lapStart: CFTimeInterval?
    private var fadeGeneration = 0
    private var colours: (head: NSColor, tail: NSColor)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        for shape in [rim, litBloom, litLine] { shape.fillColor = nil }
        rim.lineWidth = 1
        litLine.lineWidth = 1.5
        litBloom.lineWidth = 6
        lit.opacity = 0
        stage.opacity = 0
        lit.addSublayer(litBloom)
        lit.addSublayer(litLine)
        stage.addSublayer(clock)
        clock.pauseInPlace()
        for item in [rim, lit, stage] { layer?.addSublayer(item) }
    }

    func configure(_ beam: EdgeBeam, moves: Bool) {
        let old = self.beam
        self.beam = beam
        self.moves = moves
        if old?.tint != beam.tint || old?.restingRim != beam.restingRim { recolour() }
        if old?.cornerRadius != beam.cornerRadius || old?.inset != beam.inset { rebuildTrack() }
        guard old?.active != beam.active else { return apply() }
        pending?.cancel()
        pending = nil
        guard beam.active else { return apply() }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: beam.delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            pending = nil
            apply()
        }
    }

    func tearDown() {
        pending?.cancel()
        pending = nil
        removeSprites()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Leaving a window drops layer animations, so start the lap again from where it was.
        if window == nil { tearDown(); look = .off } else { apply() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        recolour()
    }

    override func place() { rebuildTrack() }
}

extension EdgeBeamView {
    // MARK: State

    private func apply() {
        guard let beam, window != nil, pending == nil else { return }
        let next: Look = !beam.active ? .off : moves ? .moving : .still
        if next == .moving {
            if lapStart == nil { installSprites(phase: 0) }
            clock.resumeInPlace()
        } else if look == .moving, next == .still {
            clock.pauseInPlace()
        }
        let starting = look == .off
        look = next
        let strength = beam.strength
        fade(beam: next == .moving ? strength : 0,
             edge: next == .off ? 0 : next == .still ? strength : 0.16 * strength,
             duration: beam.reduced ? 0 : next == .off ? 0.6 : starting ? 0.5 : 0.35)
    }

    /// Fades from what is on screen now, so a stop during a start doesn't jump. The beam keeps travelling while it
    /// fades out and its sprites are removed once it is gone.
    private func fade(beam: Float, edge: Float, duration: CFTimeInterval) {
        fadeGeneration += 1
        let generation = fadeGeneration
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        CATransaction.setDisableActions(duration == 0)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.fadeGeneration == generation, self.look == .off else { return }
                self.removeSprites()
            }
        }
        stage.opacity = beam
        lit.opacity = edge
        CATransaction.commit()
    }

    // MARK: Drawing

    /// Resolves the tint for the view's appearance. The head is a hot, near-white tint on dark and a deeper one on
    /// light, where white would vanish.
    private func recolour() {
        guard let beam else { return }
        var tint = NSColor.white, ink = NSColor.white, dark = true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            tint = NSColor(beam.tint).usingColorSpace(.sRGB) ?? .white
            ink = NSColor(Palette.cream).usingColorSpace(.sRGB) ?? .white
        }
        let head = tint.blended(withFraction: dark ? 0.78 : 0.18, of: dark ? .white : .black) ?? tint
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rim.strokeColor = ink.withAlphaComponent(beam.restingRim ? 0.10 : 0).cgColor
        litLine.strokeColor = tint.withAlphaComponent(0.85).cgColor
        litBloom.strokeColor = tint.withAlphaComponent(0.18).cgColor
        colours = (head, tint)
        CATransaction.commit()
        reinstall()
    }

    private func rebuildTrack() {
        guard let beam else { return }
        let rect = bounds.insetBy(dx: beam.inset, dy: beam.inset)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for item in [rim, lit, litLine, litBloom, stage, clock] { item.frame = bounds }
        guard rect.width > 24, rect.height > 24 else {
            track = nil
            for shape in [rim, litLine, litBloom] { shape.path = nil }
            return removeSprites()
        }
        // SwiftUI's own continuous corner, the curve the card's fill and border use.
        let radius = max(0, beam.cornerRadius - beam.inset)
        let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
        for shape in [rim, litLine, litBloom] { shape.path = path }
        track = BeamTrack(path: path)
        reinstall()
    }

    /// Redraws the sprites for a new size or colour without losing their place on the lap.
    private func reinstall() {
        guard let lapStart else { return }
        let phase = ((clockNow - lapStart) / period).truncatingRemainder(dividingBy: 1)
        installSprites(phase: phase)
    }

    private var clockNow: CFTimeInterval { clock.convertTime(CACurrentMediaTime(), from: nil) }

    private func removeSprites() {
        clock.sublayers = nil
        lapStart = nil
        clock.pauseInPlace()
    }

    private func installSprites(phase: Double) {
        guard let track, let (head, tail) = colours else { return }
        // A longer edge gets more time, but also more speed: a window's lap is about 5.6 s, a card's about 4 s.
        period = 3.2 + Double(track.length) / 1500
        // The whole tail trails into the previous lap, so it is there from the first frame.
        let start = clockNow - (phase + 1) * period
        lapStart = start
        let steps = track.lap(count: Int(track.length / 5), surge: Self.surge)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        clock.sublayers = Self.trails.map { trail in
            let count = max(2, Int(Double(track.length) * trail.reach / Double(trail.spacing)))
            let replicator = CAReplicatorLayer()
            replicator.frame = clock.bounds
            replicator.instanceCount = count
            replicator.instanceDelay = trail.reach * period / Double(count)
            replicator.instanceAlphaOffset = -1 / Float(count)
            let sprite = Self.sprite(trail, colour: trail.bright ? head : tail, scale: backingScale)
            sprite.position = steps[0].point
            replicator.addSublayer(sprite)
            let position = Self.keyframes("position", steps.map { NSValue(point: $0.point) })
            let rotation = Self.keyframes("transform.rotation.z", steps.map { $0.angle as NSNumber })
            for (animation, key) in [(position, Self.lapKey), (rotation, Self.lapKey + ".turn")] {
                animation.duration = period
                animation.beginTime = start
                sprite.add(animation, forKey: key)
            }
            return replicator
        }
    }

    private static func keyframes(_ path: String, _ values: [Any]) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.calculationMode = .linear
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        return animation
    }

    /// A soft streak along x, with the glass's inner reflection as a fainter line on its right (the inside of a
    /// clockwise track). Wide enough that neighbours blend into one unbroken light.
    private static func sprite(_ trail: Trail, colour: NSColor, scale: CGFloat) -> CALayer {
        let sigma = trail.spacing * 0.85, inner: CGFloat = 5
        let size = CGSize(width: (sigma * 6).rounded(.up),
                          height: ((trail.reflection > 0 ? inner * 2 : 0) + trail.thickness * 3).rounded(.up) + 2)
        let columns = Int(size.width * scale), rows = Int(size.height * scale)
        let rgb = [colour.redComponent, colour.greenComponent, colour.blueComponent]
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        for row in 0..<rows {
            // Row 0 is the top of the image, the left of the travel.
            let y = (CGFloat(row) + 0.5) / scale - size.height / 2
            let line = exp(-pow(y / (trail.thickness * 0.62), 2))
            let mirrored = trail.reflection * exp(-pow((y - inner) / 0.9, 2))
            for column in 0..<columns {
                let x = (CGFloat(column) + 0.5) / scale - size.width / 2
                let alpha = min(1, line + mirrored) * exp(-pow(x / sigma, 2) / 2) * trail.alpha * 0.62
                let index = (row * columns + column) * 4
                for channel in 0..<3 { pixels[index + channel] = UInt8(max(0, min(1, rgb[channel] * alpha)) * 255) }
                pixels[index + 3] = UInt8(alpha * 255)
            }
        }
        let layer = CALayer()
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.contentsScale = scale
        layer.allowsEdgeAntialiasing = false
        if let provider = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) {
            layer.contents = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32,
                                     bytesPerRow: columns * 4, space: space,
                                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                     provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        return layer
    }
}

extension CALayer {
    /// Stops this layer's clock, and so every animation below it, exactly where it is.
    func pauseInPlace() {
        guard speed != 0 else { return }
        let now = convertTime(CACurrentMediaTime(), from: nil)
        speed = 0
        timeOffset = now
    }

    /// Runs the clock on from where `pauseInPlace` stopped it, so nothing jumps.
    func resumeInPlace() {
        guard speed == 0 else { return }
        let stopped = timeOffset
        speed = 1
        timeOffset = 0
        beginTime = 0
        beginTime = convertTime(CACurrentMediaTime(), from: nil) - stopped
    }
}
