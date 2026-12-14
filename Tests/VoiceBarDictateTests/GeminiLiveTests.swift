import AVFoundation
import Foundation
import Testing
@testable import VoiceBarDictate

@Suite("Gemini Live")
@MainActor
struct GeminiLiveTests {
    @Test func inspectorRemembersExpansionAndClearsTermsBetweenRecordings() {
        let suite = "VoiceBarDictateTests.inspector.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func makeModel() -> RecordingOverlayModel {
            let store = SettingsStore(defaults: defaults, loadsDotEnv: false)
            return RecordingOverlayModel(inspectorExpanded: store.contextInspectorExpanded) {
                store.contextInspectorExpanded = $0
            }
        }

        let model = makeModel()
        let hints = ListeningHints(releaseToInsert: false, capturesKeys: true)
        model.phase = .listening(startedAt: Date(), hints: hints, isGemini: true)
        #expect(model.showsInspector)
        #expect(!model.inspectorExpanded)
        model.sentVocabulary = GeminiVocabulary(window: ["Richard"])
        model.inspectorExpanded.toggle()
        model.phase = .transcribing(engineName: "Gemini")
        #expect(!model.showsInspector)
        #expect(model.sentVocabulary == nil)
        model.phase = .listening(startedAt: Date(), hints: hints)
        #expect(!model.showsInspector)
        model.phase = .listening(startedAt: Date(), hints: hints, isGemini: true)
        #expect(model.sentVocabulary == nil)
        #expect(model.inspectorExpanded)
        model.phase = .hidden
        #expect(!model.showsInspector)

        let reopened = makeModel()
        reopened.phase = .listening(startedAt: Date(), hints: hints, isGemini: true)
        #expect(reopened.inspectorExpanded)
        #expect(reopened.sentVocabulary == nil)
        reopened.sentVocabulary = GeminiVocabulary()
        reopened.inspectorExpanded.toggle()
        reopened.phase = .hidden
        #expect(!makeModel().inspectorExpanded)
    }

    @Test func setupUsesManualTurnsAndKeepsKeyOutOfURL() throws {
        let request = GeminiLiveWire.request(apiKey: "test-key")
        #expect(request.url?.absoluteString == "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-key")

        for (language, codes) in [(" en_GB ", ["en-GB"]), ("  ", [])] {
            let data = Data(try GeminiLiveWire.setup(language).utf8)
            let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let setup = try #require(root["setup"] as? [String: Any])
            #expect(setup["model"] as? String == "models/gemini-transcribe-live-1")
            #expect(setup["generationConfig"] as? [String: [String]] == ["responseModalities": ["TEXT"]])
            #expect(setup["realtimeInputConfig"] as? [String: [String: Bool]] == ["automaticActivityDetection": ["disabled": true]])
            #expect(setup["inputAudioTranscription"] as? [String: [String]] == ["languageCodes": codes])
        }
    }

    @Test func smartModeReplacesPriorTextAndSendsOnlyVocabulary() async throws {
        let socket = TestSocket()
        socket.earlyFinal = #"{"serverContent":{"inputTranscription":{"text":"Earlier draft"}}}"#
        let session = GeminiLiveTranscription(socket: socket, language: "en-GB")
        let preview = AsyncStream.makeStream(of: String.self)
        let context = GeminiVocabulary(dictionary: ["New York"], field: ["PostgreSQL"], window: ["Richard"])
        var reviewed: GeminiVocabulary?
        _ = try session.start(
            inputFormat: inputFormat,
            smart: true,
            vocabulary: { context },
            onVocabularySent: { reviewed = $0 },
            onUpdate: { preview.continuation.yield($0) },
            onFailure: { _ in Issue.record("Unexpected failure") }
        )
        for await update in preview.stream where update == "Earlier draft" { break }
        let final = try await session.finish()
        #expect(final == "Check PostgreSQL.")
        #expect(reviewed == context)
        let setup = try #require(socket.sent.first)
        let root = try #require(JSONSerialization.jsonObject(with: Data(setup.utf8)) as? [String: [String: Any]])
        let config = try #require(root["setup"]?["inputAudioTranscription"] as? [String: Any])
        #expect(config["mode"] as? String == "SMART")
        #expect(config["customVocabulary"] as? [String] == reviewed?.terms)
        #expect(config.keys.sorted() == ["customVocabulary", "languageCodes", "mode"])
        #expect(config["languageCodes"] as? [String] == ["en-GB"])
        #expect(config["sourceText"] == nil)
    }

    @Test func failedSetupSendDoesNotReportVocabulary() async throws {
        let socket = TestSocket()
        socket.close()
        let session = GeminiLiveTranscription(socket: socket, language: "")
        _ = try session.start(
            inputFormat: inputFormat,
            vocabulary: { GeminiVocabulary(field: ["PostgreSQL"]) },
            onVocabularySent: { _ in Issue.record("Unsent vocabulary was reported") },
            onUpdate: { _ in },
            onFailure: { _ in }
        )
        await #expect(throws: GeminiError.self) { try await session.finish() }
        #expect(socket.sent.isEmpty)
    }

    @Test func quickStopDrainsBufferedAudioAndOnlyReturnsFinalText() async throws {
        let socket = TestSocket()
        let session = GeminiLiveTranscription(socket: socket, language: "")
        var updates: [String] = []
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let handler = try session.start(
            inputFormat: format,
            onUpdate: { updates.append($0) },
            onFailure: { _ in Issue.record("Unexpected stream failure") }
        )
        // Both buffers arrive before the server acknowledges setup.
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
        buffer.frameLength = 4_800
        for channel in 0..<2 {
            buffer.floatChannelData![channel].initialize(repeating: 0.25, count: 4_800)
        }
        handler(buffer)
        handler(buffer)
        let final = try await session.finish()
        #expect(final == "Check PostgreSQL.")
        #expect(updates == ["Check post", "Check Postgres"])
        #expect(socket.closed)
        try #require(socket.sent.count == 5)
        #expect(socket.sent[0] == (try GeminiLiveWire.setup("")))
        #expect(socket.sent[1] == GeminiLiveWire.start)
        #expect(socket.sent[4] == GeminiLiveWire.end)

        var pcm = Data()
        for frame in socket.sent[2...3] {
            let payload = try #require(JSONSerialization.jsonObject(with: Data(frame.utf8)) as? [String: [String: [String: String]]])
            let audio = try #require(payload["realtimeInput"]?["audio"])
            #expect(audio["mimeType"] == "audio/pcm;rate=16000")
            let bytes = try #require(Data(base64Encoded: audio["data"] ?? ""))
            if pcm.isEmpty { #expect(bytes.count == 3_200) }
            pcm.append(bytes)
        }
        // 200 ms at 16 kHz, allowing for the resampler's startup latency.
        try #require((6_000...6_400).contains(pcm.count))
        let sample = Int(pcm[1_000]) + 256 * Int(pcm[1_001])
        #expect(abs(sample - 8_192) < 4)
    }

    @Test func silenceDoesNotPasteAPreview() async throws {
        let socket = TestSocket()
        socket.finalMessage = #"{"serverContent":{"inputTranscription":{}}}"#
        let session = GeminiLiveTranscription(socket: socket, language: "")
        _ = try session.start(inputFormat: inputFormat, onUpdate: { _ in }, onFailure: { _ in })
        let result = try await session.finish()
        #expect(result.isEmpty)
    }

    @Test func cancelDiscardsAudioAndClosesSocket() async throws {
        let socket = TestSocket()
        let session = GeminiLiveTranscription(socket: socket, language: "")
        _ = try session.start(inputFormat: inputFormat, onUpdate: { _ in Issue.record("Late update") },
                              onFailure: { _ in Issue.record("Cancelled session reported a failure") })
        await session.cancel()
        #expect(socket.closed)
        #expect(!socket.sent.contains(GeminiLiveWire.end))
    }

    @Test func canCancelAfterSeeingPreviewWhileWaitingForFinal() async throws {
        let socket = TestSocket()
        socket.finalMessage = nil
        let session = GeminiLiveTranscription(socket: socket, language: "")
        let preview = AsyncStream.makeStream(of: String.self)
        _ = try session.start(
            inputFormat: inputFormat,
            onUpdate: { preview.continuation.yield($0) },
            onFailure: { _ in Issue.record("Cancellation should be silent") }
        )
        var updates = preview.stream.makeAsyncIterator()
        let partial = await updates.next()
        #expect(partial == "Check post")
        #expect(!socket.sent.contains(GeminiLiveWire.end))

        let finishing = Task { try await session.finish() }
        for await _ in socket.ended.stream { break }
        finishing.cancel()
        do {
            _ = try await finishing.value
            Issue.record("Should not paste after cancellation")
        } catch {
            #expect(error is CancellationError)
        }
        #expect(socket.closed)
    }

    @Test func rejectsSetupErrorsWithoutEchoingServerData() async throws {
        let socket = TestSocket()
        socket.setupMessage = #"{"error":{"code":403,"message":"private information"}}"#
        let session = GeminiLiveTranscription(socket: socket, language: "")
        var failure: GeminiError?
        _ = try session.start(inputFormat: inputFormat, onUpdate: { _ in }, onFailure: { failure = $0 })
        do {
            _ = try await session.finish()
            Issue.record("Expected an error")
        } catch {
            #expect(error as? GeminiError == .requestFailed(403))
            #expect(!error.localizedDescription.contains("private information"))
        }
        #expect(failure == .requestFailed(403))
        #expect(socket.closed)
        #expect(socket.sent.count == 1)
    }

    @Test func geminiEnginePersistsWithoutChangingOpenAISettings() {
        let suite = "VoiceBarDictateTests.gemini.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, loadsDotEnv: false)
        #expect(store.model == .gptTranscribe)
        store.openAIModelID = "custom"
        store.apiBaseURL = "https://eu.api.openai.com"
        store.model = .gemini
        let reopened = SettingsStore(defaults: defaults, loadsDotEnv: false)
        #expect(reopened.model == .gemini)
        #expect(!reopened.isUsingDotEnvGeminiKey)
        #expect(reopened.migratedLegacyModelID == nil)
        #expect(reopened.openAIModelID == "custom")
        #expect(reopened.apiBaseURL == "https://eu.api.openai.com")
    }

    private var inputFormat: AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    }
}

@MainActor
private final class TestSocket: GeminiSocket {
    private let messages = AsyncStream.makeStream(of: Data.self)
    let ended = AsyncStream.makeStream(of: Void.self)
    private(set) var sent: [String] = []
    private(set) var closed = false
    var setupMessage = #"{"setupComplete":{}}"#
    var earlyFinal: String?
    var finalMessage: String? = #"{"serverContent":{"inputTranscription":{"text":"Check PostgreSQL."}}}"#

    func send(_ text: String) async throws {
        guard !closed else { throw CancellationError() }
        sent.append(text)
        if sent.count == 1 {
            messages.continuation.yield(Data(setupMessage.utf8))
        } else if text == GeminiLiveWire.start {
            messages.continuation.yield(Data(#"{"serverContent":{"interimInputTranscription":{"text":"Check post"}}}"#.utf8))
            messages.continuation.yield(Data(#"{"serverContent":{"interimInputTranscription":{"text":"Check Postgres"}}}"#.utf8))
            if let earlyFinal { messages.continuation.yield(Data(earlyFinal.utf8)) }
        } else if text == GeminiLiveWire.end {
            ended.continuation.yield(())
            messages.continuation.yield(Data(#"{"serverContent":{"turnComplete":true}}"#.utf8))
            if let finalMessage { messages.continuation.yield(Data(finalMessage.utf8)) }
        }
    }

    func receive() async throws -> Data {
        for await message in messages.stream { return message }
        throw GeminiError.connectionLost
    }

    func close() {
        closed = true
        ended.continuation.finish()
        messages.continuation.finish()
    }
}
