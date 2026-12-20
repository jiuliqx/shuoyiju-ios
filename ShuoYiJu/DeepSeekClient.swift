import Foundation

struct DeepSeekError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum DeepSeekClient {
    /// 调用 DeepSeek 的 JSON 输出模式，把一句自然语言解析成 AIPlan。
    static func plan(
        input: String,
        apiKey: String,
        baseURL: String,
        model: String
    ) async throws -> AIPlan {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = trimmedBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions"
        guard let url = URL(string: endpoint),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw DeepSeekError(message: "Base URL 无效，请填写类似 https://api.deepseek.com 的地址")
        }
        if scheme == "http" {
            let host = (url.host ?? "").lowercased()
            let isLocal = host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local")
            guard isLocal else {
                throw DeepSeekError(message: "Base URL 只允许 https；本机代理可用 http://localhost 或 http://127.0.0.1")
            }
        }

        let system = SystemPrompt.make()
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": input]
            ],
            "response_format": ["type": "json_object"],
            "temperature": 0.1,
            "max_tokens": 1200,
            "stream": false
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DeepSeekError(message: "连接 DeepSeek 失败：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw DeepSeekError(message: "DeepSeek 返回了无法识别的响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let serverMessage = Self.errorMessage(from: data)
            let fallback: String
            switch http.statusCode {
            case 401: fallback = "API Key 无效或未授权"
            case 402: fallback = "DeepSeek 账户余额不足"
            case 429: fallback = "请求太频繁或额度受限"
            default: fallback = "DeepSeek 请求失败"
            }
            if let serverMessage = serverMessage, !serverMessage.isEmpty {
                throw DeepSeekError(message: "\(fallback)（HTTP \(http.statusCode)）：\(serverMessage)")
            }
            throw DeepSeekError(message: "\(fallback)（HTTP \(http.statusCode)）")
        }

        let decoded: ChatCompletionResponse
        do {
            decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        } catch {
            throw DeepSeekError(message: "DeepSeek 响应格式异常")
        }
        guard let content = decoded.choices.first?.message.content, !content.isEmpty else {
            throw DeepSeekError(message: "DeepSeek 没有返回内容，请重试")
        }

        let jsonText = Self.stripCodeFence(content)
        do {
            return try JSONDecoder().decode(AIPlan.self, from: Data(jsonText.utf8))
        } catch {
            let preview = String(jsonText.prefix(300))
            throw DeepSeekError(message: "AI 返回的 JSON 无法解析：\(preview)")
        }
    }

    private static func stripCodeFence(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("```") {
            if let firstNewline = value.firstIndex(of: "\n") {
                value = String(value[value.index(after: firstNewline)...])
            }
            if let closing = value.range(of: "```", options: .backwards) {
                value = String(value[..<closing.lowerBound])
            }
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }

    private static func errorMessage(from data: Data) -> String? {
        struct APIErrorResponse: Decodable {
            struct APIError: Decodable { let message: String? }
            let error: APIError?
        }
        return (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error?.message
    }

    private struct ChatCompletionResponse: Decodable {
        struct Choice: Decodable { let message: Message }
        struct Message: Decodable { let content: String? }
        let choices: [Choice]
    }
}

enum SystemPrompt {
    static func make(now: Date = Date()) -> String {
        let posix = Locale(identifier: "en_US_POSIX")
        let formatter = DateFormatter()
        formatter.locale = posix
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let nowText = formatter.string(from: now)

        let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekdayIndex = Calendar.current.component(.weekday, from: now) - 1
        let weekday = weekdayNames[max(0, min(6, weekdayIndex))]
        let timeZone = TimeZone.current.identifier

        return """
        你是 iOS App「说一句」里的任务解析器。当前时间：\(nowText)（\(weekday)），时区：\(timeZone)。
        把用户的一句中文需求解析成可执行的闹钟、计时或提醒动作。只输出一个 json 对象，不要 markdown 代码块，不要输出任何解释文字。

        JSON 结构：
        {
          "summary": "一句中文摘要，说明你理解到的安排",
          "actions": [
            {"type":"set_alarm","time":"HH:mm","date":null,"repeat":[],"label":"起床"},
            {"type":"set_timer","seconds":600,"label":"泡面"},
            {"type":"add_reminder","datetime":"yyyy-MM-dd HH:mm","title":"开会","note":"带上电脑"}
          ]
        }

        字段规则：
        1. 时间一律用 24 小时制。“明早”“今晚”“五分钟后”“半小时后”“下周一”等相对时间，按当前时间换算成具体值。
        2. set_alarm：
           - time 必填，格式 HH:mm。
           - 只有用户明确说了日期（如“明天”“12月25日”“下周一”）才填 date（yyyy-MM-dd）；只说时刻就填 null，App 会取下一个该时刻。
           - 只有用户明确要求重复（每天、工作日、周末、每周三）时才在 repeat 里填数组；1=周一、2=周二、3=周三、4=周四、5=周五、6=周六、7=周日。没有重复填 []。
           - label 用简短中文，用户没说就填“闹钟”。
        3. set_timer：seconds 是整数秒（1~86400），label 用简短中文。
        4. add_reminder：用于一次性提醒（例如“明天 8 点提醒我开会”），datetime 必填（yyyy-MM-dd HH:mm），note 可选。
        5. 用户一次说多件事时，拆成多个 actions，按时间或语义顺序排列。
        6. 不要输出 mode 字段，提醒方式由 App 设置决定。
        7. 你只负责解析，不要声称闹钟已经设置成功。
        8. 如果用户只是闲聊或问问题，actions 返回 []，summary 给出简短回应，并说明本 App 能帮他定闹钟、计时和一次性提醒。
        9. 本版本不支持用一句话取消或修改已有闹钟；遇到这类请求时 actions 返回 []，summary 提示用户去首页下方或“设置 → 管理我的任务”里手动修改/删除。
        10. 无法确定时间时不要瞎编，actions 返回 []并在 summary 里说明缺少什么信息。
        """
    }
}
