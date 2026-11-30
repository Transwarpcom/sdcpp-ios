import Foundation

enum SDError: LocalizedError {
    case notConfigured
    case badURL
    case http(Int, String)
    case emptyResponse(String)
    case decode(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "先在设置里填写后端地址和 API Key"
        case .badURL: return "后端地址格式不对"
        case let .http(code, body):
            let trimmed = body.isEmpty ? "" : "：\(body.prefix(200))"
            return "服务器返回 HTTP \(code)\(trimmed)"
        case let .emptyResponse(msg): return "服务器没有返回图片（\(msg)）"
        case let .decode(msg): return "解析响应失败：\(msg)"
        }
    }
}

struct GenerateRequest {
    var prompt: String
    var negativePrompt: String = ""
    var steps: Int = 16
    var cfgScale: Double = 1.0
    var width: Int = 1024
    var height: Int = 1024
    var seed: Int = -1
    var samplingMethod: String = "euler"
    var recipe: String = ""
}

/// 只依赖 Foundation 的轻量客户端。
/// sd-server 的接口是 /sdcpp/v1/*，不同版本的生成接口返回结构不完全一致，
/// 所以这里按「能取到图片就算成功」的宽松策略解析。
struct SDClient {
    let baseURL: String
    let apiKey: String

    private var root: URL? { URL(string: baseURL) }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard let root else { throw SDError.badURL }
        guard let url = URL(string: path, relativeTo: root) else { throw SDError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 600
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    /// 读取 /sdcpp/v1/models/status，用来判断服务器活着、模型有没有加载
    func status() async throws -> String {
        let req = try request("/sdcpp/v1/models/status")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let state = obj?["state"] as? String ?? "unknown"
        let models = (obj?["models"] as? [String: Any])?.keys.sorted().joined(separator: ", ") ?? ""
        return models.isEmpty ? state : "\(state)（\(models)）"
    }

    /// 提交生成任务，返回图片二进制
    func generate(_ r: GenerateRequest) async throws -> Data {
        var payload: [String: Any] = [
            "prompt": r.prompt,
            "negative_prompt": r.negativePrompt,
            "steps": r.steps,
            "cfg_scale": r.cfgScale,
            "width": r.width,
            "height": r.height,
            "seed": r.seed,
            "sampling_method": r.samplingMethod,
            "n": 1
        ]
        if !r.recipe.isEmpty { payload["recipe"] = r.recipe }

        var req = try request("/sdcpp/v1/img_gen", method: "POST",
                              body: try JSONSerialization.data(withJSONObject: payload))
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)

        if let image = Self.extractImage(from: data) { return image }

        // 可能是异步任务，拿 id 去轮询
        if let jobID = Self.extractJobID(from: data) {
            return try await pollJob(jobID)
        }
        throw SDError.emptyResponse(String(data: data.prefix(180), encoding: .utf8) ?? "")
    }

    private func pollJob(_ id: String) async throws -> Data {
        let deadline = Date().addingTimeInterval(900)
        while Date() < deadline {
            try await Task.sleep(nanoseconds: 1_500_000_000)
            let req = try request("/sdcpp/v1/jobs/\(id)")
            let (data, resp) = try await URLSession.shared.data(for: req)
            try Self.check(resp, data)
            if let image = Self.extractImage(from: data) { return image }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let state = obj["state"] as? String,
               ["error", "failed", "cancelled"].contains(state.lowercased()) {
                throw SDError.emptyResponse("任务状态 \(state)")
            }
        }
        throw SDError.emptyResponse("等待超时")
    }

    private static func check(_ resp: URLResponse, _ data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            throw SDError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }

    /// 依次尝试：images[] / image / data / result.images
    static func extractImage(from data: Data) -> Data? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else {
            return data.isEmpty ? nil : data   // 直接是二进制图片
        }
        if let dict = obj as? [String: Any] {
            if let arr = dict["images"] as? [String], let first = arr.first {
                return decodeBase64(first)
            }
            if let s = dict["image"] as? String { return decodeBase64(s) }
            if let s = dict["data"] as? String { return decodeBase64(s) }
            if let result = dict["result"] as? [String: Any],
               let arr = result["images"] as? [String], let first = arr.first {
                return decodeBase64(first)
            }
        }
        if let arr = obj as? [String], let first = arr.first { return decodeBase64(first) }
        return nil
    }

    static func extractJobID(from data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in ["job_id", "jobId", "id", "task_id"] {
            if let s = obj[key] as? String, !s.isEmpty { return s }
        }
        if let job = obj["job"] as? [String: Any], let s = job["id"] as? String { return s }
        return nil
    }

    private static func decodeBase64(_ s: String) -> Data? {
        var t = s
        if let comma = t.firstIndex(of: ","), t[..<comma].contains("base64") {
            t = String(t[t.index(after: comma)...])
        }
        return Data(base64Encoded: t, options: .ignoreUnknownCharacters)
    }
}
