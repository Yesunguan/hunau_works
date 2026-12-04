import Foundation

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(timeoutSeconds: TimeInterval = 30) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = timeoutSeconds + 15
        self.session = URLSession(configuration: config)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DeepSeekError.networkError("服务器响应格式无效")
        }
        return (data, http)
    }
}

public enum DeepSeekError: Error, LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case invalidAPIKey
    case insufficientBalance
    case rateLimited
    case serverUnavailable(statusCode: Int)
    case apiError(statusCode: Int, message: String)
    case timeout
    case networkError(String)
    case emptyOrUnparseableResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "还没有配置 DeepSeek API Key，请先到设置中填写。"
        case .invalidAPIKey:
            return "DeepSeek API Key 无效或已过期，请到设置中检查。"
        case .insufficientBalance:
            return "DeepSeek 账户余额不足，请检查账号额度。"
        case .rateLimited:
            return "请求过于频繁，请稍后重试。"
        case let .serverUnavailable(code):
            return "DeepSeek 服务暂时不可用（HTTP \(code)），请稍后重试。"
        case let .apiError(code, msg):
            return "请求失败（HTTP \(code)）：\(msg)"
        case .timeout:
            return "请求超时（超过 30 秒），请检查网络后重试。"
        case let .networkError(detail):
            return "网络连接失败：\(detail)"
        case .emptyOrUnparseableResponse:
            return "DeepSeek 没有返回有效结构化内容，可以换个说法再试。"
        }
    }

    public var shouldOpenSettings: Bool {
        switch self {
        case .missingAPIKey, .invalidAPIKey, .insufficientBalance:
            return true
        default:
            return false
        }
    }
}

public struct DeepSeekClient: Sendable {
    public static let defaultEndpoint = URL(string: "https://api.deepseek.com/chat/completions")!

    private let endpoint: URL
    private let transport: any HTTPTransport

    public init(
        endpoint: URL = DeepSeekClient.defaultEndpoint,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.endpoint = endpoint
        self.transport = transport
    }

    public func testConnection(
        apiKey: String,
        model: DeepSeekModelOption = .flash
    ) async throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw DeepSeekError.missingAPIKey
        }

        let reqBody = ChatCompletionRequest(
            model: model.rawValue,
            messages: [
                .init(role: "user", content: "Reply with OK.")
            ],
            response_format: nil,
            thinking: .init(type: "disabled"),
            max_tokens: 8,
            stream: false,
            temperature: 0
        )
        _ = try await executeChatRequest(apiKey: key, body: reqBody)
    }

    public func parsePlan(
        apiKey: String,
        userInput: String,
        model: DeepSeekModelOption,
        enableThinking: Bool,
        focusHint: AIPlanFocusHint = .balanced,
        courses: [Course],
        existingItems: [HomeworkItem],
        existingSchedule: [ScheduleEntry],
        scheduleSettings: ScheduleSettings,
        notificationsMuted: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) async throws -> AIPlanDraft {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw DeepSeekError.missingAPIKey
        }

        let prompts = AIPlanPromptBuilder.build(
            userInput: userInput,
            focusHint: focusHint,
            courses: courses,
            existingItems: existingItems,
            existingSchedule: existingSchedule,
            scheduleSettings: scheduleSettings,
            now: now,
            calendar: calendar
        )

        let reqBody = ChatCompletionRequest(
            model: model.rawValue,
            messages: [
                .init(role: "system", content: prompts.systemPrompt),
                .init(role: "user", content: prompts.userPrompt)
            ],
            response_format: .init(type: "json_object"),
            thinking: .init(type: enableThinking ? "enabled" : "disabled"),
            max_tokens: enableThinking ? 4096 : 2560,
            stream: false,
            temperature: enableThinking ? nil : 0.1
        )

        // Per DeepSeek JSON Output docs, API may occasionally emit blank whitespace when output fails JSON recognition;
        // perform one automatic retry before surfacing emptyOrUnparseableResponse.
        for attempt in 0..<2 {
            try Task.checkCancellation()
            let content = try await executeChatRequest(apiKey: key, body: reqBody)
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                do {
                    return try AIPlanValidator.validate(
                        rawJSON: trimmed,
                        originalInput: userInput,
                        courses: courses,
                        existingItems: existingItems,
                        existingSchedule: existingSchedule,
                        scheduleSettings: scheduleSettings,
                        referenceIndex: prompts.referenceIndex,
                        notificationsMuted: notificationsMuted,
                        now: now,
                        calendar: calendar
                    )
                } catch {
                    if attempt == 0 { continue }
                    throw DeepSeekError.emptyOrUnparseableResponse
                }
            }
            if attempt == 1 {
                throw DeepSeekError.emptyOrUnparseableResponse
            }
        }

        throw DeepSeekError.emptyOrUnparseableResponse
    }

    // MARK: - Private HTTP Execution

    private func executeChatRequest(
        apiKey: String,
        body: ChatCompletionRequest
    ) async throws -> String {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let http: HTTPURLResponse
        do {
            (data, http) = try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let err as DeepSeekError {
            throw err
        } catch let urlErr as URLError {
            if urlErr.code == .cancelled {
                throw CancellationError()
            } else if urlErr.code == .timedOut {
                throw DeepSeekError.timeout
            } else {
                throw DeepSeekError.networkError(urlErr.localizedDescription)
            }
        } catch {
            throw DeepSeekError.networkError(error.localizedDescription)
        }

        switch http.statusCode {
        case 200...299:
            break
        case 401:
            throw DeepSeekError.invalidAPIKey
        case 402:
            throw DeepSeekError.insufficientBalance
        case 429:
            throw DeepSeekError.rateLimited
        case 500...599:
            throw DeepSeekError.serverUnavailable(statusCode: http.statusCode)
        default:
            let errMsg = Self.extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw DeepSeekError.apiError(statusCode: http.statusCode, message: errMsg)
        }

        do {
            let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            return decoded.choices.first?.message.content ?? ""
        } catch {
            throw DeepSeekError.emptyOrUnparseableResponse
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data),
           let msg = envelope.error?.message, !msg.isEmpty {
            return msg
        }
        return nil
    }
}

// MARK: - Wire Payloads

private struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct ResponseFormat: Encodable {
        let type: String
    }

    struct ThinkingConfig: Encodable {
        let type: String
    }

    let model: String
    let messages: [Message]
    let response_format: ResponseFormat?
    let thinking: ThinkingConfig
    let max_tokens: Int
    let stream: Bool
    let temperature: Double?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(model, forKey: .model)
        try c.encode(messages, forKey: .messages)
        try c.encodeIfPresent(response_format, forKey: .response_format)
        try c.encode(thinking, forKey: .thinking)
        try c.encode(max_tokens, forKey: .max_tokens)
        try c.encode(stream, forKey: .stream)
        try c.encodeIfPresent(temperature, forKey: .temperature)
    }

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case response_format
        case thinking
        case max_tokens
        case stream
        case temperature
    }
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}

private struct APIErrorEnvelope: Decodable {
    struct Detail: Decodable {
        let message: String?
    }
    let error: Detail?
}
