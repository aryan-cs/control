import AppKit
import SwiftUI
import FreefallCore

/// The Settings window: a SwiftUI form bound directly to `AppSettings`.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: UIEditableWindow
    private let permissionMonitor: UIPermissionMonitor
    private let claudeStatus: UIClaudeStatusModel
    private var hasBeenShown = false
    private let autosavesFrame: Bool

    /// `autosavesFrame: false` (debug snapshots) leaves the user's saved window frame alone.
    init(settings: AppSettings, claudeStatus: @escaping () async -> ClaudeStatus, permissions: PermissionsProviding,
         autosavesFrame: Bool = true) {
        self.autosavesFrame = autosavesFrame
        permissionMonitor = UIPermissionMonitor(permissions: permissions)
        self.claudeStatus = UIClaudeStatusModel(fetch: claudeStatus)
        window = UIEditableWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true)
        super.init()

        window.title = "Freefall Settings"
        // Clear so the glass window background (sidebar material blended behind the window)
        // shows through, as in Speak's main window.
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 460, height: 420)
        if autosavesFrame { window.setFrameAutosaveName("FreefallSettingsWindow") }
        let host = NSHostingView(rootView: SettingsView(
            settings: settings, permissions: permissionMonitor, claude: self.claudeStatus,
            onDone: { [weak window] in window?.close() }))
        // Only enforce the minimum size; the user may resize the window freely.
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.delegate = self
    }

    /// Shows the window and activates Freefall (it is a normal window).
    func show() {
        if !hasBeenShown {
            hasBeenShown = true
            if !autosavesFrame || !window.setFrameUsingName("FreefallSettingsWindow") { window.center() }
        }
        keepOnScreen()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        permissionMonitor.setActive(true)
        if !claudeStatus.isChecking { claudeStatus.recheck() }
    }

    /// A saved frame from another display, or one taller than this screen, can put the title bar
    /// (and its close button) out of reach: shrink and move the window into the visible area.
    private func keepOnScreen() {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        var frame = window.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        if frame != window.frame { window.setFrame(frame, display: false) }
    }

    /// Debug (`--panel-snapshot`): renders the window's content to a PNG.
    func debugSnapshot(to url: URL) -> String {
        window.uiDebugSnapshot(to: url)
    }

    func close() { window.close() }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        permissionMonitor.setActive(false)
        // Don't leave Freefall active without a window: typing (the user's and the agent's) would
        // go nowhere instead of to the app they were using.
        if !NSApp.windows.contains(where: { $0 !== window && $0.isVisible && $0.styleMask.contains(.titled) }) {
            UIActivation.yieldToPreviousApp()
        }
    }

    /// Polls permissions only while the window can actually be seen.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        permissionMonitor.setActive(window.isVisible && window.occlusionState.contains(.visible))
    }
}

// MARK: - Form


// MARK: - Shortcut Recorder

/// A view that records a custom keyboard shortcut by capturing key down events.
private struct ShortcutRecorder: View {
    @Binding var binding: HotKeyBinding
    var onChange: (HotKeyBinding) -> Void = { _ in }
    var onReset: () -> Void = {}

    @State private var isRecording = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // The recorder button: click once to start recording, click again to cancel.
                Button(action: {
                    if isRecording {
                        isRecording = false
                        errorMessage = nil
                    } else {
                        isRecording = true
                    }
                }) {
                    HStack(spacing: 8) {
                        if isRecording {
                            Text("Press a key…")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                                .frame(minWidth: 140, alignment: .leading)
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text(binding.displayName)
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary)
                                .frame(minWidth: 140, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                                )
                        }
                    }
                }
                .buttonStyle(.plain)

                // Cancel button (visible only while recording)
                if isRecording {
                    Button("Cancel", action: {
                        isRecording = false
                        errorMessage = nil
                    })
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction) // Escape
                    .transition(.opacity.combined(with: .scale))
                }

                // Reset button
                Button("Reset to Default", action: {
                    isRecording = false
                    binding = .default
                    onChange(binding)
                    onReset()
                })
                .controlSize(.small)
                .disabled(isRecording)

                if let error = errorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .transition(.opacity)
                }
            }

            Text("Click the shortcut area, then press your desired key combination. A regular key needs at least one modifier (⌘, ⌥, ⌃, ⇧), or press a single modifier key on its own, like Right ⌥. Press Escape to cancel.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(
            ShortcutRecorderHost(isRecording: $isRecording, onKeyEvent: handleKeyEvent)
                .frame(width: 0, height: 0)
        )
        .animation(.easeInOut(duration: 0.15), value: isRecording)
        .animation(.easeInOut(duration: 0.15), value: errorMessage)
        // Ensure recording stops if the view disappears (Settings window closed, tab changed, etc.)
        .onDisappear {
            if isRecording {
                isRecording = false
                errorMessage = nil
            }
        }
    }

    private func handleKeyEvent(_ event: NSEvent) {
        guard isRecording else { return }

        // Modifier keys (like Right Option alone) arrive as flags-changed, not key-down.
        // Releases and presses with other modifiers held are ignored while recording.
        if event.type == .flagsChanged {
            if let newBinding = HotKeyBinding.fromFlagsChangedEvent(event) {
                binding = newBinding
                onChange(binding)
                isRecording = false
                errorMessage = nil
            }
            return
        }

        if event.keyCode == 53 { // Escape
            isRecording = false
            errorMessage = nil
            return
        }

        if let newBinding = HotKeyBinding.fromKeyEvent(event) {
            if let error = newBinding.validate() {
                errorMessage = error
                // Keep recording to let user try again
            } else {
                binding = newBinding
                onChange(binding)
                isRecording = false
                errorMessage = nil
            }
        } else {
            errorMessage = "Invalid shortcut. A regular key needs a modifier (⌘, ⌥, ⌃, ⇧), or press a single modifier key on its own, like Right ⌥."
        }
    }
}

/// Invisible view that captures key events with a local event monitor while recording.
/// This is more reliable than trying to become first responder from inside a Form background.
private struct ShortcutRecorderHost: NSViewRepresentable {
    @Binding var isRecording: Bool
    let onKeyEvent: (NSEvent) -> Void

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onKeyEvent = onKeyEvent
        if isRecording {
            context.coordinator.startMonitoring()
        } else {
            context.coordinator.stopMonitoring()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var onKeyEvent: ((NSEvent) -> Void)?
        var monitor: Any?

        func startMonitoring() {
            stopMonitoring()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                guard let self, let onKeyEvent = self.onKeyEvent else { return event }
                onKeyEvent(event)
                return nil
            }
        }

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            stopMonitoring()
        }
    }
}



private struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: UIPermissionMonitor
    @ObservedObject var claude: UIClaudeStatusModel
    @ObservedObject private var keys = APIKeyStore.shared
    @StateObject private var providerState = UIProviderSetupState()
    /// Closes the window (Done button, Esc).
    var onDone: () -> Void = {}

    private static let efforts = ["low", "medium", "high"]
    private static let screenshotWidths = [1024, 1280, 1568]
    private static let languages: [(id: String, name: String)] = [
        ("", "System"), ("en-US", "English (US)"), ("en-GB", "English (UK)"), ("es-ES", "Spanish"),
        ("fr-FR", "French"), ("de-DE", "German"), ("it-IT", "Italian"), ("pt-BR", "Portuguese (Brazil)"),
        ("ja-JP", "Japanese"), ("ko-KR", "Korean"), ("zh-CN", "Chinese (Simplified)"), ("hi-IN", "Hindi"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            form
            Divider()
            HStack {
                Text("Changes are saved as you make them.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.cancelAction) // Esc also closes
                    .controlSize(.large)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 460, minHeight: 420)
        .background { UIWindowGlassBackground() }
    }

    private var form: some View {
        Form {
            providerSection
            if settings.apiPreset == nil { claudeSection }
            behaviorSection
            voiceSection
            Section("Shortcut") {
                ShortcutRecorder(
                    binding: $settings.hotKey,
                    onChange: { newBinding in
                        settings.hotKey = newBinding
                    }
                )
            }
            customInstructionsSection
            permissionsSection
        }
        .formStyle(.grouped)
        // Let the glass window background show through instead of the form's own fill.
        .scrollContentBackground(.hidden)
        .onAppear(perform: resetProviderState)
        .onChange(of: settings.providerID) { _, _ in resetProviderState() }
    }

    /// Provider picker (Claude Code first, then every API preset) and the chosen provider's setup.
    private var providerSection: some View {
        Section {
            Picker("Provider", selection: Binding(get: { settings.providerID },
                                                  set: { settings.selectProvider($0) })) {
                Text("Claude Code (subscription)").tag(AppSettings.claudeProviderID)
                Divider()
                ForEach(ModelPreset.all) { Text($0.title).tag($0.id) }
            }
            if let preset = settings.apiPreset {
                UIProviderSetup(preset: preset, settings: settings, keys: keys, state: providerState)
            } else {
                Picker("Model", selection: $settings.model) {
                    ForEach(claudeChoices) { Text($0.menuTitle).tag($0.id) }
                }
                Picker("Effort", selection: $settings.effort) {
                    ForEach(efforts, id: \.self) { Text($0.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        } header: {
            Text("AI provider")
        } footer: {
            Text(settings.apiPreset.map { settings.privacyNote(for: $0) }
                 ?? "Uses the Claude Code CLI with your Claude subscription. What Freefall sees on screen is sent to Anthropic; password fields never are.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func resetProviderState() {
        if let preset = settings.apiPreset, providerState.presetID != preset.id {
            providerState.reset(for: preset, settings: settings)
        }
    }

    private var behaviorSection: some View {
        Section("Behavior") {
            Picker("Mouse speed", selection: $settings.mouseSpeed) {
                ForEach(MouseSpeed.allCases) { Text($0.displayName).tag($0) }
            }
            Picker("Screenshots", selection: $settings.screenshotPolicy) {
                Text("Auto").tag(ScreenshotPolicy.auto)
                Text("Always").tag(ScreenshotPolicy.always)
                Text("Never").tag(ScreenshotPolicy.never)
            }
            .pickerStyle(.segmented)
            Picker("Screenshot width", selection: $settings.screenshotWidth) {
                ForEach(screenshotWidths, id: \.self) { Text("\($0) px").tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Glass level", selection: $settings.glassLevel) {
                ForEach(GlassLevel.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            Stepper(value: $settings.maxStepsPerTask, in: 5...200, step: 5) {
                LabeledContent("Max steps per task", value: "\(settings.maxStepsPerTask)")
            }
            Toggle("Pause when I use the mouse or keyboard", isOn: $settings.pauseOnUserInput)
            Toggle("Run simple requests instantly (“open Safari”, “new tab”, “scroll down”)", isOn: $settings.instantCommands)
            Toggle("Keep drawings after a task", isOn: $settings.keepAnnotations)
            LabeledContent("Textless orb scale") {
                HStack(spacing: 10) {
                    Slider(value: $settings.textlessOrbScale, in: 0.5...2.0, step: 0.1)
                        .frame(maxWidth: 200)
                    Text(String(format: "%.1fx", settings.textlessOrbScale))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    private var voiceSection: some View {
        Section("Voice") {
            Picker("Language", selection: $settings.voiceLocale) {
                ForEach(languages, id: \.id) { Text($0.name).tag($0.id) }
            }
            LabeledContent("Send after a pause of") {
                HStack(spacing: 10) {
                    Slider(value: $settings.voiceCommitPause, in: 0.4...1.5, step: 0.05)
                        .frame(maxWidth: 200)
                    Text(String(format: "%.2f s", settings.voiceCommitPause))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
            }
            Toggle("Speak replies", isOn: $settings.speakReplies)
        }
    }

    private var customInstructionsSection: some View {
        Section {
            TextEditor(text: $settings.customInstructions)
                .font(.system(size: 13))
                .frame(minHeight: 90)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if settings.customInstructions.isEmpty {
                        Text("e.g. Prefer keyboard shortcuts. My browser is Safari.")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        } header: {
            Text("Custom instructions")
        } footer: {
            Text("Added to every task.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var claudeSection: some View {
        Section("Claude Code CLI") {
            UIClaudeStatusRows(claude: claude)
            TextField("CLI path", text: $settings.claudePath, prompt: Text("Auto-detect"))
                .font(.system(size: 12, design: .monospaced))
                .onSubmit { claude.recheck() }
            VStack(alignment: .leading, spacing: 6) {
                Text("Freefall uses the Claude Code you already use in Terminal, with your subscription. If it isn't signed in, run claude in Terminal once and sign in.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                UICommandSnippet(command: "claude")
            }
        }
    }

    private var permissionsSection: some View {
        Section("Permissions") {
            ForEach(PermissionKind.allCases) { kind in
                UIPermissionRow(
                    title: kind.displayName,
                    detail: kind.purpose,
                    state: permissions.state(kind),
                    isRequesting: permissions.requesting.contains(kind),
                    onGrant: { permissions.request(kind) },
                    onOpenSettings: { permissions.openSystemSettings(kind) })
            }
        }
    }

    private var claudeChoices: [ModelChoice] {
        ModelChoice.claude.contains { $0.id == settings.model } ? ModelChoice.claude : ModelChoice.claude + [ModelChoice.named(settings.model)]
    }

    private var efforts: [String] {
        Self.efforts.contains(settings.effort) ? Self.efforts : Self.efforts + [settings.effort]
    }

    private var screenshotWidths: [Int] {
        Self.screenshotWidths.contains(settings.screenshotWidth) ? Self.screenshotWidths : Self.screenshotWidths + [settings.screenshotWidth]
    }

    private var languages: [(id: String, name: String)] {
        Self.languages.contains { $0.id == settings.voiceLocale }
            ? Self.languages
            : Self.languages + [(settings.voiceLocale, Locale.current.localizedString(forIdentifier: settings.voiceLocale) ?? settings.voiceLocale)]
    }
}

/// Path, version and sign-in state of the local Claude Code CLI, with a Re-check button.
struct UIClaudeStatusRows: View {
    @ObservedObject var claude: UIClaudeStatusModel

    var body: some View {
        LabeledContent("Status") {
            HStack(spacing: 8) {
                if claude.isChecking {
                    ProgressView().controlSize(.small)
                }
                Text(summary).foregroundStyle(claude.isReady ? .primary : .secondary)
                Button("Re-check") { claude.recheck() }
                    .disabled(claude.isChecking)
            }
        }
        if let status = claude.status {
            LabeledContent("Path") {
                Text(status.cliPath ?? "Not found")
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let version = status.version {
                LabeledContent("Version", value: version)
            }
            if let detail = status.detail, !detail.isEmpty, !claude.isReady {
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var summary: String {
        guard let status = claude.status else { return claude.isChecking ? "Checking…" : "Not checked" }
        guard status.isInstalled else { return "Not installed" }
        guard status.loggedIn else { return "Not signed in" }
        if let method = status.authMethod, !method.isEmpty, method != "none" {
            return "Signed in (\(method))"
        }
        return "Signed in"
    }
}
