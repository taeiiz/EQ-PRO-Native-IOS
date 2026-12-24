import SwiftUI

@main
struct EQProApp: App {
    @StateObject private var audio = AudioEngineManager()
    @StateObject private var themeStore = ThemeStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(audio)
                .environmentObject(audio.meters)
                .environmentObject(themeStore)
                .preferredColorScheme(.dark)
        }
    }
}
