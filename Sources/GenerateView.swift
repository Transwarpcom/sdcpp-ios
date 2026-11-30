import SwiftUI
import Photos

struct GenerateView: View {
    @EnvironmentObject private var state: AppState

    private let sizes: [(String, Double, Double)] = [
        ("1:1 1024", 1024, 1024), ("3:4 896", 896, 1152), ("4:3 1152", 1152, 896),
        ("9:16 896", 896, 1536), ("16:9 1536", 1536, 896), ("2K 2048", 2048, 2048)
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $state.prompt)
                        .frame(minHeight: 100)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("提示词")
                }

                Section("尺寸") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sizes, id: \.0) { item in
                                Button(item.0) {
                                    state.width = item.1
                                    state.height = item.2
                                }
                                .buttonStyle(.bordered)
                                .tint(abs(state.width - item.1) < 1 && abs(state.height - item.2) < 1
                                      ? .accentColor : .secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Stepper("宽 \(Int(state.width))", value: $state.width, in: 256...2048, step: 64)
                    Stepper("高 \(Int(state.height))", value: $state.height, in: 256...2048, step: 64)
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
                    Stepper(state.seed < 0 ? "种子 随机" : "种子 \(Int(state.seed))",
                            value: $state.seed, in: -1...999999)
                    Stepper("批量 \(Int(state.batchCount)) 张", value: $state.batchCount, in: 1...8)
                }

                if !state.isGenerating {
                    Section {
                        Button {
                            Task { await state.generate(); state.persistParams() }
                        } label: {
                            Label("生成", systemImage: "sparkles").fontWeight(.semibold)
                        }
                        .disabled(!state.isConfigured || state.prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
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
                                        Button("保存到相册") { saveToPhotos(image) }
                                    }
                            }
                        }
                        Button("全部保存到相册") {
                            for data in state.currentImages {
                                if let image = UIImage(data: data) { saveToPhotos(image) }
                            }
                        }
                    }
                }

                Section {
                    Text(state.useServerModels
                         ? "当前使用服务端已加载的模型；到「模型」页可以换模型。"
                         : "将在本次请求里带上选中的模型（recipe + 槽位文件）。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("SD Remote")
        }
    }

    private func saveToPhotos(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }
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
