import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var config: ServerConfig
    @Environment(\.dismiss) private var dismiss

    @State private var urlDraft: String = ""
    @State private var keyDraft: String = ""
    @State private var probeResult: String = ""
    @State private var probing = false
    @State private var showKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://sd.example.com", text: $urlDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    HStack {
                        Group {
                            if showKey {
                                TextField("API Key", text: $keyDraft)
                            } else {
                                SecureField("API Key", text: $keyDraft)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        Button {
                            showKey.toggle()
                        } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("后端")
                } footer: {
                    Text("地址和 Key 都会存在本机：地址在 UserDefaults，Key 在系统钥匙串。换设备不会自动同步。")
                }

                Section {
                    Button {
                        Task { await probe() }
                    } label: {
                        HStack {
                            Text("测试连接")
                            Spacer()
                            if probing { ProgressView() }
                        }
                    }
                    .disabled(probing)

                    if !probeResult.isEmpty {
                        Text(probeResult)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button("清除已保存的 Key", role: .destructive) {
                        keyDraft = ""
                        config.apiKey = ""
                    }
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        config.baseURL = ServerConfig.normalize(urlDraft)
                        config.apiKey = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        config.save()
                        dismiss()
                    }
                    .disabled(urlDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                urlDraft = config.baseURL
                keyDraft = config.apiKey
            }
        }
    }

    private func probe() async {
        probing = true
        probeResult = ""
        defer { probing = false }
        let client = SDClient(baseURL: ServerConfig.normalize(urlDraft),
                              apiKey: keyDraft.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            let state = try await client.status()
            probeResult = "连接正常，服务器状态：\(state)"
        } catch {
            probeResult = error.localizedDescription
        }
    }
}
