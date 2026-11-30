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
                        }
                    }
                }

                Section {
                    Text("说明：DGL 运行接口在当前 sd-server 版本上会让进程崩溃，所以这里只做查看。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
