import SwiftUI

@main
struct SDCppRemoteApp: App {
    @StateObject private var config = ServerConfig()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(config)
        }
    }
}
