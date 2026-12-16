import AppKit
import Carbon.HIToolbox
import QuartzCore
import SwiftUI

// MARK: - Direct SwiftUI._Glass.siri + SiriWaveOptions ABI Bridge
// Exact 48-byte layout verified from SwiftUICore's
// `SwiftUI._Glass.SiriWaveOptions.init(anchorPoint:opacity:personality:audioPowerLevel:)`
struct SiriWaveOptionsRaw {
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

enum SiriPersonality: UInt8, CaseIterable {
    case attending  = 0
    case thinking   = 1
    case responding = 2
    case unresolved = 3

    var label: String {
        switch self {
        case .attending:  return "Listening"
        case .thinking:   return "Thinking"
        case .responding: return "Speaking"
        case .unresolved: return "Unresolved"
        }
    }

    /// Exact `DesignLibrary` `SiriRecipe` subvariant name used by `CampoUIInternal` (`__siriSubvariantName`)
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

// MARK: - Observable State & SwiftUI View
@MainActor
final class SiriOrbState: ObservableObject {
    @Published var personality: SiriPersonality = .attending
    @Published var audioPowerLevel: Float = -62.0
    @Published var isVisible: Bool = false
    @Published var orbScale: CGFloat = 0.92
    @Published var orbOpacity: Double = 0.0
}

@available(macOS 26.0, *)
struct NativeAppleSiriOrbView: View {
    @ObservedObject var state: SiriOrbState
    let diameter: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !state.isVisible)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let power: Float = {
                switch state.personality {
                case .attending:
                    // Idle listening silence in dB (-62 dB -> subtle wave, matching Apple's idle Siri orb)
                    return -62.0 + Float(sin(t * 1.8) * 3.0)
                case .thinking:
                    return -48.0 + Float(sin(t * 2.8) * 5.0)
                case .responding:
                    return -24.0 + Float(max(0, sin(t * 5.2)) * 14.0 + sin(t * 8.1) * 4.0)
                case .unresolved:
                    return -65.0
                }
            }()

            // Pure Apple `SwiftUI._Glass.siri` + `.subvariant("listening")` + `SiriWaveOptions`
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
                            personality: state.personality,
                            audioPowerLevel: power
                        ),
                        in: Circle()
                    )
            }
            .scaleEffect(state.orbScale)
            .opacity(state.orbOpacity)
            .frame(width: diameter + 160, height: diameter + 160)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Floating Borderless Panel Controller
@MainActor
final class OrbPanelController {
    private var panel: NSPanel?
    let state = SiriOrbState()
    /// Exact diameter measured from live macOS 27 Siri orb (`R = 105px` Retina -> `104pt`)
    /// + 80pt padding on every side so Liquid Glass's native drop shadow never clips at the panel edge.
    private let orbDiameter: CGFloat = 104
    private let panelSize: CGFloat = 264

    init() {
        setupPanel()
    }

    private func setupPanel() {
        let rect = NSRect(x: 0, y: 0, width: panelSize, height: panelSize)
        let panel = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.alphaValue = 1.0

        if #available(macOS 26.0, *) {
            let hosting = NSHostingView(rootView: NativeAppleSiriOrbView(state: state, diameter: orbDiameter))
            hosting.frame = rect
            hosting.autoresizingMask = [.width, .height]
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = hosting
        }

        self.panel = panel
    }

    func show(at customOrigin: NSPoint? = nil) {
        guard let panel, !state.isVisible else { return }
        if let origin = customOrigin {
            panel.setFrameOrigin(origin)
        } else if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            let x = vf.midX - panelSize / 2
            let y = vf.minY + 90
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        state.orbScale = 0.92
        state.orbOpacity = 0.0
        state.isVisible = true
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        // Matches Apple's 60 FPS animate-in (`apple_anim_in_strip.png`):
        // Immediate bright pop-in (60ms fade) + smooth 0.92 -> 1.00 bloom over ~280ms
        withAnimation(.easeOut(duration: 0.06)) {
            state.orbOpacity = 1.0
        }
        withAnimation(.easeOut(duration: 0.28)) {
            state.orbScale = 1.0
        }
    }

    func hide() {
        guard let panel, state.isVisible else { return }
        state.isVisible = false

        // Matches Apple's 60 FPS animate-out (`siri_live_out_strip.png`):
        // Snappy ~65ms dissolve (3-4 frames @ 60fps) with subtle 1.00 -> 0.86 shrink
        withAnimation(.easeIn(duration: 0.065)) {
            state.orbOpacity = 0.0
            state.orbScale = 0.86
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            Task { @MainActor in
                guard let self, !self.state.isVisible else { return }
                panel.orderOut(nil)
            }
        }
    }

    func toggle() {
        if state.isVisible { hide() } else { show() }
    }

    func cyclePersonality() {
        let all = SiriPersonality.allCases
        let idx = (Int(state.personality.rawValue) + 1) % all.count
        state.personality = all[idx]
    }
}

// MARK: - App Delegate with Left Option + Shift Hotkey
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var orbController: OrbPanelController!
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var leftOptionDown = false
    private var shiftDown = false
    private var comboActive = false
    private var modeMenuItem: NSMenuItem?
    var autoShowOrigin: NSPoint?
    var autoHideAfter: Double?

    func applicationDidFinishLaunching(_ notification: Notification) {
        orbController = OrbPanelController()
        setupStatusBar()
        setupHotkeyMonitors()
        if let origin = autoShowOrigin {
            orbController.show(at: origin)
            if let delay = autoHideAfter {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.orbController.hide()
                }
            }
        }
    }

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.title = "◎"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Toggle Orb (Left ⌥ + ⇧)", action: #selector(toggleOrb), keyEquivalent: ""))

        let modeItem = NSMenuItem(title: "Mode: \(orbController.state.personality.label)", action: #selector(cycleMode), keyEquivalent: "m")
        menu.addItem(modeItem)
        self.modeMenuItem = modeItem

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Siri Orb Demo", action: #selector(quitApp), keyEquivalent: "q"))
        item.menu = menu
        self.statusItem = item
    }

    private func setupHotkeyMonitors() {
        let handler: (NSEvent) -> Void = { [weak self] event in
            Task { @MainActor in
                self?.handleFlagsChanged(event)
            }
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handler(event)
            return event
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let flags = event.modifierFlags
        let keyCode = event.keyCode
        if keyCode == UInt16(kVK_Option) {
            leftOptionDown = flags.contains(.option)
        } else if !flags.contains(.option) {
            leftOptionDown = false
        }
        shiftDown = flags.contains(.shift)

        let bothDown = leftOptionDown && shiftDown
        if bothDown && !comboActive {
            comboActive = true
            orbController.toggle()
        } else if !bothDown {
            comboActive = false
        }
    }

    @objc private func toggleOrb() { orbController.toggle() }

    @objc private func cycleMode() {
        orbController.cyclePersonality()
        modeMenuItem?.title = "Mode: \(orbController.state.personality.label)"
    }

    @objc private func quitApp() { NSApp.terminate(nil) }
}

// MARK: - Entry Point
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
let args = CommandLine.arguments
if let idx = args.firstIndex(of: "--show-at"), idx + 2 < args.count,
   let x = Double(args[idx + 1]), let y = Double(args[idx + 2]) {
    delegate.autoShowOrigin = NSPoint(x: x, y: y)
}
if let idx = args.firstIndex(of: "--hide-after"), idx + 1 < args.count,
   let sec = Double(args[idx + 1]) {
    delegate.autoHideAfter = sec
}
app.delegate = delegate
app.run()
