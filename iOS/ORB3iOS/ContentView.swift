import SwiftUI

struct ContentView: View {
    @StateObject private var camera = CameraModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            CameraPreview(session: camera.session)
                .ignoresSafeArea()

            VStack(spacing: 8) {
                Text("ORB3 iOS")
                    .font(.headline)
                Text(camera.status)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial)
        }
        .task {
            camera.start()
        }
        .onDisappear {
            camera.stop()
        }
    }
}
