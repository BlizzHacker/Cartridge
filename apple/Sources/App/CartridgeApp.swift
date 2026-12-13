import SwiftUI

@main
struct CartridgeApp: App {
    #if !os(tvOS)
    @StateObject private var server = LocalBundleServer()
    #endif

    var body: some Scene {
        WindowGroup {
            #if os(tvOS)
            CartridgeTVView()
                .preferredColorScheme(.dark)
            #else
            ZStack {
                Color.black.ignoresSafeArea()
                if let url = server.baseURL {
                    CartridgeWebView(url: url)
                        .ignoresSafeArea()
                } else if let err = server.errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "gamecontroller")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text("Cartridge failed to start")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(.white)
                        Text("Loading Cartridge…")
                            .foregroundStyle(.white)
                    }
                }
            }
            .preferredColorScheme(.dark)
            .task {
                server.start()
            }
            #endif
        }
        #if os(visionOS)
        .defaultSize(width: 1280, height: 800)
        #endif
    }
}
