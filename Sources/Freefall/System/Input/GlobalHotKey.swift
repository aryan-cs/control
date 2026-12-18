import AppKit
import Carbon.HIToolbox
import Foundation
import FreefallCore

/// A system-wide keyboard shortcut.
///
/// Regular combinations use Carbon `RegisterEventHotKey`, which fires without Accessibility
/// permission. A binding that is a single modifier key on its own (like Right Option) cannot
/// use Carbon, so those watch `flagsChanged` events with local and global monitors instead.
/// Global key monitoring needs Accessibility permission, which Freefall already requires for
/// its agent work; without it a modifier-only shortcut only fires inside Freefall's windows.
///
/// Several instances can be alive at once; a single shared Carbon event handler routes each
/// press to the instance that registered it. Create and release instances on the main thread
/// (Carbon's hot-key API is not thread safe). Handlers always run on the main actor.
final class GlobalHotKey {
    private let identifier: UInt32
    private var hotKeyRef: EventHotKeyRef?
    private let binding: HotKeyBinding

    // Only used for modifier-only bindings. `nonisolated(unsafe)` only so `deinit` can remove
    // the monitors; the monitors themselves are installed and removed on the main thread.
    nonisolated(unsafe) private var globalFlagsMonitor: Any?
    nonisolated(unsafe) private var localFlagsMonitor: Any?

    /// Registers `binding`. Returns nil if the shortcut can't be registered, for example because
    /// another app holds it exclusively or this app already registered the same combination.
    /// `onRelease` only fires for modifier-only bindings, when that key is let go; Carbon
    /// combinations have no release event, so it never fires for them.
    init?(binding: HotKeyBinding, handler: @escaping @MainActor () -> Void,
          onRelease: (@MainActor () -> Void)? = nil) {
        self.binding = binding

        if binding.isModifierOnly {
            self.identifier = 0
            self.globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { event in
                Self.fireModifierOnly(binding: binding, handler: handler, onRelease: onRelease, event: event)
            }
            self.localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                Self.fireModifierOnly(binding: binding, handler: handler, onRelease: onRelease, event: event)
                return event
            }
            return
        }

        let registry = GlobalHotKeyRegistry.shared
        guard registry.installEventHandlerIfNeeded() else { return nil }

        let identifier = registry.add(handler)
        let hotKeyID = EventHotKeyID(signature: GlobalHotKeyRegistry.signature, id: identifier)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(binding.keyCode, binding.carbonModifiers, hotKeyID,
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr, let ref else {
            registry.remove(identifier)
            return nil
        }
        self.identifier = identifier
        self.hotKeyRef = ref
    }

    deinit {
        unregister()
    }

    /// Releases the shortcut. Safe to call more than once.
    func unregister() {
        if let globalFlagsMonitor {
            NSEvent.removeMonitor(globalFlagsMonitor)
            self.globalFlagsMonitor = nil
        }
        if let localFlagsMonitor {
            NSEvent.removeMonitor(localFlagsMonitor)
            self.localFlagsMonitor = nil
        }
        guard let hotKeyRef else { return }
        UnregisterEventHotKey(hotKeyRef)
        self.hotKeyRef = nil
        if identifier != 0 {
            GlobalHotKeyRegistry.shared.remove(identifier)
        }
    }

    /// Fires a modifier-only binding on its press edge, and `onRelease` (when given) on its
    /// release edge. `fromFlagsChangedEvent` already rejects releases (the modifier is gone
    /// from the flags) and presses with other modifiers held, and events Freefall posts
    /// itself never count.
    private static func fireModifierOnly(binding: HotKeyBinding, handler: @escaping @MainActor () -> Void,
                                         onRelease: (@MainActor () -> Void)?,
                                         event: NSEvent) {
        let action: (@MainActor () -> Void)?
        if HotKeyBinding.fromFlagsChangedEvent(event) == binding {
            action = handler
        } else if let onRelease, isRelease(binding: binding, event: event) {
            action = onRelease
        } else {
            return
        }
        guard let action, !isSynthetic(event) else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { action() }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { action() }
            }
        }
    }

    /// True when `event` is this modifier-only binding's key being let go: the key code matches
    /// and its bit has cleared from the flags (other modifiers may still be held).
    private static func isRelease(binding: HotKeyBinding, event: NSEvent) -> Bool {
        guard binding.isModifierOnly, event.type == .flagsChanged,
              UInt32(event.keyCode) == binding.keyCode,
              let bit = HotKeyBinding.carbonModifier(forModifierOnlyKeyCode: binding.keyCode),
              HotKeyBinding.carbonModifiers(from: event.modifierFlags) & bit == 0,
              !isSynthetic(event)
        else { return false }
        return true
    }

    /// True only for events Freefall itself posted, identified by the stamp its input
    /// controller puts on synthetic events (with the source pid as a backup).
    private static func isSynthetic(_ event: NSEvent) -> Bool {
        guard let cgEvent = event.cgEvent else { return false }
        return cgEvent.getIntegerValueField(.eventSourceUserData) == SyntheticInput.eventTag
            || cgEvent.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
    }
}

/// Maps hot-key ids to handlers and owns the one Carbon event handler that serves every
/// `GlobalHotKey`. The handler stays installed for the life of the process (it costs nothing
/// while no hot keys are registered).
private final class GlobalHotKeyRegistry: @unchecked Sendable {
    static let shared = GlobalHotKeyRegistry()

    /// Four-char code 'FrFl', stamped on every hot key so foreign events are ignored.
    static let signature: OSType = 0x4672_466C

    private let lock = NSLock()
    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var nextIdentifier: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    func installEventHandlerIfNeeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if eventHandler != nil { return true }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        var ref: EventHandlerRef?
        let status = InstallEventHandler(GetApplicationEventTarget(), globalHotKeyEventCallback, 1, &eventType, nil, &ref)
        guard status == noErr, let ref else { return false }
        eventHandler = ref
        return true
    }

    func add(_ handler: @escaping @MainActor () -> Void) -> UInt32 {
        lock.lock()
        defer { lock.unlock() }
        let identifier = nextIdentifier
        nextIdentifier &+= 1
        if nextIdentifier == 0 { nextIdentifier = 1 }
        handlers[identifier] = handler
        return identifier
    }

    func remove(_ identifier: UInt32) {
        lock.lock()
        defer { lock.unlock() }
        handlers[identifier] = nil
    }

    func handler(for identifier: UInt32) -> (@MainActor () -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[identifier]
    }
}

/// Carbon callback for `kEventHotKeyPressed`. Events on the application target are dispatched
/// by the main run loop, so this normally runs on the main thread already.
private func globalHotKeyEventCallback(_ call: EventHandlerCallRef?, _ event: EventRef?,
                                       _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard status == noErr, hotKeyID.signature == GlobalHotKeyRegistry.signature,
          GlobalHotKeyRegistry.shared.handler(for: hotKeyID.id) != nil
    else { return OSStatus(eventNotHandledErr) }

    // Look the handler up again on the main actor (by id) so only plain values cross threads.
    let identifier = hotKeyID.id
    if Thread.isMainThread {
        MainActor.assumeIsolated { GlobalHotKeyRegistry.shared.handler(for: identifier)?() }
    } else {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { GlobalHotKeyRegistry.shared.handler(for: identifier)?() }
        }
    }
    return noErr
}
