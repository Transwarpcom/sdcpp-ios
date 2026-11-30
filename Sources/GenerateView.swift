import SwiftUI
import Photos

struct GenerateView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $state.prompt)
                        .frame(minHeight: 96)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("提示词")
                }

                Section {
                    DisclosureGroup("反向提示词") {
                        TextEditor(text: $state.negativePrompt)
                            .frame(minHeight: 60)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                // MARK: 比例 与 分辨率 分开
                Section {
                    Picker("比例", selection: $state.aspectID) {
                        ForEach(Aspect.all) { aspect in
                            Text(aspect.title).tag(aspect.id)
                        }
                    }
                    .pickerStyle(.menu)

                    Picker("分辨率", selection: $state.megapixelID) {
                        ForEach(Megapixel.all) { tier in
                            Text(tier.title).tag(tier.id)
                        }
                    }
                    .pickerStyle(.menu)

                    // 由 比例 × 分辨率 推出来的实际像素
                    LabeledContent("输出尺寸") {
                        Text(state.resolvedSizeText).monospacedDigit()
                    }
                    HStack {
                        Button {
                            state.swapOrientation()
                        } label: {
                            Label("交换宽高", systemImage: "arrow.left.arrow.right")
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Text(state.pixelCountText).font(.footnote).foregroundStyle(.secondary)
                    }
                    DisclosureGroup("手动微调") {
                        Stepper("宽 \(Int(state.width))", value: $state.width, in: 256...2048, step: 64)
                        Stepper("高 \(Int(state.height))", value: $state.height, in: 256...2048, step: 64)
                    }
                } header: {
                    Text("画面")
                } footer: {
                    Text("比例决定长宽关系，分辨率决定总像素；改任意一个都会按比例重算另一边，并对齐到 64 的倍数。")
                }

                Section("采样") {
                    Stepper("步数 \(Int(state.steps))", value: $state.steps, in: 1...80)
                    HStack {
                        Text("CFG")
                        Slider(value: $state.cfgScale, in: 0...10, step: 0.1)
                        Text(String(format: "%.1f", state.cfgScale)).monospacedDigit()
                    }
                    Picker("采样器", selection: $state.sampler) {
                        Text("default").tag("default")
                        ForEach(Sampler.all, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("调度器", selection: $state.scheduler) {
                        Text("default").tag("default")
                        ForEach(Scheduler.all, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("步缓存", selection: $state.cacheMode) {
                        Text("关闭").tag("disabled")
                        Text("cache-dit").tag("cache-dit")
                        Text("easycache").tag("easycache")
                    }
                }

                Section("输出") {
                    HStack {
                        Stepper(state.seed < 0 ? "种子 随机" : "种子 \(Int(state.seed))",
                                value: $state.seed, in: -1...999999)
                        Button {
                            state.seed = -1
                        } label: {
                            Image(systemName: "dice")
                        }
                        .buttonStyle(.plain)
                    }
                    Stepper("批量 \(Int(state.batchCount)) 张", value: $state.batchCount, in: 1...8)
                    Picker("格式", selection: $state.outputFormat) {
                        Text("png").tag("png")
                        Text("jpeg").tag("jpeg")
                    }
                }

                if state.isGenerating {
                    Section {
                        ProgressView(value: state.progress)
                        HStack {
                            Text(state.stageText.isEmpty ? "生成中" : state.stageText)
                            Spacer()
                            Text("\(Int(state.elapsed)) s").monospacedDigit()
                        }
                        .font(.footnote)
                        Button("取消", role: .destructive) { state.cancel() }
                    }
                } else {
                    Section {
                        Button {
                            Task {
                                await state.generate()
                                state.persistParams()
                            }
                        } label: {
                            Label("生成", systemImage: "sparkles").fontWeight(.semibold)
                        }
                        .disabled(!state.isConfigured || state.prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                if let error = state.lastError {
                    Section("出错了") {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }

                if !state.currentImages.isEmpty {
                    Section("结果") {
                        ForEach(Array(state.currentImages.enumerated()), id: \.offset) { _, data in
                            if let image = UIImage(data: data) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .contextMenu {
                                        Button("保存到相册") { PhotoSaver.save(image) }
                                    }
                            }
                        }
                        Button("全部保存到相册") {
                            for data in state.currentImages {
                                if let image = UIImage(data: data) { PhotoSaver.save(image) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("SD Remote")
            .refreshable { await state.refresh() }
            .onAppear { state.applyResolvedSize() }
            .onChange(of: state.aspectID) { _ in state.applyResolvedSize() }
            .onChange(of: state.megapixelID) { _ in state.applyResolvedSize() }
        }
    }
}

// MARK: - 比例 / 分辨率

struct Aspect: Identifiable, Hashable {
    let id: String
    let title: String
    let w: Double
    let h: Double

    static let all: [Aspect] = [
        Aspect(id: "1:1", title: "1:1", w: 1, h: 1),
        Aspect(id: "4:3", title: "4:3", w: 4, h: 3),
        Aspect(id: "3:4", title: "3:4", w: 3, h: 4),
        Aspect(id: "16:9", title: "16:9", w: 16, h: 9),
        Aspect(id: "9:16", title: "9:16", w: 9, h: 16),
        Aspect(id: "3:2", title: "3:2", w: 3, h: 2),
        Aspect(id: "2:3", title: "2:3", w: 2, h: 3),
        Aspect(id: "free", title: "自由（不锁比例）", w: 0, h: 0)
    ]

    static func find(_ id: String) -> Aspect { all.first { $0.id == id } ?? all[0] }
}

struct Megapixel: Identifiable, Hashable {
    let id: String
    let title: String
    let megapixels: Double?

    static let all: [Megapixel] = [
        Megapixel(id: "model", title: "模型默认", megapixels: nil),
        Megapixel(id: "0.25", title: "0.25 MP · 512²", megapixels: 0.25),
        Megapixel(id: "1", title: "1 MP · 1024²", megapixels: 1.0),
        Megapixel(id: "2.25", title: "2.25 MP · 1536²", megapixels: 2.25),
        Megapixel(id: "4", title: "4 MP · 2048²", megapixels: 4.0)
    ]

    static func find(_ id: String) -> Megapixel { all.first { $0.id == id } ?? all[2] }
}

enum Sampler {
    static let all = ["euler", "euler_a", "heun", "dpm2", "dpm++2s_a", "dpm++2m",
                      "dpm++2mv2", "ipndm", "ipndm_v", "lcm", "ddim_trailing", "tcd",
                      "res_multistep", "res_2s", "er_sde", "euler_a_cfg_pp", "euler_ge",
                      "dpm++2m_sde", "lms"]
}

enum Scheduler {
    static let all = ["discrete", "normal", "karras", "exponential", "ays", "gits",
                      "sgm_uniform", "simple", "smoothstep", "kl_optimal", "lcm",
                      "bong_tangent", "beta", "logit_normal"]
}

enum PhotoSaver {
    static func save(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }
}
