import AppKit
import SwiftUI

// MARK: - Siri Wave Options ABI (macOS 26+)

#if compiler(>=6.2)
/// Exact 48-byte layout verified from SwiftUICore's
/// `SwiftUI._Glass.SiriWaveOptions.init(anchorPoint:opacity:personality:audioPowerLevel:)`
@available(macOS 26.0, *)
private struct SiriWaveOptionsRaw {
    var anchorX: Double
    var anchorY: Double
    var opacity: Float
    var personality: UInt8 // 0 = attending, 1 = thinking, 2 = responding, 3 = unresolved
    var _pad0: (UInt8, UInt8, UInt8) = (0, 0, 0)
    var audioPowerLevel: Float
    var _pad1: UInt32 = 0
    var audioMeters0: UInt64 = 0 // 0 => Optional.some (with audioMeters == nil)
    var audioMeters1: UInt64 = 0
}

@available(macOS 26.0, *)
enum SiriPersonality: UInt8, CaseIterable {
    case attending  = 0
    case thinking   = 1
    case responding = 2
    case unresolved = 3

    /// Keeping `"listening"` across all personalities preserves the glossy Liquid Glass orb rim
    /// and lets `DesignLibrary`'s `SiriWaveLayer` natively spring-morph between the listening wave
    /// (`waveR`) and the spinning fluid dots (`dotsR`) without recreating the glass recipe.
    var subvariantName: String { "listening" }
}

@available(macOS 26.0, *)
@_silgen_name("$s7SwiftUI6_GlassV4siriACvgZ")
private func _swiftui_glass_siri() -> Glass

@available(macOS 26.0, *)
extension Glass {
    @_silgen_name("$s7SwiftUI6_GlassV15siriWaveOptionsyA2C04SirieF0VSgF")
    fileprivate func _applyingSiriWaveOptions(_ options: UnsafePointer<SiriWaveOptionsRaw>) -> Glass

    @_silgen_name("$s7SwiftUI6_GlassV21forceActiveAppearanceyACSbF")
    fileprivate func _forceActiveAppearance(_ enabled: Bool) -> Glass

    @_silgen_name("$s7SwiftUI6_GlassV10subvariantyACSSSgF")
    fileprivate func _subvariant(_ name: String?) -> Glass

    @_silgen_name("$s7SwiftUI6_GlassV15excludingShadowyACSbF")
    fileprivate func _excludingShadow(_ enabled: Bool) -> Glass

    static func appleSiri(
        anchor: UnitPoint = .center,
        opacity: Float = 1.0,
        personality: SiriPersonality = .attending,
        audioPowerLevel: Float = -60.0
    ) -> Glass {
        let base = _swiftui_glass_siri()
            ._forceActiveAppearance(true)
            ._excludingShadow(true)
            ._subvariant(personality.subvariantName)
        var opts = SiriWaveOptionsRaw(
            anchorX: anchor.x,
            anchorY: anchor.y,
            opacity: opacity,
            personality: personality.rawValue,
            audioPowerLevel: audioPowerLevel
        )
        return withUnsafePointer(to: &opts) { ptr in
            base._applyingSiriWaveOptions(ptr)
        }
    }
}
#endif

// MARK: - Orb State

/// Shared observable state for the Freefall Siri orb. Owned by `CommandPanelController`.
/// Uses `Int` for personality so it can be referenced from code that runs on all macOS versions;
/// the `SiriPersonality` conversion happens only inside the `@available(macOS 26.0, *)` view.
@MainActor
final class OrbState: ObservableObject {
    /// Personality raw value (0=attending, 1=thinking, 2=responding, 3=unresolved).
    @Published var personality: Int = 0
    /// Perceptually mapped audio power level in dB (`-62 dB` idle silence to `-4 dB` active speech).
    @Published var audioPowerLevel: Float = -62.0
    /// Normalized 0...1 live voice energy used to drive organic orb size/undulation scaling.
    @Published var voiceLevel: Float = 0.0
    @Published var isVisible: Bool = false
    /// SwiftUI animate-in (0.92 -> 1.00 over 280ms) and animate-out (1.00 -> 0.86 over 65ms).
    @Published var orbScale: CGFloat = 1.0
    /// SwiftUI animate-in (0 -> 1 over 60ms) and animate-out (1 -> 0 over 65ms).
    @Published var orbOpacity: Double = 1.0
}

// MARK: - Orb View (macOS 26+)

#if compiler(>=6.2)
@available(macOS 26.0, *)
private struct NativeAppleSiriOrbView: View {
    @ObservedObject var state: OrbState
    let diameter: CGFloat
    let canvasSize: CGFloat

    /// Staggered X/Y spring scale matching CampoUIInternal's `thinkingScaleX`, `thinkingScaleY`,
    /// `thinkingScaleSpring` (0.35s), and `thinkingScaleYDelay` (0.06s) on listening <-> thinking transitions.
    @State private var morphScaleX: CGFloat = 1.0
    @State private var morphScaleY: CGFloat = 1.0
    /// Spring-smoothed voice expansion so the orb visibly grows and breathes as you speak.
    @State private var voiceScale: CGFloat = 1.0
    @State private var transitionGeneration: UInt64 = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !state.isVisible)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let personality = SiriPersonality(rawValue: UInt8(state.personality)) ?? .attending
            let power: Float = {
                switch personality {
                case .attending:
                    // Idle listening silence (-62 dB) seamlessly lifted by live mic audio up to -4 dB.
                    let idle = -62.0 + Float(sin(t * 1.8) * 3.0)
                    return max(state.audioPowerLevel, idle)
                case .thinking:
                    return -48.0 + Float(sin(t * 2.8) * 5.0)
                case .responding:
                    let speechWave = -20.0 + Float(max(0, sin(t * 5.2)) * 14.0 + sin(t * 8.1) * 4.0)
                    return max(state.audioPowerLevel, speechWave)
                case .unresolved:
                    return -65.0
                }
            }()

            // Subtle organic breathing undulation while listening (modeled on CampoUIInternal's
            // OrbUndulationView 3-phase pulse, peaking softly when voice is active).
            let undulationX: CGFloat = personality == .attending
                ? 1.0 + CGFloat(sin(t * 2.4)) * 0.012 + CGFloat(sin(t * 3.9 + 1.57)) * 0.008 * CGFloat(state.voiceLevel)
                : 1.0
            let undulationY: CGFloat = personality == .attending
                ? 1.0 + CGFloat(sin(t * 2.4 + 2.09)) * 0.012 + CGFloat(cos(t * 3.9)) * 0.008 * CGFloat(state.voiceLevel)
                : 1.0

            let totalScaleX = state.orbScale * morphScaleX * voiceScale * undulationX
            let totalScaleY = state.orbScale * morphScaleY * voiceScale * undulationY

            // Pure Apple `SwiftUI._Glass.siri` + `.subvariant("listening")` + `._excludingShadow(true)` + `SiriWaveOptions`
            // paired with an exterior-only drop shadow fitted to Apple's live Siri orb shadow
            // (interior punched out with `.destinationOut` so live desktop refraction stays 100% clear).
            ZStack {
                ZStack {
                    Circle()
                        .fill(Color.black)
                        .frame(width: diameter, height: diameter)
                        .shadow(color: .black.opacity(0.78), radius: OrbView.shadowRadius, x: 0, y: OrbView.shadowYOffset)
                    Circle()
                        .fill(Color.black)
                        .frame(width: diameter, height: diameter)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()

                Color.clear
                    .frame(width: diameter, height: diameter)
                    .glassEffect(
                        Glass.appleSiri(
                            anchor: .center,
                            opacity: 1.0,
                            personality: personality,
                            audioPowerLevel: power
                        ),
                        in: Circle()
                    )
            }
            .scaleEffect(x: totalScaleX, y: totalScaleY)
            .opacity(state.orbOpacity)
            .frame(width: canvasSize, height: canvasSize)
        }
        .onChange(of: state.voiceLevel) { _, newLevel in
            let personality = SiriPersonality(rawValue: UInt8(state.personality)) ?? .attending
            let target: CGFloat = personality == .attending
                ? (1.0 + CGFloat(min(max(newLevel, 0), 1)) * 0.14)
                : 1.0
            withAnimation(.spring(duration: 0.18, bounce: 0.25)) {
                voiceScale = target
            }
        }
        .onChange(of: state.personality) { oldRaw, newRaw in
            animatePersonalityTransition(from: oldRaw, to: newRaw)
        }
        .preferredColorScheme(.dark)
    }

    /// Replicates CampoUIInternal's staggered X/Y spring squish when switching between
    /// listening and thinking (`thinkingScaleSpring` ~0.35s, `thinkingScaleYDelay` ~0.06s),
    /// complementing `DesignLibrary`'s native center-dot -> fluid-dots morph.
    private func animatePersonalityTransition(from oldRaw: Int, to newRaw: Int) {
        guard oldRaw != newRaw else { return }
        transitionGeneration &+= 1
        let gen = transitionGeneration

        if newRaw == Int(SiriPersonality.thinking.rawValue) {
            // Entering thinking: brief organic squeeze as the wave collapses into the center dot,
            // then spring-bloom into the spinning fluid dots (slightly tighter 0.96 resting scale).
            withAnimation(.spring(duration: 0.16, bounce: 0.15)) {
                voiceScale = 1.0
                morphScaleX = 0.88
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                guard transitionGeneration == gen else { return }
                withAnimation(.spring(duration: 0.16, bounce: 0.15)) {
                    morphScaleY = 0.88
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                guard transitionGeneration == gen else { return }
                withAnimation(.spring(duration: 0.35, bounce: 0.35)) {
                    morphScaleX = 0.96
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                guard transitionGeneration == gen else { return }
                withAnimation(.spring(duration: 0.35, bounce: 0.35)) {
                    morphScaleY = 0.96
                }
            }
        } else {
            // Returning to listening / idle: spring back to full 1.00 scale with staggered Y settle.
            withAnimation(.spring(duration: 0.35, bounce: 0.28)) {
                morphScaleX = 1.0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                guard transitionGeneration == gen else { return }
                withAnimation(.spring(duration: 0.35, bounce: 0.28)) {
                    morphScaleY = 1.0
                }
            }
        }
    }
}
#endif

/// The orb shown in the command panel when Textless mode is on.
/// Falls back to a simple mic indicator on macOS < 26.
struct OrbView: View {
    /// Exact diameter measured from live macOS 27 Siri orb (`R = 105px` Retina -> `104pt`).
    static let baseDiameter: CGFloat = 104
    /// Radius of the exterior orb shadow.
    static let shadowRadius: CGFloat = 22
    /// Vertical offset of the exterior orb shadow.
    static let shadowYOffset: CGFloat = 17
    /// Extra transparent space past the mathematically required shadow bounds. This keeps the
    /// exported PNG's shadow falloff smooth instead of letting it fade out right at the edge.
    static let shadowOverscan: CGFloat = 24
    /// Transparent margin on every side so the exterior drop shadow never clips at the panel edge.
    static let shadowPadding: CGFloat = shadowRadius + abs(shadowYOffset) + shadowOverscan
    /// Total transparent canvas/panel size for the textless orb at 1x scale.
    static let baseCanvasSize: CGFloat = baseDiameter + shadowPadding * 2

    @ObservedObject var state: OrbState
    /// User-chosen scale multiplier for the textless orb (default 1.0).
    let scale: CGFloat

    var body: some View {
        // Bake the user's scale into the orb's dimensions (not just a .scaleEffect on a fixed
        // canvas) so the slider actually resizes the orb. The shadow padding scales too so the
        // canvas always fits the orb plus its exterior drop shadow.
        #if compiler(>=6.2)
        let diameter = Self.baseDiameter * scale
        let canvasSize = Self.baseCanvasSize * scale
        if #available(macOS 26.0, *) {
            NativeAppleSiriOrbView(state: state, diameter: diameter, canvasSize: canvasSize)
                .frame(width: canvasSize, height: canvasSize)
        } else {
            fallbackIndicator
        }
        #else
        fallbackIndicator
        #endif
    }

    private var fallbackIndicator: some View {
        let listening = state.personality == 0
        return ZStack {
            Circle().fill(Color.white.opacity(0.08))
            Image(systemName: listening ? "mic.fill" : "mic.slash")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
        }
        .frame(width: 30 * scale, height: 30 * scale)
    }
}
