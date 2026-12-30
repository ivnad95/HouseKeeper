import AppKit
import HousekeepingCore
import SwiftUI

/// The window's living light: a quiet gradient with four soft lights drifting behind the content, in the section's
/// colours (`WorkspaceAtmosphere`). They cross-fade when the section changes, hold still where `\.ambientMotionAllowed`
/// is false, and go away with Reduce Transparency.
///
/// Text sits directly on this in places. `PaletteContrastTests` measures every text colour over every section with the
/// lights at their brightest, so change their values in `PaletteTokens` and `AuroraLight`, not here.
struct AuroraBackdrop: View {
    let atmosphere: WorkspaceAtmosphere
    @GlassRendering private var rendering

    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: Palette.backdropTop, location: 0),
                .init(color: Palette.backdropMiddle, location: 0.44),
                .init(color: Palette.backgroundDeep, location: 1),
            ], startPoint: .topLeading, endPoint: .bottom)
            if !rendering.isSolid {
                AuroraLights(atmosphere: atmosphere)
                GlassNoise.fill(Rectangle(), opacity: 0.024) // keeps the wide gradients from banding
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct AuroraLights: NSViewRepresentable {
    let atmosphere: WorkspaceAtmosphere

    func makeNSView(context: Context) -> AuroraLightsView { AuroraLightsView(frame: .zero) }

    func updateNSView(_ view: AuroraLightsView, context: Context) {
        view.show(atmosphere, drifts: context.environment.ambientMotionAllowed)
    }
}

/// The lights as Core Animation layers. The render server moves them, at a low frame rate that such a slow drift
/// doesn't show; this process does nothing per frame.
private final class AuroraLightsView: ActivityLayerView {
    /// Holds the drift's time, so pausing keeps every light where it is.
    private let clock = CALayer()
    private let lights = AuroraLight.all.map { ($0, CAGradientLayer()) }
    private var atmosphere: WorkspaceAtmosphere?
    private var drifts = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.masksToBounds = true
        for (_, light) in lights {
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            light.locations = AuroraLight.falloff.map { $0.location as NSNumber }
            clock.addSublayer(light)
        }
        layer?.addSublayer(clock)
        clock.pauseInPlace()
    }

    func show(_ atmosphere: WorkspaceAtmosphere, drifts: Bool) {
        if self.atmosphere != atmosphere {
            let first = self.atmosphere == nil
            self.atmosphere = atmosphere
            recolour(animated: drifts && !first)
        }
        self.drifts = drifts
        runClock()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Leaving a window drops layer animations.
        if window != nil { place() }
        runClock()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        recolour(animated: false)
    }

    private func runClock() {
        if drifts, window != nil { clock.resumeInPlace() } else { clock.pauseInPlace() }
    }

    private func recolour(animated: Bool) {
        guard let atmosphere else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let peak = dark ? AtmosphereTokens.peak.dark : AtmosphereTokens.peak.light
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (light, layer) in lights {
                let hue = switch light.hue {
                case .primary: atmosphere.primary
                case .secondary: atmosphere.secondary
                case .edge: atmosphere.edge
                }
                let colour = NSColor(hue).usingColorSpace(.sRGB) ?? .clear
                let colours = AuroraLight.falloff.map {
                    colour.withAlphaComponent(peak * light.strength * $0.opacity).cgColor
                }
                if animated {
                    // From what is on screen, so switching quickly through sections never jumps.
                    let change = CABasicAnimation(keyPath: "colors")
                    change.fromValue = layer.presentation()?.colors ?? layer.colors
                    change.duration = 0.9
                    change.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    layer.add(change, forKey: "hk.colour")
                } else {
                    layer.removeAnimation(forKey: "hk.colour")
                }
                layer.colors = colours
            }
            CATransaction.commit()
        }
    }

    /// Sizes the lights to the window and lays out their paths. The animations share one fixed origin in the clock's
    /// time, so a resize keeps each light at the same place on its path.
    override func place() {
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        clock.frame = bounds
        for (light, layer) in lights {
            let side = light.radius * max(size.width, size.height) * 2
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            // The layers' y runs up, the lights' runs down.
            let home = CGPoint(x: light.anchor.x * size.width, y: (1 - light.anchor.y) * size.height)
            layer.position = home
            drift(layer, "position.x", from: home.x, by: light.sway.width * size.width, sweep: light.sweep.x, start: light.start)
            drift(layer, "position.y", from: home.y, by: light.sway.height * size.height, sweep: light.sweep.y, start: light.start)
        }
    }

    private func drift(_ layer: CALayer, _ key: String, from home: CGFloat, by sway: CGFloat, sweep: Double, start: Double) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = home - sway
        animation.toValue = home + sway
        animation.duration = sweep
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.timeOffset = start * sweep
        animation.beginTime = 0.001 // zero would mean "now"
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 24, preferred: 15)
        layer.add(animation, forKey: key)
    }
}
