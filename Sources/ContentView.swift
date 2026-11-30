import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var config: ServerConfig
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            GenerateView()
                .navigationTitle("SD Remote")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
                .sheet(isPresented: $showSettings) {
                    SettingsView()
                        .environmentObject(config)
                }
        }
    }
}
