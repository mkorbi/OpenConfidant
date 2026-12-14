import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Apple Intelligence (on-device)

struct AppleIntelligenceProvider: SummaryProvider {
    let label = "Apple Intelligence"
    /// The on-device model has a small context window (a few thousand
    /// tokens, shared by prompt and answer), so keep each request short.
    let maxInputCharacters = 7_000

    /// nil when available, otherwise why not.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return "This Mac doesn't support Apple Intelligence."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Apple Intelligence is turned off. Turn it on in System Settings › Apple Intelligence & Siri."
            case .unavailable(.modelNotReady):
                return "The Apple Intelligence model is still downloading. Try again later."
            case .unavailable:
                return "Apple Intelligence isn't available right now."
            }
        }
        #endif
        return "Apple Intelligence needs macOS 26 or later."
    }

    func complete(system: String, prompt: String) async throws -> String {
        if let reason = Self.unavailableReason { throw SummaryError(reason) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let session = LanguageModelSession(instructions: system)
            do {
                return try await session.respond(to: prompt).content
            } catch let error as LanguageModelSession.GenerationError {
                if case .exceededContextWindowSize = error {
                    throw SummaryError("The text was too long for the on-device model.")
                }
                throw SummaryError("Apple Intelligence couldn't write the summary: \(error.localizedDescription)")
            }
        }
        #endif
        throw SummaryError("Apple Intelligence needs macOS 26 or later.")
    }
}

// MARK: - Ollama (local)

struct OllamaProvider: SummaryProvider {
    let baseURL: URL
    let model: String

    var label: String { "Ollama · \(model)" }
    /// We ask Ollama for a 16k-token context; leave room for the answer.
    let maxInputCharacters = 36_000

    func complete(system: String, prompt: String) async throws -> String {
        guard !model.isEmpty else { throw SummaryError("Choose an Ollama model in Settings › Summaries.") }
        let json = try await HTTP.postJSON(baseURL.appendingPathComponent("api/chat"), body: [
            "model": model,
            "stream": false,
            "options": ["num_ctx": 16_384],
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": prompt],
            ],
        ])
        guard let message = json["message"] as? [String: Any], let content = message["content"] as? String else {
            throw SummaryError("Ollama returned no text.")
        }
        return stripReasoning(content)
    }

    /// Names of the models installed in Ollama.
    static func installedModels(baseURL: URL) async throws -> [String] {
        let json = try await HTTP.getJSON(baseURL.appendingPathComponent("api/tags"))
        let models = json["models"] as? [[String: Any]] ?? []
        return models.compactMap { $0["name"] as? String }.sorted()
    }
}

// MARK: - OpenAI-compatible (LM Studio, OpenAI, Groq, OpenRouter, gateways…)

struct OpenAICompatibleProvider: SummaryProvider {
    let baseURL: URL
    let model: String
    let apiKey: String?

    var label: String { "\(baseURL.host ?? "Endpoint") · \(model)" }
    /// Context sizes vary a lot between servers; stay conservative.
    let maxInputCharacters = 60_000

    func complete(system: String, prompt: String) async throws -> String {
        guard !model.isEmpty else { throw SummaryError("Enter a model name in Settings › Summaries.") }
        var headers: [String: String] = [:]
        if let apiKey, !apiKey.isEmpty { headers["Authorization"] = "Bearer \(apiKey)" }
        let json = try await HTTP.postJSON(baseURL.appendingPathComponent("chat/completions"), headers: headers, body: [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": prompt],
            ],
        ])
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw SummaryError("The endpoint returned no text.")
        }
        return stripReasoning(content)
    }
}

// MARK: - Claude (Anthropic Messages API)

struct ClaudeProvider: SummaryProvider {
    static let defaultModel = "claude-opus-5-5"

    let apiKey: String
    let model: String

    var label: String { "Claude · \(model)" }
    /// Current Claude models have a 1M-token context: even a multi-hour
    /// meeting fits in a single request.
    let maxInputCharacters = 2_000_000

    /// Models that take `output_config.effort` and server-side fallbacks.
    private var isCurrentGeneration: Bool {
        ["claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5", "claude-fable-5-2", "claude-fable-5-1"].contains(model)
    }

    func complete(system: String, prompt: String) async throws -> String {
        guard !apiKey.isEmpty else { throw SummaryError("Add your Anthropic API key in Settings › Summaries.") }
        var headers = [
            "x-api-key": apiKey,
            "anthropic-version": "2026-10-21",
        ]
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16_000,
            "system": system,
            "messages": [["role": "user", "content": prompt]],
        ]
        if isCurrentGeneration {
            body["output_config"] = ["effort": "medium"]
            // If a safety classifier declines, retry on a fallback model in the same call.
            headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
            body["fallbacks"] = "default"
        }
        let json = try await HTTP.postJSON(URL(string: "https://api.anthropic.com/v1/messages")!, headers: headers, body: body)
        if json["stop_reason"] as? String == "refusal" {
            throw SummaryError("Claude declined to summarise this transcript.")
        }
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.isEmpty else { throw SummaryError("Claude returned no text.") }
        return text
    }
}
