import AVFoundation
import Foundation

/// One manually delimited speech turn per dictation, including pauses.
enum GeminiLiveWire {
    static let start = #"{"realtimeInput":{"activityStart":{}}}"#
    static let end = #"{"realtimeInput":{"activityEnd":{}}}"#

    static func request(apiKey: String) -> URLRequest {
        let url = URL(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")!
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    static func setup(_ language: String, vocabulary: [String] = [], smart: Bool = false) throws -> String {
        let tag = language.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: "-")
        var transcription: [String: Any] = ["languageCodes": tag.isEmpty ? [] : [tag]]
        if !vocabulary.isEmpty { transcription["customVocabulary"] = vocabulary }
        if smart { transcription["mode"] = "SMART" }
        let setup: [String: Any] = [
            "model": "models/gemini-transcribe-live-1",
            "generationConfig": ["responseModalities": ["TEXT"]],
            "realtimeInputConfig": ["automaticActivityDetection": ["disabled": true]],
            "inputAudioTranscription": transcription
        ]
        return String(decoding: try JSONSerialization.data(withJSONObject: ["setup": setup], options: .sortedKeys), as: UTF8.self)
    }

    static func audio(_ data: Data) -> String {
        #"{"realtimeInput":{"audio":{"mimeType":"audio/pcm;rate=16000","data":"\#(data.base64EncodedString())"}}}"#
    }

    struct Message: Decodable {
        struct Content: Decodable {
            struct Transcript: Decodable { let text: String? }
            let interimInputTranscription: Transcript?
            let inputTranscription: Transcript?
        }
        struct Setup: Decodable {}
        struct Failure: Decodable { let code: Int? }
        let setupComplete: Setup?
        let serverContent: Content?
        let error: Failure?
    }

    static func decode(_ data: Data) throws -> Message {
        guard let message = try? JSONDecoder().decode(Message.self, from: data) else {
            throw GeminiError.invalidResponse
        }
        if let error = message.error { throw GeminiError.requestFailed(error.code ?? 400) }
        return message
    }
}

@MainActor
protocol GeminiSocket: AnyObject {
    func send(_ text: String) async throws
    func receive() async throws -> Data
    func close()
}

@MainActor
private final class LiveSocket: GeminiSocket {
    let task: URLSessionWebSocketTask

    init(apiKey: String) {
        task = URLSession.shared.webSocketTask(with: GeminiLiveWire.request(apiKey: apiKey))
        task.resume()
    }

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func receive() async throws -> Data {
        switch try await task.receive() {
        case .data(let data): return data
        case .string(let string): return Data(string.utf8)
        @unknown default: throw GeminiError.invalidResponse
        }
    }

    func close() {
        task.cancel(with: .goingAway, reason: nil)
    }
}

@MainActor
final class GeminiLiveTranscription: LiveTranscriptionSession {
    private let socket: any GeminiSocket
    private let language: String
    private let audio = AsyncThrowingStream.makeStream(of: Data.self, bufferingPolicy: .bufferingOldest(128))
    private var sender: Task<Void, Never>?
    private var receiver: Task<String, Error>?
    private var setupTimeout: Task<Void, Never>?
    private var failure: GeminiError?
    private var sentEnd = false

    init(socket: any GeminiSocket, language: String) {
        self.socket = socket
        self.language = language
    }

    convenience init(apiKey: String, language: String) {
        self.init(socket: LiveSocket(apiKey: apiKey), language: language)
    }

    func start(
        inputFormat: AVAudioFormat,
        smart: Bool = false,
        vocabulary: @escaping @MainActor () async -> GeminiVocabulary = { GeminiVocabulary() },
        onVocabularySent: @escaping @MainActor (GeminiVocabulary) -> Void = { _ in },
        onUpdate: @escaping @MainActor (String) -> Void,
        onFailure: @escaping @MainActor (GeminiError) -> Void
    ) throws -> RecordingSink.BufferHandler {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let converter = PCMConverter(from: inputFormat, to: format) else {
            socket.close()
            throw RecorderError.unsupportedInputFormat
        }
        setupTimeout = makeTimeout()
        receiver = Task {
            defer { close() }
            do {
                // The audio stream buffers the first words during the Accessibility read and handshake.
                let context = await vocabulary()
                try Task.checkCancellation()
                try await socket.send(GeminiLiveWire.setup(language, vocabulary: context.terms, smart: smart))
                try Task.checkCancellation()
                onVocabularySent(context)
                let setup = try await GeminiLiveWire.decode(socket.receive())
                guard setup.setupComplete != nil else { throw GeminiError.invalidResponse }
                try Task.checkCancellation()
                setupTimeout?.cancel()
                sender = Task { await sendAudio() }
                return try await receiveTranscript(smart: smart, onUpdate)
            } catch {
                if Task.isCancelled { throw CancellationError() }
                let reason = failure ?? (error as? GeminiError) ?? .connectionLost
                onFailure(reason)
                throw reason
            }
        }
        return Self.makeHandler(converter: converter, continuation: audio.continuation)
    }

    // Conversion is serialized by RecordingSink. Only owned PCM bytes cross the audio thread.
    nonisolated private static func makeHandler(
        converter: PCMConverter,
        continuation: AsyncThrowingStream<Data, Error>.Continuation
    ) -> RecordingSink.BufferHandler {
        { buffer in
            guard let output = converter.convert(buffer), let samples = output.int16ChannelData else { return }
            let bytes = Data(bytes: samples[0], count: Int(output.frameLength) * MemoryLayout<Int16>.size)
            if case .dropped = continuation.yield(bytes) {
                continuation.finish(throwing: GeminiError.connectionLost)
            }
        }
    }

    private func sendAudio() async {
        do {
            try Task.checkCancellation()
            try await socket.send(GeminiLiveWire.start)
            // Tap sizes vary by device. Send 100 ms of mono 16-bit PCM per message.
            let packetBytes = 1_600 * MemoryLayout<Int16>.size
            var pending = Data()
            for try await chunk in audio.stream {
                pending.append(chunk)
                while pending.count >= packetBytes {
                    try Task.checkCancellation()
                    try await socket.send(GeminiLiveWire.audio(pending.prefix(packetBytes)))
                    pending.removeFirst(packetBytes)
                }
            }
            if !pending.isEmpty {
                try Task.checkCancellation()
                try await socket.send(GeminiLiveWire.audio(pending))
            }
            try Task.checkCancellation()
            sentEnd = true
            try await socket.send(GeminiLiveWire.end)
        } catch {
            if !Task.isCancelled {
                failure = failure ?? .connectionLost
                socket.close()
            }
        }
    }

    private func receiveTranscript(smart: Bool, _ onUpdate: (String) -> Void) async throws -> String {
        var committed = ""
        while true {
            let message = try await GeminiLiveWire.decode(socket.receive())
            try Task.checkCancellation()
            guard let content = message.serverContent else { continue }
            if let final = content.inputTranscription {
                // Smart returns a complete replacement, including an empty result after a deletion.
                let text = final.text ?? ""
                committed = smart ? text : committed + text
                // Input transcription is independent of turnComplete, which may arrive first.
                // Manual activity detection makes activityEnd the end of this single turn.
                if sentEnd { return committed }
                onUpdate(committed)
            } else if let partial = content.interimInputTranscription?.text {
                onUpdate(committed + partial)
            }
        }
    }

    private func makeTimeout() -> Task<Void, Never> {
        Task {
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            failure = .timedOut
            socket.close()
        }
    }

    private func close() {
        audio.continuation.finish()
        setupTimeout?.cancel()
        sender?.cancel()
        socket.close()
    }

    func finish() async throws -> String {
        guard let receiver else { throw GeminiError.invalidResponse }
        audio.continuation.finish()
        let finalTimeout = makeTimeout()
        defer { finalTimeout.cancel() }
        return try await withTaskCancellationHandler {
            try await receiver.value
        } onCancel: {
            Task { await self.cancel() }
        }
    }

    func cancel() async {
        receiver?.cancel()
        close()
    }
}

enum GeminiError: LocalizedError, Equatable {
    case invalidResponse
    case requestFailed(Int)
    case connectionLost
    case timedOut

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Gemini did not return a complete transcript. Try again."
        case .requestFailed(401), .requestFailed(403):
            return "Check your Gemini API key in Settings and model access in Google AI Studio."
        case .requestFailed(400):
            return "Gemini rejected the request. Check your language and dictionary in Settings."
        case .requestFailed(429):
            return "Gemini quota exceeded. Check your limits in Google AI Studio or try again later."
        case .requestFailed(let status):
            return "Gemini request failed (code \(status)). Try again later."
        case .connectionLost:
            return "Gemini Live disconnected. Check your connection and Gemini API key, then try again."
        case .timedOut:
            return "Gemini Live timed out. Check your connection and try again."
        }
    }
}
