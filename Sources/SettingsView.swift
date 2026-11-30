import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var urlDraft = ""
    @State private var keyDraft = ""
    @State private var showKey = false
    @State private var probe = ""
    @State private var probing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://sd.example.com", text: $urlDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    HStack {
                        if showKey {
                            TextField("API Key", text: $keyDraft)
                        } else {
                            SecureField("API Key", text: $keyDraft)
                        }
                        Button { showKey.toggle() } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button("保存并测试") {
                        state.baseURL = ServerConfig.normalize(urlDraft)
                        state.apiKey = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { await test() }
                    }
                    .disabled(urlDraft.isEmpty)
                    if probing { ProgressView() }
                    if !probe.isEmpty {
                        Text(probe).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("后端")
                } footer: {
                    Text("地址存 UserDefaults，Key 存系统钥匙串。换设备不会自动同步。")
                }

                Section("服务器能力") {
                    if state.capabilities.isEmpty {
                        Text("还没读取").foregroundStyle(.secondary)
                    } else {
                        if let samplers = state.capabilities["samplers"] as? [String] {
                            LabeledContent("采样器", value: "\(samplers.count) 个")
                        }
                        if let schedulers = state.capabilities["schedulers"] as? [String] {
                            LabeledContent("调度器", value: "\(schedulers.count) 个")
                        }
                        if let loras = state.capabilities["loras"] as? [Any] {
                            LabeledContent("LoRA", value: "\(loras.count) 个")
                        }
                        if let limits = state.capabilities["limits"] as? [String: Any] {
                            LabeledContent("最大宽", value: "\(limits["max_width"] ?? "-")")
                            LabeledContent("最大高", value: "\(limits["max_height"] ?? "-")")
                            LabeledContent("最大批量", value: "\(limits["max_batch_count"] ?? "-")")
                        }
                    }
                    Button("重新读取") { Task { await state.loadCapabilities() } }
                }

                Section("维护") {
                    Button("刷新模型目录") { Task { await state.refresh() } }
                    Button("清空历史", role: .destructive) { state.clearHistory() }
                    Button("清除已保存的 Key", role: .destructive) {
                        keyDraft = ""
                        state.apiKey = ""
                    }
                }

                Section {
                    Text("SDCppRemote 1.1 · 开源 MIT").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .onAppear {
                urlDraft = state.baseURL
                keyDraft = state.apiKey
            }
        }
    }

    private func test() async {
        probing = true
        probe = ""
        defer { probing = false }
        do {
            let status = try await state.api.status()
            probe = "连接正常 · 状态 \(status.state)" +
                (status.recipeID.map { " · recipe \($0)" } ?? "")
        } catch {
            probe = error.localizedDescription
        }
    }
}
