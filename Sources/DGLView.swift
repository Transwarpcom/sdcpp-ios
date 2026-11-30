import SwiftUI

/// DGL 脚本浏览。
/// 实测：POST /sdcpp/v1/dgl/jobs 会让当前 sd-server 直接断开连接（进程崩溃两次），
/// 因此这里只做只读查看，不放运行按钮。
struct DGLView: View {
    @EnvironmentObject private var state: AppState
    @State private var selected: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("脚本目录", value: state.dglDirectory)
                    Button("刷新脚本列表") { Task { await state.loadDGL() } }
                }

                if let error = state.dglError {
                    Section("错误") { Text(error).font(.footnote).foregroundStyle(.red) }
                }

                Section("脚本") {
                    if state.dglScripts.isEmpty {
                        Text("目录里还没有 .dgl 脚本。把脚本放进服务端 dgl 目录后点刷新。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(state.dglScripts, id: \.self) { name in
                            Button {
                                selected = name
                                Task { await state.loadDGLSource(name) }
                            } label: {
                                HStack {
                                    Text(name)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            }
                            .contextMenu {
                                Button("复制运行命令") {
                                    UIPasteboard.general.string = state.dglRunCommand(name)
                                }
                            }
                        }
                    }
                }

                Section {
                    NavigationLink("内置函数速查（image::save / video::save …）") {
                        DGLBuiltinsView()
                    }
                }

                Section {
                    if let name = selected {
                        Button {
                            UIPasteboard.general.string = state.dglRunCommand(name)
                        } label: {
                            Label("复制在电脑上运行的命令", systemImage: "doc.on.doc")
                        }
                        Text(state.dglRunCommand(name))
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("在电脑上跑")
                } footer: {
                    Text("服务端的 DGL 运行接口（POST /dgl/jobs）在当前版本会让进程直接崩溃，实测两次。所以手机上只做查看，运行请复制上面的命令到电脑执行。")
                }
            }
            .navigationTitle("DGL")
            .task { await state.loadDGL() }
            .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
                NavigationStack {
                    ScrollView {
                        Text(state.dglSource)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .navigationTitle(selected ?? "脚本")
                    .toolbar { Button("关闭") { selected = nil } }
                }
            }
        }
    }
}


/// DGL 内置函数目录（构建时打进 Resources/dgl-builtins.md）
struct DGLBuiltinsView: View {
    @State private var text = ""
    @State private var query = ""

    private var lines: [String] {
        let all = text.split(separator: "\n").map(String.init).filter { $0.hasPrefix("|") }
        guard !query.isEmpty else { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            Section {
                TextField("搜索函数名", text: $query)
            }
            Section("共 \(lines.count) 条") {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("DGL 函数")
        .task {
            if text.isEmpty,
               let url = Bundle.main.url(forResource: "dgl-builtins", withExtension: "md"),
               let content = try? String(contentsOf: url, encoding: .utf8) {
                text = content
            }
        }
    }
}
