import SwiftUI

@main
struct ORB3iOSApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.engine)
                .onAppear { model.loadVocabulary() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showSession = false

    var body: some View {
        ZStack {
            DreamyBackground()
            HomeView(onStart: { showSession = true })
        }
        .fullScreenCover(isPresented: $showSession) {
            SessionView()
        }
        .preferredColorScheme(.light)
    }
}
