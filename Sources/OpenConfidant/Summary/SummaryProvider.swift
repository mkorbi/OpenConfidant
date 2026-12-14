import Foundation

/// Which model writes meeting summaries.
enum SummaryProviderKind: String, CaseIterable, Identifiable, Codable {
    case appleIntelligence
    case ollama
    case openAICompatible
    case claude

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleIntelligence: return "Apple Intelligence (on-device)"
        case .ollama:            return "Ollama (local)"
        case .openAICompatible:  return "OpenAI-compatible endpoint"
        case .claude:            return "Claude (Anthropic API)"
        }
    }

    /// Whether the transcript is sent off this Mac.
    var sendsTranscriptOffDevice: Bool? {
        switch self {
        case .appleIntelligence, .ollama: return false
        case .claude:                     return true
        case .openAICompatible:           return nil // depends on the URL
        }
    }

    /// Keychain account for this provider's API key.
    var keychainAccount: String { "summary-api-key.\(rawValue)" }
}

/// A language model that turns a prompt into text.
protocol SummaryProvider {
    /// Shown with the summary, e.g. "Claude · claude-opus-5-5".
    var label: String { get }
    /// How much transcript fits in one request (prompt included). Longer
    /// meetings are summarised in parts and combined.
    var maxInputCharacters: Int { get }
    func complete(system: String, prompt: String) async throws -> String
}

struct SummaryError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - HTTP helpers

enum HTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 1800 // local models can take many minutes on long input
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config)
    }()

    static func postJSON(_ url: URL, headers: [String: String] = [:], body: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request)
    }

    static func getJSON(_ url: URL, headers: [String: String] = [:]) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try await send(request)
    }

    private static func send(_ request: URLRequest) async throws -> [String: Any] {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SummaryError("Couldn't reach \(request.url?.host ?? "the server"): \(error.localizedDescription)")
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw SummaryError("The server returned an error (HTTP \(status)): \(errorMessage(json) ?? String(decoding: data.prefix(300), as: UTF8.self))")
        }
        guard let json else { throw SummaryError("The server's reply wasn't valid JSON.") }
        return json
    }

    /// The error text from common API error shapes.
    private static func errorMessage(_ json: [String: Any]?) -> String? {
        if let error = json?["error"] as? [String: Any] { return error["message"] as? String }
        return json?["error"] as? String
    }
}

/// Remove reasoning blocks some local models put before their answer.
func stripReasoning(_ text: String) -> String {
    text.replacingOccurrences(of: "(?s)<think>.*?</think>", with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}
