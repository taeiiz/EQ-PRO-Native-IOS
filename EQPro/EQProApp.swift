import SwiftUI

@main
struct EQProApp: App {
    @StateObject private var audio = AudioEngineManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(audio)
                .environmentObject(audio.meters)
                .preferredColorScheme(.dark)
        }
    }
}
