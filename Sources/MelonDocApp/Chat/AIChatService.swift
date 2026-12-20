import Foundation

struct AIModelSettings: Equatable, Codable {
    var baseURL: String
    var apiKey: String
    var model: String
    var customCLICommand: String

    static let `default` = AIModelSettings(
        baseURL: "https://api.openai.com/v1",
        apiKey: "",
        model: "gpt-4o-mini",
        customCLICommand: ""
    )

    var isAPIConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isCLIConfigured: Bool {
        !customCLICommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var displayBadge: String {
        if isAPIConfigured {
            return model
        }
        if isCLIConfigured {
            return "本地 CLI Agent"
        }
        return "本地知识库模式"
    }
}

enum AIChatServiceError: Error, LocalizedError {
    case invalidURL(String)
    case httpError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "无效的 API 地址：\(url)"
        case .httpError(let code, let body):
            return "API 请求失败 (HTTP \(code))：\(body)"
        }
    }
}

/// OpenAI-compatible SSE streaming client using native URLSession (zero external dependencies).
enum AIChatService {
    struct WireMessage: Encodable {
        let role: String
        let content: String
    }

    private struct StreamRequest: Encodable {
        let model: String
        let messages: [WireMessage]
        let stream: Bool
        let temperature: Double
    }

    private struct StreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
            }
            let delta: Delta?
        }
        let choices: [Choice]?
    }

    static func streamCompletion(
        settings: AIModelSettings,
        systemPrompt: String,
        history: [(role: String, content: String)],
        onToken: @escaping @Sendable (String) async -> Void
    ) async throws {
        let trimmedBase = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpointString: String
        if trimmedBase.hasSuffix("/chat/completions") {
            endpointString = trimmedBase
        } else if trimmedBase.hasSuffix("/") {
            endpointString = "\(trimmedBase)chat/completions"
        } else {
            endpointString = "\(trimmedBase)/chat/completions"
        }

        guard let url = URL(string: endpointString) else {
            throw AIChatServiceError.invalidURL(endpointString)
        }

        var wireMessages: [WireMessage] = []
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            wireMessages.append(WireMessage(role: "system", content: systemPrompt))
        }
        for item in history {
            wireMessages.append(WireMessage(role: item.role, content: item.content))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60

        let payload = StreamRequest(
            model: settings.model.trimmingCharacters(in: .whitespacesAndNewlines),
            messages: wireMessages,
            stream: true,
            temperature: 0.3
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            var errBody = ""
            for try await line in bytes.lines {
                errBody += line
                if errBody.count > 400 { break }
            }
            throw AIChatServiceError.httpError(http.statusCode, errBody)
        }

        let decoder = JSONDecoder()
        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else { continue }
            let dataPart = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if dataPart == "[DONE]" { break }
            guard let jsonData = dataPart.data(using: .utf8),
                  let chunk = try? decoder.decode(StreamChunk.self, from: jsonData),
                  let delta = chunk.choices?.first?.delta?.content,
                  !delta.isEmpty
            else { continue }
            await onToken(delta)
        }
    }
}
