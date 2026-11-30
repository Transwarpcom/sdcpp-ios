import Foundation

/// sd-server（/sdcpp/v1/*）的最小完整客户端。
/// 所有解析都用 JSONSerialization，避免服务端字段随版本变化时整个 App 解不出来。
struct SDAPI {
    let baseURL: String
    let apiKey: String

    // MARK: - 基础请求

    private func makeRequest(_ path: String, method: String = "GET", body: Any? = nil,
                             timeout: TimeInterval = 60) throws -> URLRequest {
        guard let root = URL(string: baseURL), let url = URL(string: path, relativeTo: root) else {
            throw SDError.badURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { return data }
        guard (200..<300).contains(http.statusCode) else {
            throw SDError.server(http.statusCode, Self.errorMessage(data))
        }
        return data
    }

    private static func errorMessage(_ data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data.prefix(200), encoding: .utf8) ?? ""
        }
        if let message = obj["error"] as? String { return message }
        if let dict = obj["error"] as? [String: Any], let message = dict["message"] as? String {
            return message
        }
        return String(data: data.prefix(200), encoding: .utf8) ?? ""
    }

    // MARK: - 只读接口

    func status() async throws -> ServerStatus {
        let data = try await send(try makeRequest("/sdcpp/v1/models/status"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let models = (obj["models"] as? [String: Any]) ?? [:]
        let recipe = (obj["recipe"] as? [String: Any])?["id"] as? String
            ?? (obj["recipe"] as? String)
        return ServerStatus(state: obj["state"] as? String ?? "unknown",
                            recipeID: recipe,
                            slotFiles: models.compactMapValues { $0 as? String })
    }

    func capabilities() async throws -> [String: Any] {
        let data = try await send(try makeRequest("/sdcpp/v1/capabilities"))
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func recipes() async throws -> [Recipe] {
        let data = try await send(try makeRequest("/sdcpp/v1/recipes"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let raw = (obj["recipes"] as? [[String: Any]]) ?? []
        return raw.compactMap(Recipe.init(json:))
    }

    func modelFiles() async throws -> [ModelFile] {
        let data = try await send(try makeRequest("/sdcpp/v1/model-files"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let raw = (obj["files"] as? [[String: Any]]) ?? []
        return raw.compactMap(ModelFile.init(json:))
    }

    func refreshCatalog() async throws {
        _ = try await send(try makeRequest("/sdcpp/v1/models/refresh", method: "POST", body: [String: Any]()))
    }

    // MARK: - 生成

    func generate(_ payload: [String: Any]) async throws -> GenerateOutcome {
        let req = try makeRequest("/sdcpp/v1/img_gen", method: "POST", body: payload, timeout: 900)
        let data = try await send(req)
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]

        if let images = Self.imagesFrom(obj) { return .images(images) }
        if let job = obj["job"] as? [String: Any] {
            if let id = job["id"] as? String { return .job(id) }
            if let images = Self.imagesFrom(job) { return .images(images) }
        }
        for key in ["job_id", "jobId", "id", "task_id"] {
            if let id = obj[key] as? String, !id.isEmpty { return .job(id) }
        }
        throw SDError.emptyResponse(String(data: data.prefix(200), encoding: .utf8) ?? "")
    }

    func job(_ id: String) async throws -> JobSnapshot {
        let data = try await send(try makeRequest("/sdcpp/v1/jobs/\(id)"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let job = (obj["job"] as? [String: Any]) ?? obj
        let status = job["status"] as? String ?? job["state"] as? String ?? "unknown"
        let progress = (job["progress"] as? Double) ?? ((job["progress"] as? NSNumber)?.doubleValue) ?? 0
        let stage = job["stage"] as? String ?? job["phase"] as? String
        let message = job["error"] as? String
        let images = Self.imagesFrom(job) ?? []
        return JobSnapshot(id: id, status: status, progress: progress, stage: stage,
                           images: images, errorMessage: message)
    }

    func cancel(_ id: String) async throws {
        _ = try await send(try makeRequest("/sdcpp/v1/jobs/\(id)/cancel", method: "POST", body: [String: Any]()))
    }

    // MARK: - 解析

    static func imagesFrom(_ dict: [String: Any]) -> [Data]? {
        for key in ["images", "image"] {
            if let value = dict[key] { return decode(value) }
        }
        if let result = dict["result"] as? [String: Any], let value = result["images"] {
            return decode(value)
        }
        if let output = dict["output"] as? [String: Any], let value = output["images"] {
            return decode(value)
        }
        return nil
    }

    private static func decode(_ value: Any) -> [Data]? {
        if let array = value as? [String] {
            let images = array.compactMap(base64)
            return images.isEmpty ? nil : images
        }
        if let single = value as? String {
            return base64(single).map { [$0] }
        }
        if let array = value as? [[String: Any]] {
            let images = array.compactMap { item -> Data? in
                if let s = item["base64"] as? String { return base64(s) }
                if let s = item["data"] as? String { return base64(s) }
                return nil
            }
            return images.isEmpty ? nil : images
        }
        return nil
    }

    private static func base64(_ string: String) -> Data? {
        var text = string
        if let comma = text.firstIndex(of: ","), text[..<comma].contains("base64") {
            text = String(text[text.index(after: comma)...])
        }
        return Data(base64Encoded: text, options: .ignoreUnknownCharacters)
    }
}

// MARK: - 模型类型

struct ServerStatus {
    var state: String
    var recipeID: String?
    var slotFiles: [String: String]

    var isLoaded: Bool { state == "ready" || state == "loaded" || !slotFiles.isEmpty }
}

struct Recipe: Identifiable, Hashable {
    let id: String
    let name: String
    let defaults: [String: Any]
    let slotIDs: [String]
    let requiredSlots: [String]

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String else { return nil }
        self.id = id
        name = (json["name"] as? String) ?? id
        defaults = (json["defaults"] as? [String: Any]) ?? [:]
        let slots = (json["slots"] as? [[String: Any]]) ?? []
        slotIDs = slots.compactMap { $0["id"] as? String }
        requiredSlots = slots.filter { ($0["required"] as? Bool) == true }
            .compactMap { $0["id"] as? String }
    }

    static func == (lhs: Recipe, rhs: Recipe) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var defaultSteps: Int { (defaults["steps"] as? NSNumber)?.intValue ?? 20 }
    var defaultCFG: Double { (defaults["cfg_scale"] as? NSNumber)?.doubleValue ?? 7 }
    var defaultWidth: Int { (defaults["width"] as? NSNumber)?.intValue ?? 1024 }
    var defaultHeight: Int { (defaults["height"] as? NSNumber)?.intValue ?? 1024 }
    var defaultSampler: String { (defaults["sampling_method"] as? String) ?? "euler" }
}

struct ModelFile: Identifiable, Hashable {
    let id: String
    let name: String
    let category: String

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String else { return nil }
        self.id = id
        name = (json["name"] as? String) ?? id
        category = (json["category"] as? String) ?? ""
    }
}

enum GenerateOutcome {
    case job(String)
    case images([Data])
}

struct JobSnapshot {
    var id: String
    var status: String
    var progress: Double
    var stage: String?
    var images: [Data]
    var errorMessage: String?

    var isFinished: Bool {
        ["done", "completed", "success", "finished"].contains(status.lowercased())
    }
    var isFailed: Bool {
        ["error", "failed", "cancelled", "canceled"].contains(status.lowercased())
    }
}

enum SDError: LocalizedError {
    case badURL
    case notConfigured
    case server(Int, String)
    case emptyResponse(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "后端地址格式不对，检查设置里的 Base URL"
        case .notConfigured: return "先在设置里填写后端地址和 API Key"
        case let .server(code, message):
            switch code {
            case 401: return "API Key 不对（401）"
            case 403: return "服务器拒绝访问（403）"
            case 503: return "服务器还没加载模型（503）：\(message)"
            default: return "服务器返回 HTTP \(code)：\(message)"
            }
        case let .emptyResponse(text): return "服务器没有返回图片：\(text)"
        }
    }
}
