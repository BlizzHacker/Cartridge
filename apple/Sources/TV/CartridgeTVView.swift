#if os(tvOS)
import Foundation
import GameController
import SwiftUI

struct TVPlatform: Identifiable, Decodable, Hashable {
    let id: Int
    let slug: String
    let name: String
    let romCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, slug, name
        case romCount = "rom_count"
    }
}

struct TVRom: Identifiable, Decodable, Hashable {
    let id: Int
    let name: String
    let platformSlug: String?
    let urlCover: String?
    let summary: String?
    let fsSizeBytes: Int64?

    enum CodingKeys: String, CodingKey {
        case id, name, summary
        case platformSlug = "platform_slug"
        case urlCover = "url_cover"
        case fsSizeBytes = "fs_size_bytes"
    }
}

private struct TVRomPage: Decodable {
    let items: [TVRom]
}

@MainActor
final class CartridgeTVStore: ObservableObject {
    @Published var serverInput: String = UserDefaults.standard.string(forKey: "cartridge.tv.server") ?? ""
    @Published var apiToken: String = UserDefaults.standard.string(forKey: "cartridge.tv.token") ?? ""
    @Published var platforms: [TVPlatform] = []
    @Published var selectedPlatform: TVPlatform?
    @Published var roms: [TVRom] = []
    @Published var selectedRom: TVRom?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var connectedControllers: Int = GCController.controllers().count

    var baseURL: URL? { CartridgeModel.normalizeServerURL(serverInput) }

    func refreshControllers() {
        connectedControllers = GCController.controllers().count
    }

    func connect() async {
        guard let base = baseURL else {
            errorMessage = "Enter a valid RomM or ROMarr server address (e.g. http://192.168.0.5:8080)."
            return
        }
        UserDefaults.standard.set(serverInput, forKey: "cartridge.tv.server")
        UserDefaults.standard.set(apiToken, forKey: "cartridge.tv.token")
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }

        guard let url = CartridgeModel.rommAPIURL(base: base, path: "/api/platforms") else {
            errorMessage = "Could not build /api/platforms URL."
            return
        }
        do {
            let data = try await fetch(url: url)
            let decoded = try JSONDecoder().decode([TVPlatform].self, from: data)
            platforms = decoded.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            if let first = platforms.first {
                await selectPlatform(first)
            }
        } catch {
            errorMessage = "Could not reach \(base.absoluteString): \(error.localizedDescription)"
        }
    }

    func selectPlatform(_ platform: TVPlatform) async {
        selectedPlatform = platform
        guard let base = baseURL,
              let url = CartridgeModel.rommAPIURL(base: base, path: "/api/roms?platform_id=\(platform.id)&limit=100") else {
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await fetch(url: url)
            if let page = try? JSONDecoder().decode(TVRomPage.self, from: data) {
                roms = page.items
            } else {
                roms = (try? JSONDecoder().decode([TVRom].self, from: data)) ?? []
            }
        } catch {
            errorMessage = "Failed to load games for \(platform.name): \(error.localizedDescription)"
        }
    }

    func coverURL(for rom: TVRom) -> URL? {
        guard let raw = rom.urlCover, !raw.isEmpty else { return nil }
        if raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") {
            return URL(string: raw)
        }
        guard let base = baseURL else { return nil }
        return CartridgeModel.rommAPIURL(base: base, path: raw)
    }

    private func fetch(url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let token = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(token, forHTTPHeaderField: "X-Api-Key")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

struct CartridgeTVView: View {
    @StateObject private var store = CartridgeTVStore()

    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 280), spacing: 36)]

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.07, blue: 0.11), Color.black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                if store.platforms.isEmpty {
                    connectView
                } else {
                    libraryView
                }
            }
            .sheet(item: $store.selectedRom) { rom in
                romDetailView(rom)
            }
            .task {
                store.refreshControllers()
                if !store.serverInput.isEmpty {
                    await store.connect()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
                store.refreshControllers()
            }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
                store.refreshControllers()
            }
        }
    }

    private var connectView: some View {
        VStack(spacing: 32) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green)
            Text("Cartridge for Apple TV")
                .font(.largeTitle.bold())
            Text("Connect to your RomM or ROMarr server to browse and play your library with Siri Remote or a Bluetooth gamepad.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 760)

            VStack(spacing: 20) {
                TextField("Server URL (e.g. http://192.168.0.5:8080)", text: $store.serverInput)
                    .frame(maxWidth: 700)
                TextField("Optional API Token / Key", text: $store.apiToken)
                    .frame(maxWidth: 700)
                Button {
                    Task { await store.connect() }
                } label: {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        Label("Connect Library", systemImage: "bolt.horizontal.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            if let err = store.errorMessage {
                Text(err)
                    .foregroundStyle(.orange)
                    .font(.footnote)
            }
        }
        .padding(60)
    }

    private var libraryView: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Label("Cartridge", systemImage: "gamecontroller.fill")
                    .font(.title2.bold())
                    .foregroundStyle(.green)
                Spacer()
                Label(
                    store.connectedControllers > 0
                        ? "\(store.connectedControllers) Controller\(store.connectedControllers == 1 ? "" : "s")"
                        : "Siri Remote",
                    systemImage: store.connectedControllers > 0 ? "gamecontroller" : "appletvremote.gen4"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                Button("Switch Server") {
                    store.platforms = []
                    store.roms = []
                }
            }
            .padding(.horizontal, 48)
            .padding(.top, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(store.platforms) { platform in
                        Button {
                            Task { await store.selectPlatform(platform) }
                        } label: {
                            HStack(spacing: 8) {
                                Text(platform.name)
                                if let count = platform.romCount {
                                    Text("\(count)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(store.selectedPlatform?.id == platform.id ? .green : .gray)
                    }
                }
                .padding(.horizontal, 48)
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 40) {
                    ForEach(store.roms) { rom in
                        Button {
                            store.selectedRom = rom
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                AsyncImage(url: store.coverURL(for: rom)) { phase in
                                    switch phase {
                                    case .success(let image):
                                        image.resizable().scaledToFill()
                                    default:
                                        ZStack {
                                            Color.white.opacity(0.08)
                                            Image(systemName: "opticaldisc")
                                                .font(.largeTitle)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .frame(width: 240, height: 320)
                                .clipped()
                                .cornerRadius(14)

                                Text(rom.name)
                                    .font(.headline)
                                    .lineLimit(2)
                                    .frame(width: 240, alignment: .leading)
                            }
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(48)
            }
        }
    }

    private func romDetailView(_ rom: TVRom) -> some View {
        VStack(spacing: 28) {
            Text(rom.name)
                .font(.largeTitle.bold())
            if let summary = rom.summary, !summary.isEmpty {
                ScrollView {
                    Text(summary)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 900, alignment: .leading)
                }
                .frame(maxHeight: 280)
            }
            if let size = rom.fsSizeBytes {
                Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Close") {
                store.selectedRom = nil
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(60)
    }
}
#endif
