import AppKit
import Combine
import SwiftUI
import FreefallCore

/// The floating command bar: a non-activating panel that takes typing without making
/// Freefall the active app, so the user's frontmost app stays frontmost. Also the agent
/// loop's `AgentUI`.
@MainActor
final class CommandPanelController: PanelPresenting {
    weak var delegate: PanelDelegate?

    private let model: CommandPanelModel
    private let meter = CommandPanelVoiceMeter()
    private let orbState = OrbState()
    private let panel: CommandPanelWindow
    private let settings: AppSettings
    private let snapGuides = OrbSnapGuideOverlay()
    private var subscriptions: Set<AnyCancellable> = []
    private var glassHostView: NSView?
    private var isDraggingOrb = false
    private var orbDragStartMouse: NSPoint = .zero
    private var orbDragStartOrigin: NSPoint = .zero

    /// Content height reported by SwiftUI; the panel's top edge stays put as it changes.
    private var contentHeight: CGFloat = CommandPanelView.rowHeight
    /// The width the panel should have: full width in normal mode, 264pt canvas in textless mode.
    private var panelWidth: CGFloat {
        model.isTextless ? self.textlessPanelSize : CommandPanelView.width
    }
    private var resizeScheduled = false
    /// Top-left (Cocoa) of the panel after the user dragged it; reused for this session.
    private var draggedTopLeft: NSPoint?
    private var lastAppliedFrame: NSRect = .zero
    private var isApplyingFrame = false

    private var confirmContinuation: CheckedContinuation<Bool, Never>?
    private var confirmToken: UUID?
    private var wasKeyBeforeConfirm = false
    private var confirmShownUptime: TimeInterval = 0
    private var lastEscapeUptime: TimeInterval = 0
    /// Ends the click-through that lets the agent's clicks reach the app under the panel.
    private var clickThroughTask: Task<Void, Never>?
    /// A fading panel is already hidden for shortcut-toggle purposes.
    private var hideInProgress = false
    private var hideGeneration: UInt64 = 0
    private var textlessTransitionGeneration: UInt64 = 0
    private var idleHideTask: Task<Void, Never>?
    /// The programmatic resign in `resignKeyFocus` must not read as "user switched away".
    private var suppressResignHideUntil: TimeInterval = 0
    private var pointerIsDown = false
    private var lastIdleReset: TimeInterval = 0

    private static let topInset: CGFloat = 10
    private static let doubleEscapeInterval: TimeInterval = 1
    /// Panel size in textless mode: the orb canvas scaled by the user's orb scale slider.
    private var textlessPanelSize: CGFloat { OrbView.baseCanvasSize * settings.textlessOrbScale }
    /// A Return this soon after the confirm card appears was already on its way: it doesn't approve.
    private static let confirmReturnDelay: TimeInterval = 0.4
    /// How long the panel stays click-through after the agent's pointer arrives under it.
    private static let clickThroughSlack: TimeInterval = 0.6
    /// How long the panel stays up untouched before it fades away on its own.
    private static let idleHideDelay: TimeInterval = 3
    private static let hideFadeDuration: TimeInterval = 0.18
    /// Mouse moves over the panel only restart the idle timer at most this often.
    private static let idleResetThrottle: TimeInterval = 0.8

    init(settings: AppSettings) {
        self.settings = settings
        model = CommandPanelModel(modelID: settings.model)
        model.isTextless = settings.textless
        contentHeight = model.isTextless ? OrbView.baseCanvasSize * settings.textlessOrbScale : CommandPanelView.rowHeight
        panel = CommandPanelWindow(
            contentRect: NSRect(x: 0, y: 0, width: CommandPanelView.width, height: CommandPanelView.rowHeight),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true)
        configurePanel()
        wireModel()
        observeGlassLevel()

        settings.$model
            .removeDuplicates()
            .sink { [weak self] id in self?.model.modelID = id }
            .store(in: &subscriptions)

        settings.$textless
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] value in self?.textlessModeChanged(value) }
            .store(in: &subscriptions)

        // When the user changes the textless orb scale slider, re-render the panel so the
        // orb resizes immediately. Only matters in textless mode; in bar mode the orb isn't shown.
        settings.$textlessOrbScale
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self, self.model.isTextless else { return }
                self.contentHeight = self.textlessPanelSize
                self.configurePanelContent()
                self.applyFrame(self.initialFrame())
            }
            .store(in: &subscriptions)

        // The model menu lists the providers that are usable: rebuild it when the model, a key or a
        // base URL changes. @Published fires before the value is stored, so read it on the next tick.
        model.modelSections = settings.modelMenuSections(keys: APIKeyStore.shared)
        Publishers.MergeMany(
            settings.$model.map { _ in () }.eraseToAnyPublisher(),
            settings.$providerBaseURLs.map { _ in () }.eraseToAnyPublisher(),
            APIKeyStore.shared.$revision.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self, weak settings] in
            guard let self, let settings else { return }
            let sections = settings.modelMenuSections(keys: APIKeyStore.shared)
            if self.model.modelSections != sections { self.model.modelSections = sections }
        }
        .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: panel)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.panelDidMove() }
            }
            .store(in: &subscriptions)

        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.publisher(for: name, object: panel)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, self.model.panelIsKey != self.panel.isKeyWindow else { return }
                        self.model.panelIsKey = self.panel.isKeyWindow
                        if self.panel.isKeyWindow {
                            self.noteUserInteraction()
                        } else {
                            self.panelResignedKey()
                        }
                    }
                }
                .store(in: &subscriptions)
        }

        // Any window becoming key (not just our panel) means the user switched focus.
        // If it's not our panel, treat it as switching away (same-app window switch).
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let window = note.object as? NSWindow,
                          window !== self.panel else { return }
                    self.userSwitchedAway()
                }
            }
            .store(in: &subscriptions)

        // Switching to another app while the panel sits idle ends it right away, like Spotlight.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self,
                          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                          app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
                    self.userSwitchedAway()
                }
            }
            .store(in: &subscriptions)

        // Typing into the field is use, so it holds the panel open.
        model.$input
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.noteUserInteraction() }
            }
            .store(in: &subscriptions)

        // An open model menu is the user choosing, not leaving: hold the panel until it closes.
        NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.cancelIdleTimer() }
            }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshIdleTimer() }
            }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: UIAgentPointer.willMoveNotification)
            .sink { [weak self] note in
                guard let move = UIAgentPointer.move(from: note) else { return }
                MainActor.assumeIsolated { self?.agentPointerWillMove(to: move.point, duration: move.duration) }
            }
            .store(in: &subscriptions)

        UIActivation.startTracking()
    }

    private func configurePanel() {
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.worksWhenModal = true
        panel.appearance = NSAppearance(named: .darkAqua)

        configurePanelContent()

        panel.onEscape = { [weak self] in self?.handleEscape() }
        panel.onReturn = { [weak self] in self?.handleReturn() }
        panel.onUserInteraction = { [weak self] in self?.noteUserInteraction() }
        panel.onPointerDown = { [weak self] down in self?.pointerDownChanged(down) }
        panel.onOrbRightClick = { [weak self] event in self?.presentOrbContextMenu(with: event) }
        panel.onOrbDragEvent = { [weak self] event in self?.handleOrbDragEvent(event) ?? false }
    }

    private func configurePanelContent() {
        let isTextless = model.isTextless
        panel.isTextlessMode = isTextless
        // In textless mode, custom orb drag handles free dragging + Shift magnetic snapping.
        panel.isMovableByWindowBackground = !isTextless
        // In textless mode the orb draws its own matched exterior shadow inside a 264x264pt
        // transparent canvas; AppKit's window shadow must be disabled or it traces a hard ring.
        panel.hasShadow = !isTextless

        // In textless mode the panel is just the orb: no Liquid Glass backing behind it.
        let usesExternalGlass = UIGlass.isAvailable && !isTextless
        let host = CommandPanelHostingView(rootView: CommandPanelView(
            model: model, meter: meter, orbState: orbState,
            orbScale: settings.textlessOrbScale, usesExternalGlass: usesExternalGlass))
        host.sizingOptions = []
        if usesExternalGlass {
            // Liquid Glass backing (macOS 26+), as Speak's recorder pill: the glass host
            // supplies the tint and rim, and the panel reports an active appearance so the
            // glass does not flatten while the panel is not key.
            if #available(macOS 26.0, *) {
                let glassHost = UIGlass.host(for: host, cornerRadius: CommandPanelView.cornerRadius, glassLevel: settings.glassLevel)
                self.glassHostView = glassHost
                panel.contentView = glassHost
            } else {
                self.glassHostView = nil
                panel.contentView = host
            }
        } else {
            self.glassHostView = nil
            host.autoresizingMask = [.width, .height]
            host.frame = NSRect(x: 0, y: 0, width: panelWidth, height: contentHeight)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = host
        }
    }

    private func textlessModeChanged(_ isTextless: Bool) {
        guard model.isTextless != isTextless else { return }
        textlessTransitionGeneration &+= 1
        let transitionGen = textlessTransitionGeneration
        let wasVisible = panel.isVisible && !hideInProgress
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !wasVisible || reduceMotion {
            model.isTextless = isTextless
            contentHeight = isTextless ? self.textlessPanelSize : CommandPanelView.rowHeight
            draggedTopLeft = nil
            configurePanelContent()
            if wasVisible {
                if isTextless {
                    orbState.orbScale = 1.0
                    orbState.orbOpacity = 1.0
                }
                applyFrame(initialFrame())
            }
            updateOrbState()
            return
        }

        let wasTextless = model.isTextless
        let wasKey = panel.isKeyWindow
        cancelIdleTimer()

        let completeSwap: @MainActor () -> Void = { [weak self] in
            guard let self, self.textlessTransitionGeneration == transitionGen else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
            self.model.isTextless = isTextless
            self.contentHeight = isTextless ? self.textlessPanelSize : CommandPanelView.rowHeight
            self.draggedTopLeft = nil
            self.configurePanelContent()
            self.show()
            if !isTextless && wasKey {
                self.focusInput()
            }
        }

        if wasTextless {
            orbState.isVisible = false
            withAnimation(.easeIn(duration: 0.065)) {
                orbState.orbOpacity = 0.0
                orbState.orbScale = 0.86
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                Task { @MainActor in completeSwap() }
            }
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.hideFadeDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: {
                Task { @MainActor in completeSwap() }
            }
        }
    }

    private func observeGlassLevel() {
        settings.$glassLevel
            .removeDuplicates()
            .sink { [weak self] level in
                MainActor.assumeIsolated { self?.updateGlassLevel(level) }
            }
            .store(in: &subscriptions)
    }

    private func updateGlassLevel(_ level: GlassLevel) {
        if #available(macOS 26.0, *) {
            guard let glassHost = glassHostView as? UIGlassHostView else { return }
            glassHost.glassView.tintColor = level.tintColor
        }
    }

    private func wireModel() {
        model.onReturn = { [weak self] in self?.handleReturn() }
        model.onEscape = { [weak self] in self?.handleEscape() }
        model.onStop = { [weak self] in self?.delegate?.panelRequestedStop() }
        model.onToggleVoice = { [weak self] in self?.delegate?.panelToggledVoice() }
        model.onToggleTextless = { [weak self] in self?.settings.textless.toggle() }
        model.onNewConversation = { [weak self] in self?.delegate?.panelRequestedNewConversation() }
        model.onSettings = { [weak self] in self?.delegate?.panelRequestedSettings() }
        model.onRetry = { [weak self] in
            guard let self, let instruction = self.model.retryInstruction else { return }
            self.delegate?.panelSubmitted(instruction)
            self.resignKeyFocus()
        }
        model.onSelectModel = { [weak self] id in
            self?.model.modelID = id
            self?.delegate?.panelSelectedModel(id)
        }
        model.onConfirm = { [weak self] approved in self?.resolveConfirmation(approved) }
        model.onContentHeightChange = { [weak self] height in self?.contentHeightChanged(height) }
    }

    // MARK: - PanelPresenting

    var isVisible: Bool { panel.isVisible && !hideInProgress }

    func show() {
        cancelPendingHide()
        guard !panel.isVisible else {
            noteUserInteraction()
            return
        }
        applyFrame(initialFrame())
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if model.isTextless {
            panel.alphaValue = 1
            orbState.orbScale = animate ? 0.92 : 1.0
            orbState.orbOpacity = animate ? 0.0 : 1.0
            panel.orderFrontRegardless()
            panel.contentView?.layoutSubtreeIfNeeded()
            updateOrbState()
            if animate {
                // Run on the next tick so SwiftUI commits the initial (0.92, 0.0) state first,
                // even right after replacing the hosting view during a textless toggle.
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.model.isTextless, self.panel.isVisible, !self.hideInProgress else { return }
                        // Matches Apple's 60 FPS Siri animate-in: 60ms pop-in + 280ms 0.92 -> 1.00 bloom.
                        withAnimation(.easeOut(duration: 0.06)) {
                            self.orbState.orbOpacity = 1.0
                        }
                        withAnimation(.easeOut(duration: 0.28)) {
                            self.orbState.orbScale = 1.0
                        }
                    }
                }
            }
        } else {
            panel.alphaValue = animate ? 0 : 1
            panel.orderFrontRegardless()
            if animate {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1
                }
            }
        }
        noteUserInteraction()
    }

    func hide() {
        resolveConfirmation(false, restoreFocus: false)
        hideAnimated()
    }

    /// Stops a fade in progress and puts the panel back at full opacity.
    /// Must run before any visibility guard: a panel mid-fade is still visible.
    private func cancelPendingHide() {
        guard hideInProgress else { return }
        hideGeneration &+= 1
        hideInProgress = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.alphaValue = 1
        if model.isTextless {
            orbState.orbOpacity = 1.0
            orbState.orbScale = 1.0
            updateOrbState()
        }
    }

    /// Fades the panel out, then orders it out unless a later show superseded this hide.
    private func hideAnimated() {
        cancelIdleTimer()
        textlessTransitionGeneration &+= 1
        isDraggingOrb = false
        snapGuides.hide()
        guard panel.isVisible, !hideInProgress else { return }
        hideInProgress = true
        hideGeneration &+= 1
        let generation = hideGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            finishHide(generation: generation)
            return
        }
        if model.isTextless {
            orbState.isVisible = false
            // Matches Apple's 60 FPS Siri animate-out: ~65ms dissolve with 1.00 -> 0.86 shrink.
            withAnimation(.easeIn(duration: 0.065)) {
                orbState.orbOpacity = 0.0
                orbState.orbScale = 0.86
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                Task { @MainActor in self?.finishHide(generation: generation) }
            }
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.hideFadeDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in self?.finishHide(generation: generation) }
            }
        }
    }

    private func finishHide(generation: UInt64) {
        guard generation == hideGeneration, hideInProgress else {
            // An old fade may complete after a newer press showed the panel.
            if !hideInProgress && panel.isVisible { panel.alphaValue = 1 }
            return
        }
        hideInProgress = false
        orbState.isVisible = false
        panel.orderOut(nil)
        delegate?.panelDidHide()
        panel.alphaValue = 1
    }

    // MARK: - On-demand dismissal

    /// The panel only auto-dismisses when nothing needs it: no agent work, no pending
    /// confirmation, no listening session, and no pointer held down on it.
    private var shouldAutoHide: Bool {
        panel.isVisible && !pointerIsDown && !model.phase.isBusy
            && confirmContinuation == nil && model.confirmation == nil && !model.isListening
    }

    /// (Re)starts the 3-second countdown, or cancels it if the panel should stay.
    private func refreshIdleTimer() {
        cancelIdleTimer()
        guard shouldAutoHide else { return }
        idleHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.idleHideDelay))
            guard let self, !Task.isCancelled else { return }
            self.idleHideTask = nil
            if self.shouldAutoHide {
                self.hideAnimated()
            } else {
                self.refreshIdleTimer()
            }
        }
    }

    private func cancelIdleTimer() {
        idleHideTask?.cancel()
        idleHideTask = nil
    }

    /// Any real use (typing, clicking, moving over the panel) restarts the countdown.
    private func noteUserInteraction() {
        // The shortcut's key release can arrive here just after it requested a hide.
        // Only an explicit show should reverse a hide already in progress.
        guard !hideInProgress else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastIdleReset >= Self.idleResetThrottle else { return }
        lastIdleReset = now
        refreshIdleTimer()
    }

    private func pointerDownChanged(_ down: Bool) {
        pointerIsDown = down
        if down {
            noteUserInteraction()
        } else {
            lastIdleReset = 0
            refreshIdleTimer()
        }
    }

    /// Losing keyboard focus usually means the user went back to their app: close at once,
    /// unless we resigned programmatically to hand the keyboard to the agent.
    private func panelResignedKey() {
        guard ProcessInfo.processInfo.systemUptime >= suppressResignHideUntil else { return }
        userSwitchedAway()
    }

    private func userSwitchedAway() {
        guard shouldAutoHide else { return }
        hideAnimated()
    }

    /// Hides the panel if it has keyboard focus; otherwise shows it (if needed) and focuses it.
    func toggle() {
        if panel.isVisible && panel.isKeyWindow { hide() } else { focusInput() }
    }

    func focusInput() {
        show()
        // makeKeyAndOrderFront on a non-activating panel takes keyboard focus without activating Freefall.
        panel.makeKeyAndOrderFront(nil)
        // The SwiftUI text field is created on first layout; force it, and retry once if still absent.
        panel.contentView?.layoutSubtreeIfNeeded()
        if !focusField() {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { _ = self?.focusField() }
            }
        }
    }

    /// Puts the caret at the end of the text field. Returns false if the field doesn't exist yet.
    @discardableResult
    private func focusField() -> Bool {
        guard let field = model.textField, panel.isVisible else { return false }
        if panel.firstResponder !== field.currentEditor() {
            panel.makeFirstResponder(field)
        }
        if let editor = field.currentEditor() {
            editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
        return true
    }

    /// Gives keyboard focus back to the frontmost app without hiding the panel, before the agent
    /// acts there: synthetic keystrokes go to whichever window is key. Also hands activation back
    /// if Freefall itself is active (after Settings, onboarding or launch).
    func resignKeyFocus() {
        suppressResignHideUntil = ProcessInfo.processInfo.systemUptime + 0.5
        if panel.isKeyWindow, panel.isVisible {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        UIActivation.yieldToPreviousApp()
    }

    func setListening(_ listening: Bool) {
        if model.isListening != listening { model.isListening = listening }
        if !listening {
            meter.reset()
            orbState.audioPowerLevel = -62.0
            orbState.voiceLevel = 0.0
        }
        updateOrbState()
        refreshIdleTimer()
    }

    func setVoiceLevel(_ level: Float) {
        guard model.isListening else { return }
        meter.update(level)
        // Perceptually lift normal speech (0.25...0.60) so both the wave amplitude (-62...-4 dB)
        // and the orb's spring-smoothed voice scale visibly react as you talk.
        let clamped = min(max(level, 0), 1)
        let boosted = pow(clamped, 0.72)
        orbState.voiceLevel = boosted
        orbState.audioPowerLevel = min(max(-62.0 + boosted * 58.0, -65.0), -4.0)
        updateOrbState()
        refreshIdleTimer()
    }

    /// Recomputes the orb personality from the current listening state and agent phase.
    /// Only animating when Textless mode is on and the panel is visible.
    private func updateOrbState() {
        let listening = model.isListening
        let phase = model.phase
        let personality: Int
        switch phase {
        case .thinking, .acting, .confirming:
            // Keep smooth thinking fluid dots across the whole agent run without flickering
            // back and forth between wave and dots on each tool step.
            personality = 1
        case .idle, .starting, .paused:
            personality = listening ? 0 : 3
        case .error:
            personality = 3
        }
        if orbState.personality != personality { orbState.personality = personality }
        let shouldAnimate = model.isTextless && panel.isVisible && !hideInProgress
        if orbState.isVisible != shouldAnimate { orbState.isVisible = shouldAnimate }
    }

    func setLiveTranscript(_ text: String?) {
        let value = text.flatMap { $0.isEmpty ? nil : $0 }
        if model.liveTranscript != value { model.liveTranscript = value }
    }

    func setModel(_ modelID: String) {
        if model.modelID != modelID { model.modelID = modelID }
    }

    func setSetupHint(_ text: String?) {
        let value = text.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        if model.setupHint != value { model.setupHint = value }
    }

    // MARK: - AgentUI

    func agentPhaseChanged(_ phase: AgentPhase) {
        if case .error = phase, model.phase != phase {
            // The agent reports the error message just before switching to `.error`: that message ended the task.
            model.taskErrorID = model.messages.last.flatMap { $0.role == .error ? $0.id : nil }
        }
        if model.phase != phase { model.phase = phase }
        if !phase.isBusy && model.activity != nil { model.activity = nil }
        updateOrbState()
        refreshIdleTimer()
    }

    func agentActivity(_ text: String?) {
        if model.activity != text { model.activity = text }
    }

    func agentSaid(_ text: String) {
        model.append(.agent, text)
    }

    func agentError(_ text: String) {
        model.append(.error, text)
    }

    func agentConfirm(_ question: String) async -> Bool {
        // A newer confirmation supersedes (declines) any pending one and inherits its focus state.
        let wasKey = confirmContinuation != nil ? wasKeyBeforeConfirm : (panel.isVisible && panel.isKeyWindow)
        resolveConfirmation(false, restoreFocus: false)
        let token = UUID()
        confirmToken = token
        wasKeyBeforeConfirm = wasKey
        confirmShownUptime = ProcessInfo.processInfo.systemUptime
        model.confirmation = question
        // Never grab the keyboard to ask: keys the user meant for another app (a Return included)
        // would land on the card. It is answered with a click, or Return / Escape once the user
        // has focused the panel themselves.
        if wasKey { focusInput() } else { show() }
        cancelIdleTimer()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                confirmContinuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.confirmToken == token else { return }
                self.resolveConfirmation(false)
            }
        }
    }

    func agentMetrics(_ metrics: TurnMetrics) {
        model.metrics = metrics
    }

    func agentTaskStarted(_ instruction: String) {
        model.resetConversation(instruction: instruction)
        model.activity = nil
        model.metrics = nil
        // Typed or spoken, the task acts in the user's app: the keyboard must not stay in the panel.
        resignKeyFocus()
        cancelIdleTimer()
    }

    // MARK: - Keys

    private func handleReturn() {
        let text = model.input.trimmingCharacters(in: .whitespacesAndNewlines)
        if confirmContinuation != nil {
            guard text.isEmpty else {
                // Typed words answer the card as a steer, never as a yes: decline it, then send them.
                model.input = ""
                resolveConfirmation(false, restoreFocus: false)
                delegate?.panelSubmitted(text)
                resignKeyFocus()
                return
            }
            // Only an empty field approves (whitespace is just cleared), and not with a Return
            // that was already on its way when the card appeared.
            guard model.input.isEmpty else {
                model.input = ""
                return
            }
            guard ProcessInfo.processInfo.systemUptime - confirmShownUptime >= Self.confirmReturnDelay else { return }
            resolveConfirmation(true)
            return
        }
        guard !text.isEmpty else { return }
        model.input = ""
        delegate?.panelSubmitted(text)
        // The agent acts in the user's app next (a steer included): hand the keyboard back.
        resignKeyFocus()
    }

    /// Escape declines a pending confirmation, otherwise clears the field; two presses within
    /// 1 s stop a busy agent; on an empty field with nothing running it hides the panel.
    private func handleEscape() {
        if confirmContinuation != nil {
            resolveConfirmation(false)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let isDouble = now - lastEscapeUptime < Self.doubleEscapeInterval
        lastEscapeUptime = now
        if isDouble && model.phase.isBusy {
            lastEscapeUptime = 0
            delegate?.panelRequestedStop()
            return
        }
        if !model.input.isEmpty {
            model.input = ""
        } else if !model.phase.isBusy {
            hide()
        }
    }

    /// Resumes the pending `agentConfirm`. With `restoreFocus`, hands the keyboard back to the
    /// frontmost app after an approval (the agent acts there next), or after a decline if the
    /// panel only became key to answer.
    private func resolveConfirmation(_ approved: Bool, restoreFocus: Bool = true) {
        guard let continuation = confirmContinuation else { return }
        confirmContinuation = nil
        confirmToken = nil
        model.confirmation = nil
        continuation.resume(returning: approved)
        if restoreFocus && (approved || !wasKeyBeforeConfirm) { resignKeyFocus() }
        refreshIdleTimer()
    }

    // MARK: - Agent pointer

    /// The agent's pointer is heading for `point` (Quartz). Screenshots and the element list leave
    /// the panel out, so a target under it is fair game: let clicks fall through to the app below
    /// until shortly after the pointer gets there.
    private func agentPointerWillMove(to point: CGPoint, duration: TimeInterval) {
        guard panel.isVisible,
              ScreenGeometry.quartzRect(fromCocoa: panel.frame).insetBy(dx: -4, dy: -4).contains(point) else { return }
        panel.ignoresMouseEvents = true
        clickThroughTask?.cancel()
        let hold = max(0, duration) + Self.clickThroughSlack
        clickThroughTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(hold)) } catch { return }
            guard let self else { return }
            self.clickThroughTask = nil
            self.panel.ignoresMouseEvents = false
        }
    }

    /// Debug (`--panel-snapshot`): renders the panel's content to a PNG and describes its geometry.
    func debugSnapshot(to url: URL) -> String {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "no content view" }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        return "window \(panel.frame) contentHeight \(contentHeight) view \(view.bounds)"
    }

    // MARK: - Geometry

    private func contentHeightChanged(_ height: CGFloat) {
        guard !model.isTextless else { return }
        let rounded = max(CommandPanelView.rowHeight, ceil(height))
        guard abs(rounded - contentHeight) > 0.5 else { return }
        contentHeight = rounded
        // Resize after the current SwiftUI layout pass rather than inside it.
        guard !resizeScheduled else { return }
        resizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.resizeScheduled = false
                self.resizeKeepingTop()
            }
        }
    }

    private func resizeKeepingTop() {
        let frame = panel.frame
        guard abs(frame.height - contentHeight) > 0.5 else { return }
        applyFrame(NSRect(x: frame.minX, y: frame.maxY - contentHeight, width: panelWidth, height: contentHeight))
    }

    /// The dragged position if it is still on a screen, else top center of the screen with the mouse.
    private func initialFrame() -> NSRect {
        let size = NSSize(width: panelWidth, height: contentHeight)
        if model.isTextless {
            if let savedCenter = settings.textlessOrbCenter,
               NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -40, dy: -40).contains(savedCenter) }) {
                return NSRect(
                    x: (savedCenter.x - size.width / 2).rounded(),
                    y: (savedCenter.y - size.height / 2).rounded(),
                    width: size.width,
                    height: size.height
                )
            }
        } else if let topLeft = draggedTopLeft,
                  NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: topLeft.x + 40, y: topLeft.y - 10)) }) {
            return NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return NSRect(origin: .zero, size: size) }
        let visible = screen.visibleFrame
        // In textless mode the 264x264 canvas has 80pt of transparent shadow padding above the
        // 104pt orb, so tuck the top padding upward toward the menu bar without exceeding screen top.
        let top = model.isTextless
            ? min(screen.frame.maxY, visible.maxY + OrbView.shadowPadding - 32)
            : (visible.maxY - Self.topInset)
        return NSRect(x: (visible.midX - size.width / 2).rounded(), y: top - size.height, width: size.width, height: size.height)
    }

    // MARK: - Textless Orb Drag, Shift-Snap & Context Menu

    private func isPointInsideOrb(_ pointInWindow: NSPoint) -> Bool {
        let dx = pointInWindow.x - panel.frame.width / 2
        let dy = pointInWindow.y - panel.frame.height / 2
        return hypot(dx, dy) <= (OrbView.baseDiameter * settings.textlessOrbScale / 2 + 8)
    }

    private func handleOrbDragEvent(_ event: NSEvent) -> Bool {
        guard model.isTextless else { return false }
        switch event.type {
        case .leftMouseDown:
            guard isPointInsideOrb(event.locationInWindow) else { return false }
            isDraggingOrb = true
            orbDragStartMouse = NSEvent.mouseLocation
            orbDragStartOrigin = panel.frame.origin
            pointerDownChanged(true)
            return true
        case .leftMouseDragged:
            guard isDraggingOrb else { return false }
            updateOrbDragPosition(shiftHeld: event.modifierFlags.contains(.shift))
            return true
        case .flagsChanged:
            guard isDraggingOrb else { return false }
            updateOrbDragPosition(shiftHeld: event.modifierFlags.contains(.shift))
            return false
        case .leftMouseUp:
            guard isDraggingOrb else { return false }
            isDraggingOrb = false
            snapGuides.hide()
            settings.textlessOrbCenter = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            pointerDownChanged(false)
            return true
        default:
            return false
        }
    }

    private func updateOrbDragPosition(shiftHeld: Bool) {
        let mouse = NSEvent.mouseLocation
        let rawOrigin = NSPoint(
            x: orbDragStartOrigin.x + (mouse.x - orbDragStartMouse.x),
            y: orbDragStartOrigin.y + (mouse.y - orbDragStartMouse.y)
        )
        let half = panel.frame.width / 2
        let rawCenter = CGPoint(x: rawOrigin.x + half, y: rawOrigin.y + half)
        let screen = NSScreen.screens.first { $0.frame.contains(rawCenter) }
            ?? panel.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if shiftHeld, let screen {
            let snap = OrbSnapCalculator.snap(
                center: rawCenter,
                orbRadius: OrbView.baseDiameter * settings.textlessOrbScale / 2,
                in: screen.visibleFrame
            )
            let snappedOrigin = NSPoint(
                x: (snap.center.x - half).rounded(),
                y: (snap.center.y - half).rounded()
            )
            applyFrame(NSRect(origin: snappedOrigin, size: panel.frame.size))
            snapGuides.show(guides: snap.guides, on: screen)
        } else {
            snapGuides.hide()
            applyFrame(NSRect(
                origin: NSPoint(x: rawOrigin.x.rounded(), y: rawOrigin.y.rounded()),
                size: panel.frame.size
            ))
        }
    }

    private func presentOrbContextMenu(with event: NSEvent) {
        guard model.isTextless, isPointInsideOrb(event.locationInWindow),
              let contentView = panel.contentView else { return }

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.showsStateColumn = false
        for (index, section) in model.modelSections.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            menu.addItem(.sectionHeader(title: section.title))
            for choice in section.choices {
                let title = choice.id == model.modelID ? choice.menuTitle + " \u{2713}" : choice.menuTitle
                let item = PanelContextMenuItem(title: title) { [weak self] in
                    self?.model.onSelectModel(choice.id)
                }
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        let textlessTitle = model.isTextless ? "Switch to Normal Mode" : "Switch to Textless Mode"
        menu.addItem(PanelContextMenuItem(title: textlessTitle) { [weak self] in
            self?.model.onToggleTextless()
        })
        menu.addItem(PanelContextMenuItem(title: "New Conversation") { [weak self] in
            self?.model.onNewConversation()
        })
        menu.addItem(PanelContextMenuItem(title: "Settings…") { [weak self] in
            self?.model.onSettings()
        })

        NSMenu.popUpContextMenu(menu, with: event, for: contentView)
    }

    private func applyFrame(_ frame: NSRect) {
        lastAppliedFrame = frame
        isApplyingFrame = true
        panel.setFrame(frame, display: true)
        isApplyingFrame = false
        if panel.hasShadow {
            panel.invalidateShadow()
        }
    }

    /// Remembers user drags (ignoring our own `setFrame` calls, whether reported now or later).
    private func panelDidMove() {
        let frame = panel.frame
        guard panel.isVisible, !isApplyingFrame, !model.isTextless, frame.origin != lastAppliedFrame.origin else { return }
        lastAppliedFrame = frame
        draggedTopLeft = NSPoint(x: frame.minX, y: frame.maxY)
    }
}

private final class PanelContextMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func run() { handler() }
}

/// Buttons (Stop, Continue, Cancel…) act on the first click even while the panel isn't key,
/// which is most of the time while the agent works.
private final class CommandPanelHostingView: NSHostingView<CommandPanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless, non-activating, key-capable panel. Reports an active appearance so its
/// Liquid Glass renders like the Dock's even while another app has the keyboard.
private final class CommandPanelWindow: UIActiveGlassPanel {
    var isTextlessMode = false
    var onEscape: (() -> Void)?
    var onReturn: (() -> Void)?
    var onUserInteraction: (() -> Void)?
    var onPointerDown: ((Bool) -> Void)?
    var onOrbRightClick: ((NSEvent) -> Void)?
    var onOrbDragEvent: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The agent's own keystrokes and clicks never reach the panel (they could otherwise type an
    /// instruction into it, submit it as a steer, stop the task or answer a confirmation).
    override func sendEvent(_ event: NSEvent) {
        if UISyntheticInputFilter.isSynthetic(event) { return }
        if isTextlessMode {
            if event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
                onUserInteraction?()
                onOrbRightClick?(event)
                return
            }
            if [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged].contains(event.type),
               onOrbDragEvent?(event) == true {
                onUserInteraction?()
                return
            }
        }
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            onPointerDown?(true)
            onUserInteraction?()
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            onPointerDown?(false)
            onUserInteraction?()
        case .keyDown, .keyUp, .flagsChanged, .scrollWheel, .mouseMoved, .leftMouseDragged,
             .rightMouseDragged, .otherMouseDragged, .magnify, .rotate, .swipe, .beginGesture, .endGesture:
            onUserInteraction?()
        default:
            break
        }
        super.sendEvent(event)
    }

    /// Escape when the text field isn't first responder (NSPanel would otherwise close).
    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func keyDown(with event: NSEvent) {
        // Return / keypad Enter when the text field isn't first responder.
        if event.keyCode == 36 || event.keyCode == 76 {
            onReturn?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if UISyntheticInputFilter.isSynthetic(event) { return true }
        if super.performKeyEquivalent(with: event) { return true }
        return UIEditingShortcuts.perform(event)
    }
}
