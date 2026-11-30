import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        TabView {
            GenerateView()
                .tabItem { Label("生成", systemImage: "wand.and.stars") }
            ModelsView()
                .tabItem { Label("模型", systemImage: "square.stack.3d.up") }
            HistoryView()
                .tabItem { Label("历史", systemImage: "photo.on.rectangle") }
            DGLView()
                .tabItem { Label("DGL", systemImage: "curlybraces") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .task {
            await state.refresh()
            await state.loadCapabilities()
        }
    }
}
