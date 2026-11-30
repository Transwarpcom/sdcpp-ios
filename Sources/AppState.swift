import Foundation
import SwiftUI

/// 全局状态：配置、模型目录、生成参数、历史记录。
@MainActor
final class AppState: ObservableObject {
    // 配置
    @Published var baseURL: String { didSet { defaults.set(baseURL, forKey: "baseURL") } }
    @Published var apiKey: String { didSet { KeychainStore.save(apiKey, account: "apiKey") } }

    // 服务端目录
    @Published var status: ServerStatus?
    @Published var recipes: [Recipe] = []
    @Published var files: [ModelFile] = []
    @Published var capabilities: [String: Any] = [:]
    @Published var catalogError: String?

    // 选择
    @Published var recipeID: String = ""
    @Published var slotFiles: [String: String] = [:]
    @Published var useServerModels: Bool = true

    // 生成参数
    @Published var prompt: String = ""
    @Published var negativePrompt: String = ""
    @Published var width: Double = 1024
    @Published var height: Double = 1024
    @Published var steps: Double = 16
    @Published var cfgScale: Double = 1.0
    @Published var seed: Double = -1
    @Published var batchCount: Double = 1
    @Published var sampler: String = "default"
    @Published var scheduler: String = "default"
    @Published var cacheMode: String = "cache-dit"
    @Published var aspectID: String = "1:1"
    @Published var megapixelID: String = "1"
    @Published var outputFormat: String = "png"
    @Published var initImage: Data?           // img2img 的参考图
    @Published var strength: Double = 0.75
    @Published var loras: [LoraRef] = []      // 选中的 LoRA 与权重
    @Published var availableLoras: [String] = []
    @Published var videoMode: Bool = false
    @Published var videoFrames: Double = 33
    @Published var fps: Double = 16
    @Published var dglDirectory: String = "dgl"
    @Published var dglScripts: [String] = []
    @Published var dglSource: String = ""
    @Published var dglError: String?

    // 运行状态
    @Published var isGenerating = false
    @Published var progress: Double = 0
    @Published var stageText: String = ""
    @Published var elapsed: Double = 0
    @Published var currentImages: [Data] = []
    @Published var currentVideo: Data?
    @Published var lastError: String?
    @Published var activeJobID: String?

    // 历史
    @Published var history: [HistoryItem] = []

    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var startedAt: Date?

    init() {
        let savedURL = defaults.string(forKey: "baseURL") ?? ""
        baseURL = ServerConfig.normalize(savedURL)
        apiKey = KeychainStore.load(account: "apiKey") ?? ""
        loadHistory()
        if let data = defaults.data(forKey: "params"),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            applyParams(dict)
        }
    }

    /// 由「比例 × 分辨率」推出的长宽，64 对齐
    var resolvedSize: (Int, Int) {
        let aspect = Aspect.find(aspectID)
        if aspect.id == "free" { return (Int(width), Int(height)) }
        let tier = Megapixel.find(megapixelID)
        guard let mp = tier.megapixels else {
            // 模型默认：按 recipe 的默认尺寸
            if let recipe {
                return (snap(recipe.defaultWidth), snap(recipe.defaultHeight))
            }
            return (snap(1024), snap(1024))
        }
        let pixels = mp * 1_000_000
        let ratio = aspect.w / aspect.h
        let h = (pixels / ratio).squareRoot()
        let w = h * ratio
        return (snap(Int(w.rounded())), snap(Int(h.rounded())))
    }

    var resolvedSizeText: String {
        let (w, h) = resolvedSize
        return "\(w) × \(h)"
    }

    var pixelCountText: String {
        let (w, h) = resolvedSize
        let mp = Double(w * h) / 1_000_000
        return String(format: "%.2f MP", mp)
    }

    private func snap(_ value: Int) -> Int {
        let step = 64
        let clamped = min(max(value, 256), 2048)
        return max(step, Int((Double(clamped) / Double(step)).rounded()) * step)
    }

    /// 比例或分辨率变了以后重算宽高
    func applyResolvedSize() {
        let (w, h) = resolvedSize
        width = Double(w)
        height = Double(h)
    }

    func swapOrientation() {
        let aspect = Aspect.find(aspectID)
        if let flipped = Aspect.all.first(where: { $0.w == aspect.h && $0.h == aspect.w && $0.id != "free" && $0.id != aspect.id }) {
            aspectID = flipped.id
        } else {
            let tmp = width
            width = height
            height = tmp
        }
        applyResolvedSize()
    }

    var isConfigured: Bool { URL(string: baseURL) != nil && !apiKey.isEmpty }
    var api: SDAPI { SDAPI(baseURL: baseURL, apiKey: apiKey) }
    var recipe: Recipe? { recipes.first { $0.id == recipeID } }

    // MARK: - 目录

    func refresh() async {
        guard isConfigured else { return }
        catalogError = nil
        do {
            let api = self.api
            async let statusTask = api.status()
            async let recipesTask = api.recipes()
            async let filesTask = api.modelFiles()
            let (s, r, f) = try await (statusTask, recipesTask, filesTask)
            status = s
            recipes = r.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            files = f
            if recipeID.isEmpty, let first = recipes.first(where: { $0.id.contains("flux3") }) ?? recipes.first {
                recipeID = first.id
                applyDefaults(from: first)
            }
            if let loaded = s.recipeID, !loaded.isEmpty, recipes.contains(where: { $0.id == loaded }) {
                recipeID = loaded
            }
            for (slot, file) in s.slotFiles where slotFiles[slot] == nil {
                slotFiles[slot] = file
            }
        } catch {
            catalogError = error.localizedDescription
        }
    }

    func loadCapabilities() async {
        guard isConfigured else { return }
        let caps = (try? await api.capabilities()) ?? [:]
        capabilities = caps
        if let raw = caps["loras"] as? [[String: Any]] {
            availableLoras = raw.compactMap { ($0["path"] as? String) ?? ($0["name"] as? String) }
        }
    }

    func applyDefaults(from recipe: Recipe) {
        steps = Double(recipe.defaultSteps)
        cfgScale = recipe.defaultCFG
        width = Double(recipe.defaultWidth)
        height = Double(recipe.defaultHeight)
        sampler = recipe.defaultSampler
        megapixelID = "model"
    }

    // MARK: - 生成

    func generate() async {
        guard isConfigured else { lastError = SDError.notConfigured.localizedDescription; return }
        guard !isGenerating else { return }
        isGenerating = true
        lastError = nil
        currentImages = []
        currentVideo = nil
        progress = 0
        stageText = "提交任务"
        startedAt = Date()
        elapsed = 0
        startTimer()

        var request = GenRequest(prompt: prompt)
        request.negativePrompt = negativePrompt
        request.width = Int(width)
        request.height = Int(height)
        request.steps = Int(steps)
        request.cfg = cfgScale
        request.seed = Int(seed)
        request.batchCount = Int(batchCount)
        request.sampler = sampler
        request.scheduler = scheduler
        request.cacheMode = cacheMode
        request.outputFormat = outputFormat
        request.loras = loras
        request.strength = strength
        request.video = videoMode
        request.videoFrames = Int(videoFrames)
        request.fps = Int(fps)
        if let initImage, !videoMode {
            request.initImageDataURL = "data:image/png;base64," + initImage.base64EncodedString()
        }

        do {
            let accepted = try await api.submit(request)
            activeJobID = accepted.id
            stageText = "排队中"
            try await poll(jobID: accepted.id)
        } catch {
            fail(error.localizedDescription)
        }
    }

    func cancel() {
        guard let id = activeJobID else { return }
        Task { try? await api.cancel(id) }
        fail("已请求取消")
    }

    private func poll(jobID: String) async throws {
        let deadline = Date().addingTimeInterval(1800)
        while Date() < deadline {
            try await Task.sleep(nanoseconds: 800_000_000)
            let snapshot = try await api.job(jobID)
            progress = snapshot.progress.fraction
            let text = snapshot.progress.display
            if !text.isEmpty { stageText = text } else if snapshot.isQueued { stageText = "排队中" }
            if snapshot.isFinished {
                if let video = snapshot.video {
                    finishVideo(video)
                } else {
                    finish(images: snapshot.images)
                }
                return
            }
            if snapshot.isFailed {
                fail(snapshot.errorMessage ?? "任务失败（\(snapshot.status)）")
                return
            }
        }
        fail("等待超时")
    }

    private func finishVideo(_ data: Data) {
        stopTimer()
        isGenerating = false
        activeJobID = nil
        progress = 1
        stageText = "完成"
        currentVideo = data
        appendHistory(video: data)
    }

    private func finish(images: [Data]) {
        stopTimer()
        isGenerating = false
        activeJobID = nil
        progress = 1
        stageText = "完成"
        currentImages = images
        if !images.isEmpty { appendHistory(images) }
    }

    private func fail(_ message: String) {
        stopTimer()
        isGenerating = false
        activeJobID = nil
        lastError = message
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let start = self.startedAt else { return }
            Task { @MainActor in self.elapsed = Date().timeIntervalSince(start) }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - DGL（只读：这个 build 运行脚本会让服务端崩溃）

    func loadDGL() async {
        guard isConfigured else { return }
        dglError = nil
        do {
            let (dir, scripts) = try await api.dglScripts()
            dglDirectory = dir
            dglScripts = scripts
        } catch {
            dglError = error.localizedDescription
        }
    }

    func loadDGLSource(_ name: String) async {
        do { dglSource = try await api.dglSource(name: name) }
        catch { dglError = error.localizedDescription }
    }

    /// 生成在电脑上执行该脚本的命令
    func dglRunCommand(_ name: String) -> String {
        "cd /d \"D:\\sd.cpp\" && sd-cli.exe -M dgl --script \"dgl\\\(name)\" -o out.png"
    }

    // MARK: - 历史

    struct HistoryItem: Identifiable, Codable {
        var id: UUID
        var date: Date
        var prompt: String
        var steps: Int
        var width: Int
        var height: Int
        var seed: Int
        var files: [String]
        var isVideo: Bool?

        var video: Bool { isVideo == true }
    }

    private var historyDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("History", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func appendHistory(_ images: [Data]) {
        var names: [String] = []
        for (index, data) in images.enumerated() {
            let name = "\(UUID().uuidString)-\(index).\(outputFormat == "jpeg" ? "jpg" : "png")"
            try? data.write(to: historyDir.appendingPathComponent(name))
            names.append(name)
        }
        let item = HistoryItem(id: UUID(), date: Date(), prompt: prompt, steps: Int(steps),
                               width: Int(width), height: Int(height), seed: Int(seed),
                               files: names, isVideo: false)
        history.insert(item, at: 0)
        if history.count > 60 { history = Array(history.prefix(60)) }
        persistHistory()
    }

    private func appendHistory(video data: Data) {
        let name = "\(UUID().uuidString).webm"
        try? data.write(to: historyDir.appendingPathComponent(name))
        let item = HistoryItem(id: UUID(), date: Date(), prompt: prompt, steps: Int(steps),
                               width: Int(width), height: Int(height), seed: Int(seed),
                               files: [name], isVideo: true)
        history.insert(item, at: 0)
        if history.count > 60 { history = Array(history.prefix(60)) }
        persistHistory()
    }

    func imageURL(named name: String) -> URL { historyDir.appendingPathComponent(name) }

    func deleteHistory(_ item: HistoryItem) {
        for name in item.files {
            try? FileManager.default.removeItem(at: historyDir.appendingPathComponent(name))
        }
        history.removeAll { $0.id == item.id }
        persistHistory()
    }

    func clearHistory() {
        for item in history {
            for name in item.files {
                try? FileManager.default.removeItem(at: historyDir.appendingPathComponent(name))
            }
        }
        history = []
        persistHistory()
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: "history")
        }
        persistParams()
    }

    private func loadHistory() {
        if let data = defaults.data(forKey: "history"),
           let items = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            history = items
        }
    }

    // MARK: - 参数持久化

    func persistParams() {
        let dict: [String: Any] = [
            "prompt": prompt, "negative": negativePrompt,
            "width": width, "height": height, "steps": steps,
            "cfg": cfgScale, "seed": seed, "batch": batchCount,
            "sampler": sampler, "scheduler": scheduler,
            "cache": cacheMode, "recipe": recipeID,
            "aspect": aspectID, "mp": megapixelID, "format": outputFormat,
            "strength": strength, "video": videoMode, "frames": videoFrames, "fps": fps,
            "loras": loras.map { ["path": $0.path, "multiplier": $0.multiplier,
                                  "is_high_noise": $0.isHighNoise] }
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dict) {
            defaults.set(data, forKey: "params")
        }
    }

    private func applyParams(_ dict: [String: Any]) {
        prompt = dict["prompt"] as? String ?? prompt
        negativePrompt = dict["negative"] as? String ?? negativePrompt
        width = (dict["width"] as? NSNumber)?.doubleValue ?? width
        height = (dict["height"] as? NSNumber)?.doubleValue ?? height
        steps = (dict["steps"] as? NSNumber)?.doubleValue ?? steps
        cfgScale = (dict["cfg"] as? NSNumber)?.doubleValue ?? cfgScale
        seed = (dict["seed"] as? NSNumber)?.doubleValue ?? seed
        batchCount = (dict["batch"] as? NSNumber)?.doubleValue ?? batchCount
        sampler = dict["sampler"] as? String ?? sampler
        scheduler = dict["scheduler"] as? String ?? scheduler
        cacheMode = dict["cache"] as? String ?? cacheMode
        recipeID = dict["recipe"] as? String ?? recipeID
        aspectID = dict["aspect"] as? String ?? aspectID
        megapixelID = dict["mp"] as? String ?? megapixelID
        outputFormat = dict["format"] as? String ?? outputFormat
        strength = (dict["strength"] as? NSNumber)?.doubleValue ?? strength
        videoMode = dict["video"] as? Bool ?? videoMode
        videoFrames = (dict["frames"] as? NSNumber)?.doubleValue ?? videoFrames
        fps = (dict["fps"] as? NSNumber)?.doubleValue ?? fps
        if let raw = dict["loras"] as? [[String: Any]] {
            loras = raw.compactMap { item in
                guard let path = item["path"] as? String else { return nil }
                return LoraRef(path: path,
                               multiplier: (item["multiplier"] as? NSNumber)?.doubleValue ?? 1,
                               isHighNoise: item["is_high_noise"] as? Bool ?? false)
            }
        }
    }
}
