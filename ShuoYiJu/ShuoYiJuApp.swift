import SwiftUI

@main
struct ShuoYiJuApp: App {
    @StateObject private var settings = SettingsStore.shared
    @StateObject private var engine = AlarmEngine.shared
    @StateObject private var home = HomeViewModel(settings: SettingsStore.shared)

    init() {
        AlarmEngine.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(engine)
                .environmentObject(home)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}
