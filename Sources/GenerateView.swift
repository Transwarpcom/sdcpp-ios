import SwiftUI
import Photos

struct GenerateView: View {
    @EnvironmentObject private var config: ServerConfig

    @State private var prompt = "Full-color outdoor photograph, an enormous curved concrete shell rises out of a green meadow at low golden light, its inner face in cool shadow."
    @State private var steps = 16.0
    @State private var width = 1024.0
    @State private var height = 1024.0
    @State private var seed = -1.0
    @State private var busy = false
    @State private var elapsed: Double = 0
    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var timer: Timer?

    var body: some View {
        Form {
            Section("提示词") {
                TextEditor(text: $prompt)
                    .frame(minHeight: 110)
                    .textInputAutocapitalization(.never)
            }

            Section("参数") {
                Stepper("步数 \(Int(steps))", value: $steps, in: 1...60)
                Stepper("宽度 \(Int(width))", value: $width, in: 256...2048, step: 64)
                Stepper("高度 \(Int(height))", value: $height, in: 256...2048, step: 64)
                Stepper(seed < 0 ? "种子 随机" : "种子 \(Int(seed))", value: $seed, in: -1...999999)
            }

            Section {
                Button {
                    Task { await generate() }
                } label: {
                    HStack {
                        Text(busy ? "生成中…" : "生成")
                            .fontWeight(.semibold)
                        Spacer()
                        if busy {
                            Text("\(Int(elapsed)) s").foregroundStyle(.secondary)
                            ProgressView()
                        }
                    }
                }
                .disabled(busy || !config.isConfigured || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if let errorText {
                Section("出错了") {
                    Text(errorText).font(.footnote).foregroundStyle(.red)
                }
            }

            if let image {
                Section("结果") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Button("保存到相册") { saveToPhotos(image) }
                }
            }

            if !config.isConfigured {
                Section {
                    Text("还没配置后端：点右上角齿轮，填地址和 API Key。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func generate() async {
        busy = true
        errorText = nil
        elapsed = 0
        let started = Date()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            elapsed = Date().timeIntervalSince(started)
        }

        let client = SDClient(baseURL: config.baseURL, apiKey: config.apiKey)
        var request = GenerateRequest(prompt: prompt)
        request.steps = Int(steps)
        request.width = Int(width)
        request.height = Int(height)
        request.seed = Int(seed)

        do {
            let data = try await client.generate(request)
            guard let ui = UIImage(data: data) else { throw SDError.decode("返回的不是图片") }
            image = ui
        } catch {
            errorText = error.localizedDescription
        }

        timer?.invalidate()
        timer = nil
        busy = false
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
