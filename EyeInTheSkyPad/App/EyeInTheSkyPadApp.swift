import SwiftUI

@main
struct EyeInTheSkyPadApp: App {
    @StateObject private var store = SettingsStore()
    @StateObject private var receiver = MultiviewReceiver()
    @StateObject private var sender = ReturnFeedSender()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(receiver)
                .environmentObject(sender)
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
                .statusBarHidden()
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                    AudioSessionManager.shared.activate()
                    receiver.apply(store.settings.multiview)
                    sender.apply(store.settings.returnFeed)
                }
                .onChange(of: store.settings.multiview) { _, new in receiver.apply(new) }
                .onChange(of: store.settings.returnFeed) { _, new in sender.apply(new) }
        }
    }
}
