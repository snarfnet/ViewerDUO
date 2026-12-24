import SwiftUI
import UIKit

@main
struct ViewerDUOApp: App {
    @StateObject private var library = Library()
    @StateObject private var settings = DuoSettings()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .environmentObject(settings)
                .tint(settings.desk.accent)
                .onOpenURL { url in
                    Task { await library.importAndOpen(url) }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    // The windows follow the desk, not the device, so the device's own light or dark is asked of the screen.
                    if phase == .active { settings.systemIsDark = Self.deviceIsDark }
                    if phase == .background { library.flush() }
                }
        }
    }

    private static var deviceIsDark: Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.traitCollection.userInterfaceStyle == .dark
    }
}
