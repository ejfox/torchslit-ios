import SwiftUI

@main
struct TorchslitApp: App {
    @StateObject private var torch = TorchController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(torch)
                .preferredColorScheme(.dark)
        }
    }
}
