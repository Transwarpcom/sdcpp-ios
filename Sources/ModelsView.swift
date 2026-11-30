import SwiftUI

struct ModelsView: View {
    @EnvironmentObject private var state: AppState
    @State private var search = ""

    private var filtered: [Recipe] {
        guard !search.isEmpty else { return state.recipes }
        return state.recipes.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.id.contains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("服务端状态") {
                    if let status = state.status {
                        LabeledContent("状态", value: status.state)
                        if let recipe = status.recipeID { LabeledContent("已加载 recipe", value: recipe) }
                        ForEach(status.slotFiles.sorted(by: { $0.key < $1.key }), id: \.key) { slot, file in
                            LabeledContent(slot, value: file.split(separator: "/").last.map(String.init) ?? file)
                        }
                    } else {
                        Text("还没取到状态").foregroundStyle(.secondary)
                    }
                    Button("刷新目录与状态") {
                        Task {
                            await state.refresh()
                            await state.loadCapabilities()
                        }
                    }
                    if let url = URL(string: state.baseURL) {
                        Link("在浏览器里加载模型（最稳）", destination: url)
                    }
                }

                Section {
                    Toggle("使用本次请求指定模型", isOn: Binding(
                        get: { !state.useServerModels },
                        set: { state.useServerModels = !$0 }))
                    Text("关掉时按服务端当前已加载的模型出图；打开时会把下面选的 recipe 和槽位文件一起发给服务端。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Recipe") {
                    TextField("搜索", text: $search)
                    ForEach(filtered) { recipe in
                        Button {
                            state.recipeID = recipe.id
                            state.applyDefaults(from: recipe)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(recipe.name).font(.body)
                                    Text(recipe.id).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if state.recipeID == recipe.id {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let recipe = state.recipe {
                    Section("槽位文件") {
                        ForEach(recipe.slotIDs, id: \.self) { slot in
                            Picker(slot, selection: Binding(
                                get: { state.slotFiles[slot] ?? "" },
                                set: { state.slotFiles[slot] = $0 })) {
                                Text("未选择").tag("")
                                ForEach(candidates(for: slot)) { file in
                                    Text(file.name).tag(file.id)
                                }
                            }
                        }
                        Button("从服务端现状填入") {
                            for (slot, file) in state.status?.slotFiles ?? [:] {
                                state.slotFiles[slot] = file
                            }
                        }
                    }
                }

                if let error = state.catalogError {
                    Section("错误") {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("模型")
        }
    }

    /// 槽位 id → 文件分类的粗略映射
    private func candidates(for slot: String) -> [ModelFile] {
        let category: String
        switch slot {
        case "diffusion_model": category = "diffusion_models"
        case "llm", "te", "text_encoder": category = "text_encoders"
        case "vae", "tae": category = "vae"
        case "controlnet": category = "controlnet"
        default: category = ""
        }
        let matched = state.files.filter { category.isEmpty || $0.category == category }
        return matched.isEmpty ? state.files : matched
    }
}
