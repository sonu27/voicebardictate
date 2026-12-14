import Foundation

final class SettingsStore {
    private enum DefaultsKey {
        static let apiBaseURL = "settings.apiBaseURL"
        static let model = "settings.model"
        static let openAIModelID = "settings.openAIModelID"
        static let geminiPreferences = "settings.geminiPreferences"
        static let vocabularyLibrary = "settings.vocabularyLibrary"
        static let language = "settings.language"
        static let prompt = "settings.prompt"
        static let startAtLogin = "settings.startAtLogin"
        static let hotkey = "settings.hotkey"
        static let hotkeyMode = "settings.hotkeyMode"
        static let accessibilityPromptShown = "state.accessibilityPromptShown"
        static let contextInspectorExpanded = "state.contextInspectorExpanded"
    }

    static let defaultAPIBaseURL = "https://api.openai.com"

    private let defaults: UserDefaults
    private let keychain: any KeychainAccess
    private let legacyKeychain: any KeychainAccess
    private let apiKeyAccount = "openai.api.key"
    private let geminiKeyAccount = "gemini.api.key"
    private let dotEnvAPIKey: String?
    private let dotEnvGeminiKey: String?

    /// Set when an earlier version's stored OpenAI model ID was replaced on launch.
    private(set) var migratedLegacyModelID: String?

    // Finder uses the stable bundle identifier. Bare SwiftPM executables used the old process name.
    static func preferences(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> UserDefaults {
        if bundleIdentifier == nil, let original = UserDefaults(suiteName: "VoiceBarDictate") {
            return original
        }
        return .standard
    }

    init(
        defaults: UserDefaults = SettingsStore.preferences(),
        keychain: any KeychainAccess = KeychainService(),
        legacyKeychain: any KeychainAccess = KeychainService(service: KeychainService.legacyService),
        loadsDotEnv: Bool = SettingsStore.dotEnvEnabled
    ) {
        self.defaults = defaults
        self.keychain = keychain
        self.legacyKeychain = legacyKeychain
        let envFile = loadsDotEnv && Self.dotEnvEnabled ? Self.findDotEnvFileURL() : nil
        self.dotEnvAPIKey = envFile.flatMap { DotEnv.value(for: "OPENAI_API_KEY", inFileAt: $0) }
        self.dotEnvGeminiKey = envFile.flatMap { DotEnv.value(for: "GEMINI_API_KEY", inFileAt: $0) }
        migrateLegacyModelIfNeeded()
    }

    /// `.env` overrides are a development convenience. Release builds launched from Finder run with
    /// a working directory of `/`, so searching parent folders there could silently replace the Keychain key.
    static var dotEnvEnabled: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// Whether the system Accessibility prompt was shown once already. After that the popover's notice card
    /// explains what's missing, so the prompt doesn't reappear at every launch.
    var hasShownAccessibilityPrompt: Bool {
        get { defaults.bool(forKey: DefaultsKey.accessibilityPromptShown) }
        set { defaults.set(newValue, forKey: DefaultsKey.accessibilityPromptShown) }
    }

    var contextInspectorExpanded: Bool {
        get { defaults.bool(forKey: DefaultsKey.contextInspectorExpanded) }
        set { defaults.set(newValue, forKey: DefaultsKey.contextInspectorExpanded) }
    }

    var model: TranscriptionModel {
        get {
            defaults.string(forKey: DefaultsKey.model).flatMap(TranscriptionModel.init(rawValue:)) ?? .gptTranscribe
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.model)
        }
    }

    var openAIModelID: String {
        get {
            let saved = defaults.string(forKey: DefaultsKey.openAIModelID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return saved.isEmpty ? TranscriptionModel.defaultOpenAIModelID : saved
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: DefaultsKey.openAIModelID)
        }
    }

    var vocabularyLibrary: VocabularyLibrary {
        get {
            guard let data = defaults.data(forKey: DefaultsKey.vocabularyLibrary),
                  let library = try? JSONDecoder().decode(VocabularyLibrary.self, from: data) else { return .init() }
            return library
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: DefaultsKey.vocabularyLibrary) }
    }

    var geminiPreferences: GeminiPreferences {
        get {
            guard let data = defaults.data(forKey: DefaultsKey.geminiPreferences),
                  let settings = try? JSONDecoder().decode(GeminiPreferences.self, from: data) else {
                return GeminiPreferences()
            }
            return settings
        }
        set {
            var settings = newValue
            settings.dictionary = settings.personalTerms.joined(separator: "\n")
            defaults.set(try? JSONEncoder().encode(settings), forKey: DefaultsKey.geminiPreferences)
        }
    }

    var apiBaseURL: String {
        get {
            defaults.string(forKey: DefaultsKey.apiBaseURL) ?? Self.defaultAPIBaseURL
        }
        set {
            defaults.set(newValue, forKey: DefaultsKey.apiBaseURL)
        }
    }

    var language: String {
        get {
            defaults.string(forKey: DefaultsKey.language) ?? ""
        }
        set {
            defaults.set(newValue, forKey: DefaultsKey.language)
        }
    }

    var prompt: String {
        get {
            defaults.string(forKey: DefaultsKey.prompt) ?? ""
        }
        set {
            defaults.set(newValue, forKey: DefaultsKey.prompt)
        }
    }

    var startAtLogin: Bool {
        get {
            defaults.bool(forKey: DefaultsKey.startAtLogin)
        }
        set {
            defaults.set(newValue, forKey: DefaultsKey.startAtLogin)
        }
    }

    var hotkey: Hotkey {
        get {
            guard
                let data = defaults.data(forKey: DefaultsKey.hotkey),
                let hotkey = try? JSONDecoder().decode(Hotkey.self, from: data)
            else {
                return .default
            }
            return hotkey
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: DefaultsKey.hotkey)
        }
    }

    var hotkeyMode: HotkeyMode {
        get {
            defaults.string(forKey: DefaultsKey.hotkeyMode).flatMap(HotkeyMode.init(rawValue:)) ?? .toggle
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.hotkeyMode)
        }
    }

    var isUsingDotEnvAPIKey: Bool {
        dotEnvAPIKey != nil
    }

    var isUsingDotEnvGeminiKey: Bool {
        dotEnvGeminiKey != nil
    }

    // Only cache successful reads. A cancelled authorisation must be retryable.
    private var loadedKeys: [TranscriptionModel: String] = [:]

    func hasAPIKey(for model: TranscriptionModel) -> Bool {
        if let value = loadedKeys[model] { return !value.isEmpty }
        switch model {
        case .appleOnDevice: return true
        case .gemini: return isUsingDotEnvGeminiKey || keychain.contains(account: geminiKeyAccount)
        case .gptTranscribe:
            return isUsingDotEnvAPIKey || keychain.contains(account: apiKeyAccount)
                || legacyKeychain.contains(account: apiKeyAccount)
        }
    }

    func apiKey(for model: TranscriptionModel) throws -> String {
        if let value = loadedKeys[model] { return value }
        let value: String?
        switch model {
        case .appleOnDevice: return ""
        case .gemini:
            value = try dotEnvGeminiKey ?? keychain.read(account: geminiKeyAccount)
        case .gptTranscribe:
            value = try dotEnvAPIKey ?? keychain.read(account: apiKeyAccount) ?? migrateLegacyAPIKey()
        }
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        loadedKeys[model] = trimmed
        return trimmed
    }

    /// A missing draft entry means the field was never opened or access was denied.
    /// Only an explicitly cleared, previously loaded field can remove an item.
    func saveAPIKeys(_ edits: [TranscriptionModel: String]) throws {
        for (model, value) in edits {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let original = loadedKeys[model], original != trimmed else { continue }
            let account: String
            switch model {
            case .gemini where !isUsingDotEnvGeminiKey: account = geminiKeyAccount
            case .gptTranscribe where !isUsingDotEnvAPIKey: account = apiKeyAccount
            default: continue
            }
            if trimmed.isEmpty {
                try keychain.delete(account: account)
            } else {
                try keychain.save(trimmed, account: account)
            }
            loadedKeys[model] = trimmed
        }
    }

    /// Moves a key saved under the old placeholder Keychain service to the current one.
    private func migrateLegacyAPIKey() throws -> String? {
        guard let legacyKey = try legacyKeychain.read(account: apiKeyAccount) else {
            return nil
        }
        do {
            try keychain.save(legacyKey, account: apiKeyAccount)
            try? legacyKeychain.delete(account: apiKeyAccount)
        } catch {
            // Keep the legacy item so the key is not lost; it is still returned for this launch.
        }
        return legacyKey
    }

    /// Earlier versions stored the OpenAI model ID (e.g. `gpt-4o-mini-transcribe`) as the model setting.
    /// Those models are retired, so map them to the OpenAI engine with the current default model ID.
    private func migrateLegacyModelIfNeeded() {
        guard
            let saved = defaults.string(forKey: DefaultsKey.model),
            TranscriptionModel(rawValue: saved) == nil
        else {
            return
        }
        defaults.set(TranscriptionModel.gptTranscribe.rawValue, forKey: DefaultsKey.model)
        if TranscriptionModel.legacyOpenAIModelIDs.contains(saved) {
            migratedLegacyModelID = saved
        }
    }

    private static func findDotEnvFileURL() -> URL? {
        // Apps launched from Finder or `open` start in `/`, so let a debug launch point at a file directly.
        if let path = ProcessInfo.processInfo.environment["VOICEBAR_DOTENV_PATH"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        var directoryURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        while true {
            let candidateURL = directoryURL.appendingPathComponent(".env", isDirectory: false)
            if FileManager.default.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }

            let parentURL = directoryURL.deletingLastPathComponent()
            if parentURL.path == directoryURL.path {
                break
            }
            directoryURL = parentURL
        }

        return nil
    }
}

/// Minimal `.env` reader: `KEY=value`, optional `export`, quotes, and trailing `#` comments.
enum DotEnv {
    static func value(for key: String, inFileAt url: URL) -> String? {
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return value(for: key, in: contents)
    }

    static func value(for key: String, in contents: String) -> String? {
        for rawLine in contents.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }

            if line.hasPrefix("export ") {
                line = String(line.dropFirst("export ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard let separator = line.firstIndex(of: "=") else {
                continue
            }

            let lineKey = line[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
            guard lineKey == key else {
                continue
            }

            var value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            } else if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            } else if let commentIndex = value.firstIndex(of: "#") {
                value = String(value[..<commentIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return normalized.isEmpty ? nil : normalized
        }

        return nil
    }
}
