import SwiftUI

@main
struct ActionHubApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var hub = HubClient.shared
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(hub) }
    }
}
