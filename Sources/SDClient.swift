import Foundation

// MARK: - 线上 payload（字段名以 sd-server 实际接受为准）

struct LoraRef: Codable, Hashable, Identifiable {
    var path: String
    var multiplier: Double = 1.0
    var isHighNoise: Bool = false

    var id: String { path }
    enum CodingKeys: String, CodingKey {
        case path, multiplier
        case isHighNoise = "is_high_noise"
    }
}

struct GenRequest {
    var prompt: String
    var negativePrompt: String = ""
    var width: Int = 1024
    var height: Int = 1024
    var steps: Int = 16
    var cfg: Double = 1.0
    var seed: Int = -1
    var batchCount: Int = 1
    var sampler: String = "default"
    var scheduler: String = "default"
    var cacheMode: String = "cache-dit"
    var cacheOption: String = "threshold=0.25,warmup=4"
    var outputFormat: String = "png"
    var loras: [LoraRef] = []
    var initImageDataURL: String?
    var strength: Double = 0.75
    var video: Bool = false
    var videoFrames: Int = 33
    var fps: Int = 16

    var json: [String: Any] {
        var sample: [String: Any] = [
            "sample_steps": steps,
            "guidance": ["txt_cfg": cfg]
        ]
        if sampler != "default" { sample["sample_method"] = sampler }
        if scheduler != "default" { sample["scheduler"] = scheduler }

        var body: [String: Any] = [
            "prompt": prompt,
            "negative_prompt": negativePrompt,
            "clip_skip": -1,
            "width": width,
            "height": height,
            "seed": seed,
            "sample_params": sample,
            "batch_count": max(1, min(8, batchCount)),
            "output_format": video ? "webm" : outputFormat,
            "cache_mode": cacheMode,
            "cache_option": cacheMode == "cache-dit" ? cacheOption : "",
            "scm_mask": "",
            "scm_policy_dynamic": true,
            "preview": "none",
            "preview_interval": 1,
            "vae_tiling_params": [
                "enabled": false, "tile_size_w": 0, "tile_size_h": 0,
                "target_overlap": 0.5, "rel_size_w": 0, "rel_size_h": 0
            ],
            "lora": loras.map { ["path": $0.path, "multiplier": $0.multiplier,
                                 "is_high_noise": $0.isHighNoise] }
        ]
        if let initImageDataURL, !initImageDataURL.isEmpty {
            body["init_image"] = initImageDataURL
            body["strength"] = strength
        }
        if video {
            body["video_frames"] = videoFrames
            body["fps"] = fps
        }
        return body
    }
}

// MARK: - 任务

struct JobProgress {
    var stage: String
    var completed: Int
    var total: Int
    var elapsedMs: Int

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, Double(completed) / Double(total))
    }
    var display: String {
        var parts: [String] = []
        if !stage.isEmpty { parts.append(stage) }
        if total > 0 { parts.append("\(completed)/\(total)") }
        return parts.joined(separator: " · ")
    }
}

struct JobSnapshot {
    var id: String
    var status: String
    var progress: JobProgress
    var images: [Data]
    var video: Data?
    var videoMime: String?
    var errorMessage: String?

    var isFinished: Bool { ["completed", "done", "success", "finished"].contains(status.lowercased()) }
    var isFailed: Bool { ["failed", "error", "cancelled", "canceled"].contains(status.lowercased()) }
    var isQueued: Bool { status.lowercased() == "queued" }
}

struct JobAccepted {
    var id: String
}

// MARK: - 客户端

struct SDAPI {
    let baseURL: String
    let apiKey: String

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

    private func send(_ req: URLRequest) async throws -> (Int, Data) {
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else {
            throw SDError.server(code, Self.errorMessage(data))
        }
        return (code, data)
    }

    private static func errorMessage(_ data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let s = obj["error"] as? String { return s }
            if let d = obj["error"] as? [String: Any], let s = d["message"] as? String { return s }
        }
        return String(data: data.prefix(200), encoding: .utf8) ?? ""
    }

    // 只读
    func status() async throws -> ServerStatus {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/models/status"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let models = (obj["models"] as? [String: Any]) ?? [:]
        let recipe = (obj["recipe"] as? [String: Any])?["id"] as? String ?? (obj["recipe"] as? String)
        return ServerStatus(state: obj["state"] as? String ?? "unknown", recipeID: recipe,
                            slotFiles: models.compactMapValues { $0 as? String })
    }

    func capabilities() async throws -> [String: Any] {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/capabilities"))
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func recipes() async throws -> [Recipe] {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/recipes"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return ((obj["recipes"] as? [[String: Any]]) ?? []).compactMap(Recipe.init(json:))
    }

    func modelFiles() async throws -> [ModelFile] {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/model-files"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return ((obj["files"] as? [[String: Any]]) ?? []).compactMap(ModelFile.init(json:))
    }

    func refreshCatalog() async throws {
        _ = try await send(try makeRequest("/sdcpp/v1/models/refresh", method: "POST", body: [String: Any]()))
    }

    // 生成：返回 202 + job id
    func submit(_ request: GenRequest) async throws -> JobAccepted {
        let path = request.video ? "/sdcpp/v1/vid_gen" : "/sdcpp/v1/img_gen"
        let (_, data) = try await send(try makeRequest(path, method: "POST", body: request.json, timeout: 120))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let id = obj["id"] as? String { return JobAccepted(id: id) }
        if let id = obj["job_id"] as? String { return JobAccepted(id: id) }
        throw SDError.emptyResponse(String(data: data.prefix(160), encoding: .utf8) ?? "")
    }

    func job(_ id: String) async throws -> JobSnapshot {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/jobs/\(id)"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let status = obj["status"] as? String ?? "unknown"
        var progress = JobProgress(stage: "", completed: 0, total: 0, elapsedMs: 0)
        if let p = obj["progress"] as? [String: Any] {
            progress = JobProgress(
                stage: p["stage"] as? String ?? "",
                completed: (p["completed"] as? NSNumber)?.intValue ?? 0,
                total: (p["total"] as? NSNumber)?.intValue ?? 0,
                elapsedMs: (p["elapsed_ms"] as? NSNumber)?.intValue ?? 0)
        }
        let images = Self.images(in: obj)
        var video: Data?
        var mime: String?
        if let result = obj["result"] as? [String: Any] {
            let type = (result["mime_type"] as? String) ?? ""
            if type.hasPrefix("video"), let b64 = result["b64_json"] as? String {
                video = Self.decodeBase64(b64)
                mime = type
            }
        }
        return JobSnapshot(id: id, status: status, progress: progress, images: images,
                           video: video, videoMime: mime,
                           errorMessage: obj["error"] as? String)
    }

    func cancel(_ id: String) async throws {
        _ = try await send(try makeRequest("/sdcpp/v1/jobs/\(id)/cancel", method: "POST", body: [String: Any]()))
    }

    func dglScripts() async throws -> (directory: String, scripts: [String]) {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/dgl/scripts"))
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let dir = obj["directory"] as? String ?? "dgl"
        let scripts = (obj["scripts"] as? [String]) ?? []
        return (dir, scripts)
    }

    func dglSource(name: String) async throws -> String {
        let (_, data) = try await send(try makeRequest("/sdcpp/v1/dgl/script?name=\(name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name)"))
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let source = obj["source"] as? String { return source }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // 解析 result.images[].b64_json / images[] / image
    static func images(in obj: [String: Any]) -> [Data] {
        var list: [Data] = []
        if let result = obj["result"] as? [String: Any] {
            list = decodeImages(result["images"]) ?? []
            if list.isEmpty, let single = result["image"] { list = decodeImages(single) ?? [] }
        }
        if list.isEmpty, let direct = obj["images"] { list = decodeImages(direct) ?? [] }
        return list
    }

    private static func decodeImages(_ value: Any?) -> [Data]? {
        guard let value else { return nil }
        if let entries = value as? [[String: Any]] {
            let data = entries.compactMap { entry -> Data? in
                for key in ["b64_json", "base64", "data"] {
                    if let s = entry[key] as? String { return base64(s) }
                }
                return nil
            }
            return data.isEmpty ? nil : data
        }
        if let strings = value as? [String] {
            let data = strings.compactMap(base64)
            return data.isEmpty ? nil : data
        }
        if let single = value as? String { return base64(single).map { [$0] } }
        return nil
    }

    static func decodeBase64(_ string: String) -> Data? { base64(string) }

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
}

struct Recipe: Identifiable, Hashable {
    let id: String
    let name: String
    let defaults: [String: Any]
    let slotIDs: [String]

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String else { return nil }
        self.id = id
        name = (json["name"] as? String) ?? id
        defaults = (json["defaults"] as? [String: Any]) ?? [:]
        slotIDs = ((json["slots"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
    }

    static func == (lhs: Recipe, rhs: Recipe) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var defaultSteps: Int { (defaults["steps"] as? NSNumber)?.intValue ?? 20 }
    var defaultCFG: Double { (defaults["cfg_scale"] as? NSNumber)?.doubleValue ?? 7 }
    var defaultWidth: Int { (defaults["width"] as? NSNumber)?.intValue ?? 1024 }
    var defaultHeight: Int { (defaults["height"] as? NSNumber)?.intValue ?? 1024 }
    var defaultSampler: String { (defaults["sampling_method"] as? String) ?? "default" }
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

enum SDError: LocalizedError {
    case badURL
    case notConfigured
    case server(Int, String)
    case emptyResponse(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "后端地址格式不对"
        case .notConfigured: return "先在设置里填写后端地址和 API Key"
        case let .server(code, message):
            switch code {
            case 401: return "API Key 不对（401）"
            case 404: return "接口不存在（404）：\(message)"
            case 503: return "服务器未就绪（503）：\(message)"
            default: return "HTTP \(code)：\(message)"
            }
        case let .emptyResponse(text): return "没有返回图片：\(text)"
        }
    }
}
