import AppKit
import SwiftUI
import FreefallCore

/// The command panel's content: a compact input row plus, only when there is something to
/// show, hints, the live transcript, the conversation, activity and confirmation.
struct CommandPanelView: View {
    static let width: CGFloat = 550
    static let rowHeight: CGFloat = 60
    static let cornerRadius: CGFloat = 30

    @ObservedObject var model: CommandPanelModel
    let meter: CommandPanelVoiceMeter
    let orbState: OrbState
    /// True when the panel's window supplies the Liquid Glass background (macOS 26+,
    /// `UIGlassHostView`), so this view draws none of its own. False keeps the older
    /// hand-drawn HUD material and gradient.
    var usesExternalGlass = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            CommandPanelInputRow(model: model, meter: meter, orbState: orbState)
                .frame(height: model.isTextless ? nil : Self.rowHeight)
            if model.hasDetails {
                CommandPanelDetails(model: model)
                    .transition(.opacity)
            }
        }
        .frame(width: Self.width)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
        // The window follows this height (a preference key never reached the window here).
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
            model.onContentHeightChange(height)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.hasDetails)
        // minHeight 0: until the window has grown, overflow goes below instead of the content
        // being centered and cut off at the top.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    /// The panel's own backing, only when the window is not supplying Liquid Glass. With the
    /// glass host (macOS 26+) the system draws the tint and the rim, so there is no hand-drawn
    /// edge highlight here, matching Speak's recorder pill.
    @ViewBuilder
    private var background: some View {
        if usesExternalGlass {
            Color.clear
        } else {
            ZStack {
                CommandPanelBackground(cornerRadius: Self.cornerRadius)
                LinearGradient(colors: [Color(white: 0.11).opacity(0.82), Color(white: 0.06).opacity(0.88)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.08)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
            )
        }
    }
}

// MARK: - Input row

private struct CommandPanelInputRow: View {
    @ObservedObject var model: CommandPanelModel
    let meter: CommandPanelVoiceMeter
    let orbState: OrbState

    var body: some View {
        if model.isTextless {
            // Textless mode: show only the orb, centered, nothing else behind it.
            OrbView(state: orbState)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, 20)
                .padding(.trailing, 12)
                .background(CommandPanelDragArea())
        } else {
            // Normal mode: text input row with mic and menu buttons.
            HStack(spacing: 10) {
                ZStack(alignment: .leading) {
                    CommandPanelTextField(
                        text: $model.input,
                        showsTranscript: model.input.isEmpty && model.liveTranscript?.isEmpty == false,
                        onReturn: { model.onReturn() },
                        onEscape: { model.onEscape() },
                        onCreate: { model.textField = $0 }
                    )
                    if model.input.isEmpty {
                        if let transcript = model.liveTranscript, !transcript.isEmpty {
                            // Live speech: left-aligned in the input row, matching typed text.
                            // User speech is right-aligned only when shown below in the conversation.
                            Text(transcript)
                                .font(.system(size: 17))
                                .foregroundStyle(Color.white.opacity(0.78))
                                .lineLimit(1)
                                .truncationMode(.head)
                                .allowsHitTesting(false)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            // Placeholder hint: always left-aligned.
                            Text("Tell Freefall what to do…")
                                .font(.system(size: 17))
                                .foregroundStyle(Color.white.opacity(0.42))
                                .lineLimit(1)
                                .truncationMode(.head)
                                .allowsHitTesting(false)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                CommandPanelMicButton(isListening: model.isListening, meter: meter) {
                    model.onToggleVoice()
                }
                CommandPanelMenu(model: model)
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .background(CommandPanelDragArea())
        }
    }
}

private struct CommandPanelMicButton: View {
    let isListening: Bool
    @ObservedObject var meter: CommandPanelVoiceMeter
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isListening {
                    // Default state: recording. Gray circle, white mic.
                    Circle().fill(Color.white.opacity(0.08))
                    Image(systemName: "mic.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                } else {
                    // Mute state: white circle with a red mic slash.
                    Circle().fill(Color.white)
                    Image(systemName: "mic.slash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(nsColor: Brand.recording))
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(CommandPanelPressStyle())
        .help(isListening ? "Mute mic" : "Unmute mic")
        .accessibilityLabel(isListening ? "Mute mic" : "Unmute mic")
    }
}

private struct CommandPanelMenu: View {
    @ObservedObject var model: CommandPanelModel

    var body: some View {
        Menu {
            ForEach(model.modelSections) { section in
                Section(section.title) {
                    ForEach(section.choices) { choice in
                        Button(choice.id == model.modelID ? choice.menuTitle + " \u{2713}" : choice.menuTitle) {
                            model.onSelectModel(choice.id)
                        }
                    }
                }
            }
            Divider()
            Button {
                model.onToggleTextless()
            } label: {
                HStack {
                    Text("Textless")
                    if model.isTextless {
                        Image(systemName: "checkmark")
                    }
                }
            }
            Button("New Conversation") { model.onNewConversation() }
            Button("Settings…") { model.onSettings() }
        } label: {
            Color.clear
                .frame(width: 30, height: 30)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .background(Circle().fill(Color.white.opacity(0.08)))
        .overlay {
            Image(systemName: "sparkle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.75))
                .allowsHitTesting(false)
        }
        .help(ModelChoice.named(model.modelID).detail)
        .accessibilityLabel("Model: \(ModelChoice.named(model.modelID).name)")
    }
}

// MARK: - Details

private struct CommandPanelDetails: View {
    @ObservedObject var model: CommandPanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let hint = model.setupHint {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(Color.uiAccent)
                    Text(CommandPanelCommandText.attributed(hint, baseSize: 12.5))
                        .font(.system(size: 12.5))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
            }
            if !model.messages.isEmpty {
                CommandPanelConversation(
                    messages: model.messages,
                    errorActions: CommandPanelErrorActions(
                        retryInstruction: model.retryInstruction,
                        onRetry: { model.onRetry() },
                        onSettings: { model.onSettings() }))
            }
            if let question = model.confirmation {
                CommandPanelConfirmCard(question: question, showsKeys: model.panelIsKey, onAnswer: { model.onConfirm($0) })
            }
            if !(model.activity ?? "").isEmpty || model.latencyText != nil {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.activity ?? "")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    if let latency = model.latencyText {
                        Text(latency)
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }
}

/// Buttons on the newest error: run the task again, or open Settings to fix the provider.
private struct CommandPanelErrorActions {
    let retryInstruction: String?
    let onRetry: () -> Void
    let onSettings: () -> Void
}

/// The current task's messages; grows up to `maxHeight`, then scrolls with the newest visible.
private struct CommandPanelConversation: View {
    let messages: [CommandPanelModel.Message]
    let errorActions: CommandPanelErrorActions
    @State private var contentHeight: CGFloat = 0
    private static let maxHeight: CGFloat = 260

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(messages) { message in
                        CommandPanelMessageView(message: message,
                                                actions: message.id == messages.last?.id ? errorActions : nil)
                            .id(message.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Measured directly: a preference key from inside the scroll view never arrived in this panel,
                // which left the conversation 1 pt tall (messages, errors included, cut off to a sliver).
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .scrollIndicators(contentHeight > Self.maxHeight ? .automatic : .never)
            .frame(height: min(max(contentHeight, 1), Self.maxHeight))
            .onAppear { scrollToBottom(proxy) }
            .onChange(of: messages.last?.id) { scrollToBottom(proxy) }
            .onChange(of: contentHeight) { scrollToBottom(proxy) }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        guard let last = messages.last?.id else { return }
        proxy.scrollTo(last, anchor: .bottom)
    }
}

private struct CommandPanelMessageView: View {
    let message: CommandPanelModel.Message
    /// Set on the newest message only; shown when it is an error.
    let actions: CommandPanelErrorActions?

    var body: some View {
        switch message.role {
        case .user:
            Text(message.text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .agent:
            Text(message.text)
                .font(.system(size: 13))
                .foregroundStyle(.primary.opacity(0.9))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .error:
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                    Text(CommandPanelCommandText.attributed(message.text, baseSize: 12.5))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(nsColor: .systemRed).opacity(0.95))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let actions {
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Settings…") { actions.onSettings() }
                            .buttonStyle(CommandPanelCardButtonStyle(prominent: false))
                        if let instruction = actions.retryInstruction {
                            Button("Try Again") { actions.onRetry() }
                                .buttonStyle(CommandPanelCardButtonStyle(prominent: true))
                                .help("Run “\(instruction.truncatedForDisplay(60))” again")
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.red.opacity(0.12)))
        }
    }
}

private struct CommandPanelConfirmCard: View {
    let question: String
    /// Return / Escape only answer while the panel has keyboard focus; otherwise the keys aren't shown.
    let showsKeys: Bool
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Freefall wants to:")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Text(question)
                .font(.system(size: 13.5, weight: .medium))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button { onAnswer(false) } label: {
                    CommandPanelKeyLabel(title: "Cancel", key: showsKeys ? "esc" : nil)
                }
                .buttonStyle(CommandPanelCardButtonStyle(prominent: false))
                Button { onAnswer(true) } label: {
                    CommandPanelKeyLabel(title: "Continue", key: showsKeys ? "↩" : nil)
                }
                .buttonStyle(CommandPanelCardButtonStyle(prominent: true))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.uiAccent.opacity(0.45), lineWidth: 1)
        )
    }
}

private struct CommandPanelKeyLabel: View {
    let title: String
    let key: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .medium))
            if let key {
                Text(key).font(.system(size: 10.5, weight: .medium)).opacity(0.6)
            }
        }
    }
}

// MARK: - Styles and AppKit bridges

private struct CommandPanelPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct CommandPanelCardButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(prominent ? Color.uiAccent : Color.white.opacity(0.1))
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// Dark HUD material with rounded corners (masked so the behind-window blur is clipped too).
private struct CommandPanelBackground: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.maskImage = Self.mask(radius: cornerRadius)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    private static func mask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Empty space in the input row that drags the panel.
private struct CommandPanelDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { CommandPanelDragView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

private final class CommandPanelDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

/// A borderless single-line NSTextField. Return/Escape go through the field editor's
/// command handling, so input-method composition keeps working.
private struct CommandPanelTextField: NSViewRepresentable {
    @Binding var text: String
    let showsTranscript: Bool
    let onReturn: () -> Void
    let onEscape: () -> Void
    let onCreate: (NSTextField) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17, weight: .regular)
        field.textColor = .white
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.setAccessibilityLabel("Instruction")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        onCreate(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text {
            field.stringValue = text
            // AppKit selects the whole editor when its string is replaced. Place the caret
            // at the end only for a programmatic replacement; leave user selections alone.
            if let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            }
        }
        // Keep the field focused during dictation while drawing partial speech over it.
        (field.currentEditor() as? NSTextView)?.insertionPointColor = showsTranscript ? .clear : .white
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommandPanelTextField

        init(parent: CommandPanelTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onReturn()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEscape()
                return true
            default:
                return false
            }
        }
    }
}
