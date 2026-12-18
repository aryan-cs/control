import AppKit
import SwiftUI

// Liquid Glass styling ported from Speak (VoiceInk's DesignSystem/Native).
// Speak's floating surfaces (recorder pill, notification pop-up) render their glass through
// `GlassHostView` inside an `ActiveGlassPanel`; its main window uses a sidebar-material
// background with a translucent window tint. Freefall's command panel is the same kind of
// floating surface as Speak's recorder, and its Settings/onboarding windows take the
// main-window treatment. Everything is prefixed `UI` like the other shared pieces here.

// MARK: - Active glass panel

/// A floating panel whose Liquid Glass renders the way the Dock's does. AppKit flattens glass in
/// an inactive window into frosted gray; a command panel is often not key (the agent needs the
/// keyboard in the user's app), so without this its glass would look inactive most of the time.
class UIActiveGlassPanel: NSPanel {
    // Private AppKit hooks that glass asks about the window's active state. If a later macOS drops
    // them, nothing breaks: the panel just gets the inactive look again.
    @objc(_hasActiveAppearance) func glassHasActiveAppearance() -> Bool { true }
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func glassHasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
}

// MARK: - Glass host

#if compiler(>=6.2)
/// Liquid Glass backing for a floating panel's content, on macOS 26 and later. The caller keeps
/// its pre-glass background for older systems (see `UIGlass.host(for:cornerRadius:)`).
@available(macOS 26.0, *)
final class UIGlassHostView: NSView {
    private let compositorAwakener = NSVisualEffectView()
    let glassView = NSGlassEffectView()

    /// Dims the glass like the Dock's: matched against the real Dock over gray backgrounds from 14%
    /// to 50% with the system's glass tint setting at its default (within one level of 255 above 30%).
    static let dockMatchedTint = NSColor.black.withAlphaComponent(0.28)

    var cornerRadius: CGFloat {
        didSet {
            compositorAwakener.layer?.cornerRadius = cornerRadius
            glassView.cornerRadius = cornerRadius
        }
    }

    init(
        contentView: NSView,
        cornerRadius: CGFloat,
        style: NSGlassEffectView.Style = .clear,
        tintColor: NSColor
    ) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        compositorAwakener.material = .underWindowBackground
        compositorAwakener.blendingMode = .behindWindow
        compositorAwakener.state = .active
        compositorAwakener.isEmphasized = false
        compositorAwakener.alphaValue = 0.01
        compositorAwakener.translatesAutoresizingMaskIntoConstraints = false
        compositorAwakener.wantsLayer = true
        compositorAwakener.layer?.cornerRadius = cornerRadius
        compositorAwakener.layer?.masksToBounds = true

        glassView.style = style
        glassView.cornerRadius = cornerRadius
        glassView.tintColor = tintColor
        glassView.appearance = NSAppearance(named: .darkAqua)
        glassView.translatesAutoresizingMaskIntoConstraints = false

        contentView.translatesAutoresizingMaskIntoConstraints = false
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor

        addSubview(compositorAwakener)
        addSubview(glassView)
        glassView.contentView = contentView

        NSLayoutConstraint.activate([
            compositorAwakener.leadingAnchor.constraint(equalTo: leadingAnchor),
            compositorAwakener.trailingAnchor.constraint(equalTo: trailingAnchor),
            compositorAwakener.topAnchor.constraint(equalTo: topAnchor),
            compositorAwakener.bottomAnchor.constraint(equalTo: bottomAnchor),

            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),

            contentView.leadingAnchor.constraint(equalTo: glassView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: glassView.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: glassView.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: glassView.bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
#endif

// MARK: - Glass plumbing

/// Whether this system has Liquid Glass (macOS 26+), and the host view for a panel's content:
/// the glass host where available, the content itself (with its own older background) elsewhere.
enum UIGlass {
    static var isAvailable: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    @MainActor
    static func host(for contentView: NSView, cornerRadius: CGFloat, glassLevel: GlassLevel = .medium) -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return UIGlassHostView(contentView: contentView, cornerRadius: cornerRadius, tintColor: glassLevel.tintColor)
        }
        #endif
        return contentView
    }

    @MainActor
    static func setTintColor(_ tintColor: NSColor, on hostView: NSView?) {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glassHost = hostView as? UIGlassHostView {
            glassHost.glassView.tintColor = tintColor
        }
        #endif
    }
}

/// `NSVisualEffectView` in SwiftUI, always active. The background material for Freefall's titled
/// windows, as in Speak's main window (sidebar material behind the window).
struct UIVisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        configure(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        configure(view)
    }

    private func configure(_ view: NSVisualEffectView) {
        if view.material != material { view.material = material }
        if view.blendingMode != blendingMode { view.blendingMode = blendingMode }
        if view.state != .active { view.state = .active }
        view.isEmphasized = false
    }
}

/// The titled-window background from Speak's main window: sidebar material blended behind the
/// window, dimmed with the window color at half strength so controls stay readable. The window
/// itself must be clear (`backgroundColor = .clear`) for the blend to show.
struct UIWindowGlassBackground: View {
    var body: some View {
        ZStack {
            UIVisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            Color(nsColor: .windowBackgroundColor).opacity(0.50)
        }
        .ignoresSafeArea()
    }
}

/// Speak's card fill and border (`AppCardBackground`): a faint secondary fill with a separator
/// stroke, so cards read as raised surfaces on the glass window background.
struct UICardBackground: View {
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.secondary.opacity(0.10))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.28), lineWidth: 1)
            )
    }
}
