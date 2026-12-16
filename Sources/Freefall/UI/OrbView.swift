import AppKit
import SwiftUI

// MARK: - Siri Wave Options ABI (macOS 26+)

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

    /// Exact `DesignLibrary` `SiriRecipe` subvariant name used by `CampoUIInternal`.
    var subvariantName: String {
        switch self {
        case .attending:  return "listening"
        case .thinking:   return "thinking"
        case .responding: return "listening" // keeps full Liquid Glass orb refraction while wave reacts to speech
        case .unresolved: return "listening"
        }
    }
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

// MARK: - Orb State

/// Shared observable state for the Freefall Siri orb. Owned by `CommandPanelController`.
/// Uses `Int` for personality so it can be referenced from code that runs on all macOS versions;
/// the `SiriPersonality` conversion happens only inside the `@available(macOS 26.0, *)` view.
@MainActor
final class OrbState: ObservableObject {
    /// Personality raw value (0=attending, 1=thinking, 2=responding, 3=unresolved).
    @Published var personality: Int = 0
    @Published var audioPowerLevel: Float = -62.0
    @Published var isVisible: Bool = false
    /// SwiftUI animate-in (0.92 -> 1.00 over 280ms) and animate-out (1.00 -> 0.86 over 65ms).
    @Published var orbScale: CGFloat = 1.0
    /// SwiftUI animate-in (0 -> 1 over 60ms) and animate-out (1 -> 0 over 65ms).
    @Published var orbOpacity: Double = 1.0
}

// MARK: - Orb View (macOS 26+)

@available(macOS 26.0, *)
private struct NativeAppleSiriOrbView: View {
    @ObservedObject var state: OrbState
    let diameter: CGFloat
    let canvasSize: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !state.isVisible)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let personality = SiriPersonality(rawValue: UInt8(state.personality)) ?? .attending
            let power: Float = {
                switch personality {
                case .attending:
                    // Idle listening silence in dB (-62 dB -> subtle wave, matching Apple's idle Siri orb),
                    // driven upward in real time when live microphone audio arrives.
                    let idle = -62.0 + Float(sin(t * 1.8) * 3.0)
                    return max(state.audioPowerLevel, idle)
                case .thinking:
                    return -48.0 + Float(sin(t * 2.8) * 5.0)
                case .responding:
                    let speechWave = -24.0 + Float(max(0, sin(t * 5.2)) * 14.0 + sin(t * 8.1) * 4.0)
                    return max(state.audioPowerLevel, speechWave)
                case .unresolved:
                    return -65.0
                }
            }()

            // Pure Apple `SwiftUI._Glass.siri` + `.subvariant(...)` + `._excludingShadow(true)` + `SiriWaveOptions`
            // paired with an exterior-only drop shadow fitted to Apple's live Siri orb shadow
            // (interior punched out with `.destinationOut` so live desktop refraction stays 100% clear).
            ZStack {
                ZStack {
                    Circle()
                        .fill(Color.black)
                        .frame(width: diameter, height: diameter)
                        .shadow(color: .black.opacity(0.78), radius: 22, x: 0, y: 17)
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
            .scaleEffect(state.orbScale)
            .opacity(state.orbOpacity)
            .frame(width: canvasSize, height: canvasSize)
        }
        .preferredColorScheme(.dark)
    }
}

/// The orb shown in the command panel when Textless mode is on.
/// Falls back to a simple mic indicator on macOS < 26.
struct OrbView: View {
    /// Exact diameter measured from live macOS 27 Siri orb (`R = 105px` Retina -> `104pt`).
    static let diameter: CGFloat = 104
    /// 80pt transparent margin on every side so the exterior drop shadow (`radius: 22, y: 17`)
    /// never clips at the panel edge.
    static let shadowPadding: CGFloat = 80
    /// Total transparent canvas/panel size for the textless orb (`264x264pt`).
    static let canvasSize: CGFloat = diameter + shadowPadding * 2

    @ObservedObject var state: OrbState

    var body: some View {
        if #available(macOS 26.0, *) {
            NativeAppleSiriOrbView(state: state, diameter: Self.diameter, canvasSize: Self.canvasSize)
                .frame(width: Self.canvasSize, height: Self.canvasSize)
        } else {
            // Fallback: simple mic indicator
            let listening = state.personality == 0
            ZStack {
                Circle().fill(Color.white.opacity(0.08))
                Image(systemName: listening ? "mic.fill" : "mic.slash")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
        }
    }
}
