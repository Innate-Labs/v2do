import Foundation

/// LLM 解析出的单条待办
struct TodoItem: Codable {
    let title: String
    /// 截止时间，本地时区 "yyyy-MM-dd'T'HH:mm" 格式；没有明确时间则为 nil
    let due: String?
    let notes: String?
    /// "high" | "medium" | "low"
    let priority: String?
}

enum ExtractError: LocalizedError {
    case missingAPIKey
    case httpError(Int, String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "未配置 API Key，请编辑 ~/.config/v2do/config.json"
        case .httpError(let code, let message):
            return "Claude API 错误（HTTP \(code)）：\(message)"
        case .malformedResponse:
            return "Claude API 返回格式异常"
        }
    }
}

/// 调 Claude Messages API（tool use 强制 JSON）把转写文本解析成结构化待办
final class TodoExtractor {
    private static let officialBase = "https://api.anthropic.com"

    /// 根据配置组装 /v1/messages 端点，兼容用户填的各种格式：
    /// "https://x.com" / "https://x.com/v1" / "https://x.com/v1/messages" 均可
    static func messagesEndpoint(baseURL: String?) -> URL {
        var base = (baseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = officialBase }
        while base.hasSuffix("/") { base.removeLast() }
        let urlString: String
        if base.hasSuffix("/v1/messages") {
            urlString = base
        } else if base.hasSuffix("/v1") {
            urlString = base + "/messages"
        } else {
            urlString = base + "/v1/messages"
        }
        return URL(string: urlString) ?? URL(string: officialBase + "/v1/messages")!
    }

    /// create_todos 工具的 JSON Schema（strict 模式：所有 object 必须 additionalProperties: false）
    private let toolSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "todos": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "title": [
                            "type": "string",
                            "description": "待办标题，动词开头、简洁明确",
                        ],
                        "due": [
                            "type": ["string", "null"],
                            "description": "截止时间，本地时区，格式 yyyy-MM-dd'T'HH:mm；原文没有明确时间则为 null",
                        ],
                        "notes": [
                            "type": ["string", "null"],
                            "description": "补充说明；没有则为 null",
                        ],
                        // 注意：不要用 enum + 可空类型组合，AIHubMix 等中转网关的校验器不接受，
                        // 改用 description 约束取值范围
                        "priority": [
                            "type": ["string", "null"],
                            "description": "原文体现出的紧急程度，只能是 high / medium / low 之一；不明确则为 null",
                        ],
                    ],
                    "required": ["title", "due", "notes", "priority"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["todos"],
        "additionalProperties": false,
    ]

    /// 连通性测试：发一个最小请求（max_tokens=1），成功返回 nil，失败返回人类可读的错误描述
    func testConnection(config: AppConfig) async -> String? {
        guard let apiKey = config.apiKey, !apiKey.isEmpty else {
            return "未配置 API Key"
        }
        let body: [String: Any] = [
            "model": config.model,
            "max_tokens": 1,
            "messages": [["role": "user", "content": "ping"]],
        ]
        let endpoint = Self.messagesEndpoint(baseURL: config.baseURL)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        if config.baseURL?.isEmpty == false {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 15
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "响应异常" }
            if http.statusCode == 200 { return nil }
            let message = Self.errorMessage(from: data) ?? "未知错误"
            return "HTTP \(http.statusCode)：\(message)"
        } catch {
            return error.localizedDescription
        }
    }

    func extract(from transcript: String, config: AppConfig) async throws -> [TodoItem] {
        guard let apiKey = config.apiKey, !apiKey.isEmpty else {
            throw ExtractError.missingAPIKey
        }

        // 当前时间（含星期）必须注入，否则模型无法解析「明天下午三点」这类相对时间
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm EEEE"
        let now = formatter.string(from: Date())

        let system = """
        你是一个待办事项解析器。用户会给你一段语音转写文本（中文口语，可能有识别瑕疵），\
        你要从中提取出待办事项，调用 create_todos 工具返回。规则：
        1. 一段话里说了多件事就拆成多条待办，每条只含一件事
        2. 相对时间（明天、下周三、半小时后）一律换算成绝对时间，基准是给定的当前时间
        3. 只说了日期没说几点的，时间定为当天 09:00
        4. 原文完全没提时间的，due 为 null，不要编造
        5. 标题用动词开头、去掉口语赘词；识别瑕疵按最合理的意思修正
        6. 这是语音速记场景，宁可保留也不要漏掉用户说的事项
        """

        let body: [String: Any] = [
            "model": config.model,
            "max_tokens": 1024,
            "system": system,
            "messages": [
                [
                    "role": "user",
                    "content": "当前时间：\(now)\n\n语音转写内容：\n\(transcript)",
                ]
            ],
            "tools": [
                [
                    "name": "create_todos",
                    "description": "根据解析结果创建待办事项",
                    "strict": true,
                    "input_schema": toolSchema,
                ]
            ],
            "tool_choice": ["type": "tool", "name": "create_todos"],
        ]

        let endpoint = Self.messagesEndpoint(baseURL: config.baseURL)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        // 中转平台大多用 Bearer 鉴权（官方只认 x-api-key，两个都发会冲突，所以仅自定义地址时加）
        if config.baseURL?.isEmpty == false {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 30
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ExtractError.malformedResponse
        }
        guard http.statusCode == 200 else {
            let message = Self.errorMessage(from: data) ?? "未知错误"
            throw ExtractError.httpError(http.statusCode, message)
        }

        // 在 content 块里找 tool_use，取 input.todos
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let toolUse = content.first(where: { $0["type"] as? String == "tool_use" }),
              let input = toolUse["input"] as? [String: Any]
        else {
            throw ExtractError.malformedResponse
        }

        let inputData = try JSONSerialization.data(withJSONObject: input)
        struct ToolInput: Codable { let todos: [TodoItem] }
        return try JSONDecoder().decode(ToolInput.self, from: inputData).todos
    }

    private static func errorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any]
        else { return nil }
        return error["message"] as? String
    }
}
