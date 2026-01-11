import SwiftUI

@main
struct TorchslitApp: App {
    @StateObject private var cameraManager = CameraManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(cameraManager)
                .preferredColorScheme(.dark)
        }
    }
}
