import AppKit
import Combine
import FreefallCore

/// How quickly the agent glides the pointer before clicking.
enum MouseSpeed: String, CaseIterable, Identifiable {
    case instant, fast, balanced, deliberate

    var id: String { rawValue }

    /// Pointer glide duration before a click/drag.
    var glideDuration: TimeInterval {
        switch self {
        case .instant: return 0
        case .fast: return 0.07
        case .balanced: return 0.18
        case .deliberate: return 0.45
        }
    }

    var displayName: String {
        switch self {
        case .instant: return "Instant"
        case .fast: return "Fast"
        case .balanced: return "Balanced"
        case .deliberate: return "Deliberate"
        }
    }
}

/// Glass tint intensity level for the Liquid Glass panel background.
/// Level 1: Subtle (like Dock), Level 2: Medium, Level 3: Strong.
enum GlassLevel: Int, CaseIterable, Identifiable, Codable {
    case subtle = 1
    case medium = 2
    case strong = 3

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .subtle: return "Subtle"
        case .medium: return "Medium"
        case .strong: return "Strong"
        }
    }

    /// The tint color for this glass level (darker = stronger glass effect).
    var tintColor: NSColor {
        switch self {
        case .subtle: return NSColor.black.withAlphaComponent(0.18)   // ~Dock-like
        case .medium: return NSColor.black.withAlphaComponent(0.28)   // Default
        case .strong: return NSColor.black.withAlphaComponent(0.40)
        }
    }
}

/// Global shortcut that shows/hides the Freefall panel.
enum HotKeyPreset: String, CaseIterable, Identifiable {
    case controlOptionSpace, controlSpace, optionSpace, commandShiftSpace

    var id: String { rawValue }

    /// Virtual key code (Space).
    var keyCode: UInt32 { 49 }

    /// Carbon modifier mask (cmdKey 0x0100, shiftKey 0x0200, optionKey 0x0800, controlKey 0x1000).
    var carbonModifiers: UInt32 {
        switch self {
        case .controlOptionSpace: return 0x1000 | 0x0800
        case .controlSpace: return 0x1000
        case .optionSpace: return 0x0800
        case .commandShiftSpace: return 0x0100 | 0x0200
        }
    }

    var displayName: String {
        switch self {
        case .controlOptionSpace: return "⌃⌥Space"
        case .controlSpace: return "⌃Space"
        case .optionSpace: return "⌥Space"
        case .commandShiftSpace: return "⇧⌘Space"
        }
    }
}/// A customizable global keyboard shortcut, stored as a virtual key code and Carbon modifier mask.
/// This replaces the fixed `HotKeyPreset` enum, allowing users to press any key combination.
struct HotKeyBinding: Codable, Equatable, Hashable, Sendable {
    /// macOS virtual key code (e.g., 49 for Space, 0 for A, 122 for F1).
    var keyCode: UInt32
    /// Carbon modifier mask (cmdKey 0x0100, shiftKey 0x0200, optionKey 0x0800, controlKey 0x1000).
    var carbonModifiers: UInt32

    init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    /// The default binding: Control-Option-Space.
    static let `default` = HotKeyBinding(keyCode: 49, carbonModifiers: 0x1000 | 0x0800)

    /// Creates a binding from a `HotKeyPreset` (for migration).
    init(preset: HotKeyPreset) {
        self.keyCode = preset.keyCode
        self.carbonModifiers = preset.carbonModifiers
    }

    /// The Carbon bit for a modifier key code pressed on its own, or nil for a regular key.
    /// Left/right are distinct codes: Command 55/54, Shift 56/60, Option 58/61, Control 59/62.
    static func carbonModifier(forModifierOnlyKeyCode keyCode: UInt32) -> UInt32? {
        switch keyCode {
        case 54, 55: return 0x0100 // Command
        case 56, 60: return 0x0200 // Shift
        case 58, 61: return 0x0800 // Option
        case 59, 62: return 0x1000 // Control
        default: return nil
        }
    }

    /// True when this binding is a single modifier key on its own, like Right Option.
    /// Carbon hot keys cannot fire for these, so `GlobalHotKey` watches flag changes instead.
    var isModifierOnly: Bool {
        Self.carbonModifier(forModifierOnlyKeyCode: keyCode) == carbonModifiers
    }

    /// A human-readable display name like "⌃⌥Space", "⌘K", "⌃⇧F5".
    var displayName: String {
        if isModifierOnly {
            switch keyCode {
            case 54: return "Right \u{2318}"
            case 55: return "Left \u{2318}"
            case 56: return "Left \u{21E7}"
            case 60: return "Right \u{21E7}"
            case 58: return "Left \u{2325}"
            case 61: return "Right \u{2325}"
            case 59: return "Left \u{2303}"
            case 62: return "Right \u{2303}"
            default: break
            }
        }
        var parts: [String] = []
        if carbonModifiers & 0x1000 != 0 { parts.append("⌃") }
        if carbonModifiers & 0x0200 != 0 { parts.append("⇧") }
        if carbonModifiers & 0x0800 != 0 { parts.append("⌥") }
        if carbonModifiers & 0x0100 != 0 { parts.append("⌘") }
        parts.append(keyName)
        return parts.joined()
    }

    /// The key name for a virtual key code (e.g., "Space", "A", "F1", "Return").
    private var keyName: String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "Tab"
        case 49: return "Space"
        case 50: return "\u{60}"
        case 51: return "Delete"
        case 53: return "Esc"
        case 54: return "Right \u{2318}"
        case 55: return "Left \u{2318}"
        case 56: return "Left \u{21E7}"
        case 57: return "CapsLock"
        case 58: return "Left \u{2325}"
        case 59: return "Left \u{2303}"
        case 60: return "Right \u{21E7}"
        case 61: return "Right \u{2325}"
        case 62: return "Right \u{2303}"
        case 64: return "F16"
        case 65: return "F17"
        case 66: return "F18"
        case 67: return "F19"
        case 68: return "F20"
        case 69: return "F14"
        case 70: return "F15"
        case 71: return "F13"
        case 72: return "VolumeUp"
        case 73: return "VolumeDown"
        case 74: return "Mute"
        case 75: return "Help"
        case 76: return "Enter"
        case 79: return "F17"
        case 80: return "F18"
        case 90: return "F20"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 105: return "F13"
        case 106: return "F16"
        case 107: return "F14"
        case 109: return "F10"
        case 111: return "F12"
        case 113: return "F15"
        case 114: return "Help"
        case 115: return "Home"
        case 116: return "PageUp"
        case 117: return "ForwardDelete"
        case 119: return "End"
        case 121: return "PageDown"
        case 122: return "F1"
        case 123: return "Left"
        case 124: return "Right"
        case 125: return "Down"
        case 126: return "Up"
        default: return "Key(\\(keyCode))"
        }
    }

    /// Converts `NSEvent.modifierFlags` to a Carbon modifier mask.
    /// Only includes Command, Shift, Option, Control. Ignores Function, CapsLock, etc.
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= 0x0100 }
        if flags.contains(.shift) { mask |= 0x0200 }
        if flags.contains(.option) { mask |= 0x0800 }
        if flags.contains(.control) { mask |= 0x1000 }
        return mask
    }

    /// Creates a modifier-only binding (like Right Option alone) from a flags-changed event.
    /// Modifier keys never produce key-down events, so the recorder and the global watcher
    /// both listen for `flagsChanged`. Only a press counts: on release the modifier is no
    /// longer in the flags, and pressing it while holding another modifier does not match.
    static func fromFlagsChangedEvent(_ event: NSEvent) -> HotKeyBinding? {
        guard event.type == .flagsChanged,
              let bit = carbonModifier(forModifierOnlyKeyCode: UInt32(event.keyCode)),
              carbonModifiers(from: event.modifierFlags) == bit
        else { return nil }
        return HotKeyBinding(keyCode: UInt32(event.keyCode), carbonModifiers: bit)
    }

    /// Creates a binding from an `NSEvent` (key down event), or nil if the event
    /// isn't suitable for a global hotkey (e.g., no modifiers, only modifiers, Escape key).
    static func fromKeyEvent(_ event: NSEvent) -> HotKeyBinding? {
        let keyCode = event.keyCode
        let modifiers = carbonModifiers(from: event.modifierFlags)

        // Require at least one modifier (Command, Shift, Option, or Control)
        guard modifiers != 0 else { return nil }

        // Reject Escape as the main key (used to cancel recording)
        guard keyCode != 53 else { return nil }

        // Reject pure modifier keys (Shift, Control, Option, Command, CapsLock, Function)
        // These have key codes that don't produce characters
        let modifierOnlyKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 272, 273, 274, 275, 276, 277, 278, 279]
        guard !modifierOnlyKeyCodes.contains(keyCode) else { return nil }

        return HotKeyBinding(keyCode: UInt32(keyCode), carbonModifiers: modifiers)
    }

    /// Validates that this binding can be registered as a global hotkey.
    /// Returns nil if valid, or an error message if invalid.
    func validate() -> String? {
        // Must have at least one modifier
        guard carbonModifiers != 0 else { return "A global shortcut requires at least one modifier (⌘, ⌥, ⌃, or ⇧)." }

        // Must not be Escape
        guard keyCode != 53 else { return "Escape cannot be used as a global shortcut." }

        // A modifier key on its own is fine, as long as it is pressed with no other modifiers.
        if let bit = Self.carbonModifier(forModifierOnlyKeyCode: keyCode) {
            guard carbonModifiers == bit else {
                return "Press that modifier key on its own, with no other modifiers held."
            }
            return nil
        }

        // CapsLock, fn and other modifier-adjacent keys cannot be hot keys.
        let unsupportedModifierKeyCodes: Set<UInt32> = [57, 63, 272, 273, 274, 275, 276, 277, 278, 279]
        guard !unsupportedModifierKeyCodes.contains(keyCode) else {
            return "Caps Lock and fn cannot be used as a shortcut."
        }

        return nil
    }
}

/// Model choices offered in the UI. For Claude Code models `id` is passed to `claude --model`; API models
/// use "<preset id>/<model>", split at the first slash ("openrouter/deepseek/deepseek-v4.1-flash" is the
/// model "deepseek/deepseek-v4.1-flash" on OpenRouter).
struct ModelChoice: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String

    /// Models run by the local Claude Code CLI (your Claude subscription).
    static let claude: [ModelChoice] = [
        ModelChoice(id: "haiku", name: "Fastest", detail: "Claude Haiku 5.5 — lowest latency"),
        ModelChoice(id: "sonnet", name: "Balanced", detail: "Claude Sonnet 5.5 — smarter, still quick"),
        ModelChoice(id: "opus", name: "Smartest", detail: "Claude Opus 5.5 — best for hard tasks"),
    ]

    /// API models with a friendlier name than their model id.
    private static let friendly: [ModelChoice] = [
        ModelChoice(id: "minimax/DeepSeek-Flash", name: "DeepSeek Flash", detail: "DeepSeek V4.1 Flash on MiniMax — fast, uses your API key"),
        ModelChoice(id: "minimax/MiniMax-M3.1-Flash", name: "MiniMax Flash", detail: "MiniMax M3.1 Flash — uses your API key"),
        ModelChoice(id: "minimax/MiniMax-M3", name: "MiniMax M3", detail: "MiniMax M3 — uses your API key"),
    ]

    /// The id of an API model.
    static func apiID(preset: ModelPreset, model: String) -> String { "\(preset.id)/\(model)" }

    /// A human-readable display name for an API model id (without the preset prefix).
    /// Strips trailing "-free" (case-insensitive), splits on hyphens, capitalizes each token, and applies known brand casing.
    static func displayName(for model: String, preset: ModelPreset) -> String {
        var name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip the "-free" suffix used by OpenCode free models (case-insensitive).
        if name.lowercased().hasSuffix("-free") { name = String(name.dropLast(5)) }
        // Split on hyphens and capitalize each token.
        let tokens = name.split(separator: "-").map { String($0) }
        // Brand names with interior capitals, and true acronyms that stay uppercase.
        let special: [String: String] = [
            "deepseek": "DeepSeek", "minimax": "MiniMax", "mimo": "MiMo",
            "openai": "OpenAI", "codellama": "CodeLlama", "starcoder": "StarCoder",
            "vl": "VL", "glm": "GLM", "gpt": "GPT", "oss": "OSS",
        ]
        let formatted = tokens.map { token in
            let lower = token.lowercased()
            if let styled = special[lower] { return styled }
            // Tokens like "40b", "27b" -> "40B", "27B"
            if token.hasSuffix("b") || token.hasSuffix("B") {
                let num = token.dropLast()
                return num.allSatisfy({ $0.isNumber || $0 == "." }) ? (num.uppercased() + "B") : token.capitalized
            }
            // Everything else title case ("nemotron" -> "Nemotron", "v4.1" -> "V4.1", "hy4" -> "Hy4").
            return token.capitalized
        }.joined(separator: " ")
        return formatted
    }

    static func named(_ id: String) -> ModelChoice {
        if let known = claude.first(where: { $0.id == id }) ?? friendly.first(where: { $0.id == id }) { return known }
        if let preset = apiPreset(for: id) {
            let model = apiModel(for: id)
            let cost = preset.backend == .openCode
                ? "through OpenCode"
                : preset.isLocal ? "runs on this Mac" : "uses your API key"
            return ModelChoice(id: id, name: shortName(model: model, preset: preset),
                               detail: "\(model.isEmpty ? "No model chosen" : model) on \(preset.title) — \(cost)")
        }
        return ModelChoice(id: id, name: id, detail: id)
    }

    /// The text of the model's menu item: "Claude Haiku 5.5" for Claude Code, the friendly name
    /// or the formatted display name for API models (they are listed under their provider).
    var menuTitle: String {
        if ModelChoice.apiPreset(for: id) != nil {
            return ModelChoice.friendly.contains(self) ? name : ModelChoice.displayName(for: ModelChoice.apiModel(for: id), preset: ModelChoice.apiPreset(for: id)!)
        }
        return detail.components(separatedBy: " — ").first ?? detail
    }

    /// The API provider for a model id like "minimax/DeepSeek-Flash"; nil for Claude Code models.
    static func apiPreset(for id: String) -> ModelPreset? {
        guard let slash = id.firstIndex(of: "/") else { return nil }
        guard let preset = ModelPreset.preset(id: String(id[..<slash])), preset.backend != .claudeCode else { return nil }
        return preset
    }

    /// "minimax/DeepSeek-Flash" → "DeepSeek-Flash"; "openrouter/deepseek/deepseek-v4.1-flash" →
    /// "deepseek/deepseek-v4.1-flash".
    static func apiModel(for id: String) -> String {
        guard let slash = id.firstIndex(of: "/") else { return id }
        return String(id[id.index(after: slash)...])
    }

    /// A short label for the command bar's pill: the formatted display name, at most 24 characters.
    static func shortName(model: String, preset: ModelPreset) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return preset.title }
        let last = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        let display = displayName(for: last, preset: preset)
        return display.count > 24 ? String(display.prefix(23)) + "…" : display
    }

    /// Up to `limit` suggested models of a provider, followed by `extra` ids not already listed.
    static func choices(for preset: ModelPreset, limit: Int = 5, including extra: [String] = []) -> [ModelChoice] {
        var ids = preset.models.prefix(limit).map { apiID(preset: preset, model: $0) }
        for id in extra where !ids.contains(id) && apiPreset(for: id)?.id == preset.id && !apiModel(for: id).isEmpty {
            ids.append(id)
        }
        return ids.map { named($0) }
    }
}

/// A titled group of models in the command bar's menu: Claude Code, then each usable API provider.
struct ModelMenuSection: Identifiable, Equatable {
    let id: String
    let title: String
    let choices: [ModelChoice]
}

/// Whether screenshots go to an API model. Automatic sends them unless the preset lists the model as
/// text-only; either way Freefall falls back to the element list if the model rejects an image.
enum ProviderImageMode: String, CaseIterable, Identifiable {
    case automatic, always, never

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .always: return "On"
        case .never: return "Off"
        }
    }
}

/// User preferences, persisted in UserDefaults. Read and written on the main actor.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    @Published var model: String {
        didSet {
            defaults.set(model, forKey: Keys.model)
            rememberModel(model)
        }
    }
    /// Base URL per provider id, for presets that allow one (Ollama, LM Studio, custom endpoints).
    /// Missing or empty = the preset's own URL.
    @Published var providerBaseURLs: [String: String] { didSet { defaults.set(providerBaseURLs, forKey: Keys.baseURLs) } }
    /// Screenshot sending per provider id (`ProviderImageMode` raw values); missing = automatic.
    @Published var providerImageModes: [String: String] { didSet { defaults.set(providerImageModes, forKey: Keys.imageModes) } }
    /// The last model used with each provider, so switching providers back and forth keeps the choice.
    /// "claude" holds the last Claude Code model.
    @Published private(set) var providerModels: [String: String] { didSet { defaults.set(providerModels, forKey: Keys.providerModels) } }
    @Published var effort: String { didSet { defaults.set(effort, forKey: Keys.effort) } }
    @Published var mouseSpeed: MouseSpeed { didSet { defaults.set(mouseSpeed.rawValue, forKey: Keys.mouseSpeed) } }
    @Published var screenshotPolicy: ScreenshotPolicy { didSet { defaults.set(screenshotPolicy.rawValue, forKey: Keys.screenshotPolicy) } }
    /// Canvas / screenshot width in pixels (1024, 1280 or 1568).
    @Published var screenshotWidth: Int { didSet { defaults.set(screenshotWidth, forKey: Keys.screenshotWidth) } }
    @Published var maxStepsPerTask: Int { didSet { defaults.set(maxStepsPerTask, forKey: Keys.maxSteps) } }
    @Published var customInstructions: String { didSet { defaults.set(customInstructions, forKey: Keys.custom) } }
    @Published var glassLevel: GlassLevel { didSet { defaults.set(glassLevel.rawValue, forKey: Keys.glassLevel) } }
    /// Override for the `claude` binary path; empty = auto-detect.
    @Published var claudePath: String { didSet { defaults.set(claudePath, forKey: Keys.claudePath) } }
    /// BCP-47 locale for speech recognition; empty = system language.
    @Published var voiceLocale: String { didSet { defaults.set(voiceLocale, forKey: Keys.voiceLocale) } }
    /// Seconds of silence after which spoken words are sent as an instruction.
    @Published var voiceCommitPause: Double { didSet { defaults.set(voiceCommitPause, forKey: Keys.voicePause) } }
    @Published var speakReplies: Bool { didSet { defaults.set(speakReplies, forKey: Keys.speak) } }
    @Published var hotKey: HotKeyBinding { didSet { defaults.set(try? JSONEncoder().encode(hotKey), forKey: Keys.hotKey) } }
    /// When on, hides the text input field so Freefall runs voice-only (no typed text shown).
    @Published var textless: Bool { didSet { defaults.set(textless, forKey: Keys.textless) } }
    /// Last dragged center point (Cocoa screen coordinates) of the textless Siri orb.
    var textlessOrbCenter: CGPoint? {
        didSet {
            if let pt = textlessOrbCenter {
                defaults.set(["x": Double(pt.x), "y": Double(pt.y)], forKey: Keys.textlessOrbCenter)
            } else {
                defaults.removeObject(forKey: Keys.textlessOrbCenter)
            }
        }
    }
    /// Scale multiplier for the textless Siri orb (0.5 = half size, 2.0 = double size).
    @Published var textlessOrbScale: Double {
        didSet {
            defaults.set(textlessOrbScale, forKey: Keys.textlessOrbScale)
        }
    }
    /// Keep drawings on screen after a task finishes (until `clear` or a new task).
    @Published var keepAnnotations: Bool { didSet { defaults.set(keepAnnotations, forKey: Keys.keepAnnotations) } }
    /// Pause the agent while the user moves the mouse or types.
    @Published var pauseOnUserInput: Bool { didSet { defaults.set(pauseOnUserInput, forKey: Keys.pauseOnInput) } }
    /// Simple requests ("open Safari", "new tab") run at once, without a model turn.
    @Published var instantCommands: Bool { didSet { defaults.set(instantCommands, forKey: Keys.instantCommands) } }
    @Published var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarded) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        model = defaults.string(forKey: Keys.model) ?? "haiku"
        providerBaseURLs = defaults.dictionary(forKey: Keys.baseURLs) as? [String: String] ?? [:]
        providerImageModes = defaults.dictionary(forKey: Keys.imageModes) as? [String: String] ?? [:]
        providerModels = defaults.dictionary(forKey: Keys.providerModels) as? [String: String] ?? [:]
        effort = defaults.string(forKey: Keys.effort) ?? "low"
        mouseSpeed = MouseSpeed(rawValue: defaults.string(forKey: Keys.mouseSpeed) ?? "") ?? .fast
        screenshotPolicy = ScreenshotPolicy(rawValue: defaults.string(forKey: Keys.screenshotPolicy) ?? "") ?? .auto
        let width = defaults.integer(forKey: Keys.screenshotWidth)
        screenshotWidth = [1024, 1280, 1568].contains(width) ? width : 1280
        let steps = defaults.integer(forKey: Keys.maxSteps)
        maxStepsPerTask = steps > 0 ? steps : 40
        customInstructions = defaults.string(forKey: Keys.custom) ?? ""
        let glassLevelRaw = defaults.integer(forKey: Keys.glassLevel)
        glassLevel = GlassLevel(rawValue: glassLevelRaw) ?? .medium
        claudePath = defaults.string(forKey: Keys.claudePath) ?? ""
        voiceLocale = defaults.string(forKey: Keys.voiceLocale) ?? ""
        let pause = defaults.double(forKey: Keys.voicePause)
        voiceCommitPause = pause > 0 ? pause : 0.7
        speakReplies = defaults.bool(forKey: Keys.speak)
        // Migrate from legacy HotKeyPreset (stored as raw string) to HotKeyBinding (stored as JSON)
        if let data = defaults.data(forKey: Keys.hotKey),
           let binding = try? JSONDecoder().decode(HotKeyBinding.self, from: data) {
            hotKey = binding
        } else if let presetRaw = defaults.string(forKey: Keys.hotKey),
                  let preset = HotKeyPreset(rawValue: presetRaw) {
            let binding = HotKeyBinding(preset: preset)
            hotKey = binding
            // Save as new format
            defaults.set(try? JSONEncoder().encode(binding), forKey: Keys.hotKey)
        } else {
            hotKey = .default
        }
        textless = defaults.bool(forKey: Keys.textless)
        if let dict = defaults.dictionary(forKey: Keys.textlessOrbCenter),
           let x = dict["x"] as? Double, let y = dict["y"] as? Double {
            textlessOrbCenter = CGPoint(x: x, y: y)
        } else {
            textlessOrbCenter = nil
        }
        let savedScale = defaults.double(forKey: Keys.textlessOrbScale)
        textlessOrbScale = savedScale > 0 ? savedScale : 1.0
        keepAnnotations = defaults.object(forKey: Keys.keepAnnotations) as? Bool ?? false
        pauseOnUserInput = defaults.object(forKey: Keys.pauseOnInput) as? Bool ?? true
        instantCommands = defaults.object(forKey: Keys.instantCommands) as? Bool ?? true
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarded)
    }

    /// The API provider of the selected model, or nil when Claude Code runs it.
    var apiPreset: ModelPreset? { ModelChoice.apiPreset(for: model) }

    /// The snapshot the agent loop reads at the start of every turn.
    var agentSettings: AgentSettings {
        AgentSettings(model: model, effort: effort, maxStepsPerTask: maxStepsPerTask,
                      screenshotPolicy: screenshotPolicy, customInstructions: customInstructions,
                      claudePath: claudePath, instantCommands: instantCommands)
    }

    // MARK: Providers

    /// The id the provider picker uses for Claude Code.
    static let claudeProviderID = "claude"

    /// The provider of the selected model: a preset id, or `claudeProviderID`.
    var providerID: String { apiPreset?.id ?? Self.claudeProviderID }

    /// Switches to a provider, restoring the model last used with it (else its default model).
    func selectProvider(_ id: String) {
        guard id != providerID else { return }
        if id == Self.claudeProviderID {
            let last = providerModels[Self.claudeProviderID] ?? ""
            model = ModelChoice.claude.contains { $0.id == last } ? last : "haiku"
        } else if let preset = ModelPreset.preset(id: id), preset.backend != .claudeCode {
            model = ModelChoice.apiID(preset: preset, model: providerModels[id] ?? preset.defaultModel)
        }
    }

    /// The model last used with a provider (its default model if none).
    func lastModel(for preset: ModelPreset) -> String {
        providerModels[preset.id] ?? preset.defaultModel
    }

    /// Whether a model of this provider was ever selected.
    func hasUsed(_ preset: ModelPreset) -> Bool { providerModels[preset.id] != nil }

    /// The base URL the user entered for a preset that allows one; nil = the preset's own.
    func customBaseURL(for preset: ModelPreset) -> URL? {
        guard preset.allowsCustomBaseURL else { return nil }
        return Self.parseBaseURL(providerBaseURLs[preset.id] ?? "")
    }

    /// Stores (or, when empty, clears) the base URL of a preset.
    func setBaseURL(_ text: String, for preset: ModelPreset) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (providerBaseURLs[preset.id] ?? "") != trimmed else { return }
        if trimmed.isEmpty { providerBaseURLs.removeValue(forKey: preset.id) } else { providerBaseURLs[preset.id] = trimmed }
    }

    /// The URL requests go to: the user's base URL, else the preset's.
    func baseURL(for preset: ModelPreset) -> URL { customBaseURL(for: preset) ?? preset.baseURL }

    /// The generic presets ship with a placeholder URL (api.example.com): they need the user's.
    func needsBaseURL(_ preset: ModelPreset) -> Bool {
        (preset == .custom || preset == .customOpenAI) && customBaseURL(for: preset) == nil
    }

    func imageMode(for preset: ModelPreset) -> ProviderImageMode {
        ProviderImageMode(rawValue: providerImageModes[preset.id] ?? "") ?? .automatic
    }

    func setImageMode(_ mode: ProviderImageMode, for preset: ModelPreset) {
        if mode == .automatic { providerImageModes.removeValue(forKey: preset.id) } else { providerImageModes[preset.id] = mode.rawValue }
    }

    /// Whether requests to this provider (at its effective base URL) need an API key. False for Ollama,
    /// LM Studio and OpenAI-compatible servers on this Mac or the local network.
    func requiresAPIKey(_ preset: ModelPreset) -> Bool {
        preset.makeConfig(model: "m", systemPrompt: "", baseURL: baseURL(for: preset)).requiresAPIKey
    }

    /// A configuration for an API model id ("<preset>/<model>"), with Freefall's system prompt, the user's
    /// base URL and screenshot choice for that provider, and `apiKey`. nil for Claude Code models.
    /// `baseURLOverride` (debug modes' `--base-url`) wins over the saved base URL; those modes then pass
    /// only a key from the environment, never a saved one.
    func apiModelConfig(for modelID: String, apiKey: String, baseURLOverride: URL? = nil) -> HTTPModelConfig? {
        guard let preset = ModelChoice.apiPreset(for: modelID) else { return nil }
        var config = preset.agentConfig(model: ModelChoice.apiModel(for: modelID), apiKey: apiKey,
                                        customInstructions: customInstructions,
                                        baseURL: baseURLOverride ?? customBaseURL(for: preset))
        switch imageMode(for: preset) {
        case .automatic: break
        case .always: config.sendsImages = true
        case .never: config.sendsImages = false
        }
        return config
    }

    /// What keeps an API provider from working, as a sentence for the user, or nil when it's ready.
    /// Checks only local state (base URL, key, model); never the network.
    func providerSetupProblem(_ preset: ModelPreset, model: String, hasKey: Bool) -> String? {
        if needsBaseURL(preset) {
            return "Enter the base URL for \(preset.title) in Freefall Settings."
        }
        let name = preset.makeConfig(model: model, systemPrompt: "", baseURL: baseURL(for: preset)).providerName
        if requiresAPIKey(preset) && !hasKey {
            return "Add your \(name) API key in Freefall Settings."
        }
        if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Choose a model for \(name) in Freefall Settings."
        }
        return nil
    }

    /// Accepts "host:port/path" too: adds http:// for this Mac, the local network (the hosts
    /// `isLocalNetwork` accepts) and bare host names ("macmini:11434"), where self-hosted servers speak
    /// plain http, and https:// otherwise. nil if not http(s).
    nonisolated static func parseBaseURL(_ text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            let provisional = URL(string: "http://" + trimmed)
            let host = provisional?.host ?? ""
            let plain = (provisional.map(isLocalNetwork) ?? false) || (!host.isEmpty && !host.contains("."))
            trimmed = (plain ? "http://" : "https://") + trimmed
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Whether `url` points at this Mac (the same hosts as `HTTPModelConfig`'s loopback check).
    nonisolated static func isLoopback(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" || host.hasSuffix(".localhost")
    }

    /// Whether `url` points at this Mac or the local network (`*.local`, `*.lan`, `*.home.arpa`, private
    /// IPv4 ranges): exactly the hosts where an OpenAI-compatible server needs no key, so the two never disagree.
    nonisolated static func isLocalNetwork(_ url: URL) -> Bool {
        !HTTPModelConfig(backend: .openAI, baseURL: url, model: "", systemPrompt: "").requiresAPIKey
    }

    private func rememberModel(_ id: String) {
        let key = ModelChoice.apiPreset(for: id)?.id ?? Self.claudeProviderID
        let value = key == Self.claudeProviderID ? id : ModelChoice.apiModel(for: id)
        if providerModels[key] != value { providerModels[key] = value }
    }

    private enum Keys {
        static let model = "model"
        static let baseURLs = "providerBaseURLs"
        static let imageModes = "providerImageModes"
        static let providerModels = "providerModels"
        static let effort = "effort"
        static let mouseSpeed = "mouseSpeed"
        static let screenshotPolicy = "screenshotPolicy"
        static let screenshotWidth = "screenshotWidth"
        static let maxSteps = "maxStepsPerTask"
        static let custom = "customInstructions"
        static let claudePath = "claudePath"
        static let voiceLocale = "voiceLocale"
        static let voicePause = "voiceCommitPause"
        static let speak = "speakReplies"
        static let hotKey = "hotKey"
        static let textless = "textless"
        static let textlessOrbCenter = "textlessOrbCenter"
        static let textlessOrbScale = "textlessOrbScale"
        static let keepAnnotations = "keepAnnotations"
        static let pauseOnInput = "pauseOnUserInput"
        static let instantCommands = "instantCommands"
        static let glassLevel = "glassLevel"
        static let onboarded = "hasCompletedOnboarding"
    }
}
