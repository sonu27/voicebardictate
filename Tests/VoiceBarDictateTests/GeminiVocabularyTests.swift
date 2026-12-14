import Foundation
import Testing
@testable import VoiceBarDictate

@Suite("Gemini vocabulary")
struct GeminiVocabularyTests {
    @Test func explicitDictionaryWinsAndSourcesAreIndependent() {
        var preferences = GeminiPreferences(dictionary: "  PostgreSQL, New York\npostgresql,\n  gRPC  ")
        let field = "Check Postgresql and GetItemPage for Richard."
        let window = ["Richard and DoorDash", "GetItemPage"]
        let personal = ["PostgreSQL", "New York", "gRPC"]
        #expect(preferences.vocabulary(field: field, window: window) == GeminiVocabulary(dictionary: personal))
        preferences.useWindow = true
        #expect(preferences.vocabulary(field: field, window: window).terms == personal + ["Richard", "DoorDash", "GetItemPage"])
        preferences.useField = true
        let context = preferences.vocabulary(field: field, window: window)
        #expect(context == GeminiVocabulary(dictionary: personal, field: ["GetItemPage", "Richard"], window: ["DoorDash"]))
        #expect(context.terms == personal + ["GetItemPage", "Richard", "DoorDash"])
        preferences.useWindow = false
        #expect(preferences.vocabulary(field: field, window: window).terms == personal + ["GetItemPage", "Richard"])
    }

    @Test func distinguishesDisabledSourcesFromEmptyContributions() {
        let preferences = GeminiPreferences(dictionary: "PostgreSQL", useField: true)
        let context = preferences.vocabulary(field: "Postgresql", window: ["Richard"])
        #expect(context.field == [])
        #expect(context.window == nil)
        #expect(context.terms == ["PostgreSQL"])
    }

    @Test func skipsLikelySecretsLinksAndOrdinaryWords() {
        let text = """
        Hello, please ask Zoë about gRPC, get_item_page and OpenAI.
        https://Example.com/Private Alice@Example.org @Someone /Users/Alice 123456
        password: SuperPrivate
        API_KEY = ExampleSensitive
        Bearer SensitiveExample
        sk-exampleSecret ghp_PrivateExample AIzaPrivateExample
        """
        #expect(VocabularyExtractor.terms(in: text) == ["Zoë", "gRPC", "get_item_page", "OpenAI"])
    }

    @Test func limitsBothAutomaticAndTotalVocabulary() {
        let labels = (1...100).map { "Code" + String(repeating: "a", count: $0 / 10) + "B" + String(repeating: "b", count: $0 % 10) }
        var preferences = GeminiPreferences(useWindow: true)
        #expect(preferences.vocabulary(window: labels).window == Array(labels.prefix(80)))
        preferences.dictionary = (1...999).map { "Item \($0)" }.joined(separator: ", ")
        let terms = preferences.vocabulary(window: labels).terms
        #expect(terms.count == 1_000)
        #expect(terms.last == labels.first)
        preferences.useField = true
        let context = preferences.vocabulary(field: "Richard", window: labels)
        #expect(context.field == ["Richard"])
        #expect(context.window == [])
        #expect(context.terms.count == 1_000)
    }

    @Test func persistsUserPreferencesOnly() {
        let suite = "VoiceBarDictateTests.vocabulary.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, loadsDotEnv: false)
        #expect(store.geminiPreferences == GeminiPreferences())
        store.geminiPreferences = GeminiPreferences(dictionary: " gRPC, VoiceBar \nGRPC", useField: true, smart: true)
        #expect(store.geminiPreferences.vocabulary(field: "EphemeralName").terms.last == "EphemeralName")
        let reopened = SettingsStore(defaults: defaults, loadsDotEnv: false)
        #expect(reopened.geminiPreferences == GeminiPreferences(dictionary: "gRPC\nVoiceBar", useField: true, smart: true))
    }

    @Test func nearbyRangeIsBoundedAtBothEndsOfDocument() throws {
        let middle = try #require(DictationContext.nearbyRange(selection: CFRange(location: 5_000, length: 0), length: 9_000))
        #expect(middle.location == 3_800 && middle.length == 2_000)
        let end = try #require(DictationContext.nearbyRange(selection: CFRange(location: 42, length: 0), length: 42))
        #expect(end.location == 0 && end.length == 42)
        #expect(DictationContext.nearbyRange(selection: CFRange(location: -1, length: 0), length: 20) == nil)
        #expect(DictationContext.nearbyRange(selection: CFRange(location: 21, length: 0), length: 20) == nil)
    }

    @Test func noTargetFallsBackToPersonalDictionary() async {
        let preferences = GeminiPreferences(dictionary: "PostgreSQL", useField: true, useWindow: true)
        let context = await DictationContext.vocabulary(for: preferences, pid: nil)
        #expect(context == GeminiVocabulary(dictionary: ["PostgreSQL"], field: [], window: []))
    }
}
