import Combine
import Foundation
import Network

/// Lightweight loopback HTTP server serving the bundled Cartridge web app on 127.0.0.1:<port>.
/// Sets COOP/COEP headers so threaded EmulatorJS / WASM cores have SharedArrayBuffer support.
@MainActor
final class LocalBundleServer: ObservableObject {
    @Published private(set) var baseURL: URL?
    @Published private(set) var errorMessage: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "org.moveweight.cartridge.server", qos: .userInitiated)
    private let webRoot: URL

    init() {
        let bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("web-bundle", isDirectory: true)
            ?? Bundle.main.bundleURL
        self.webRoot = bundleRoot
    }

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
            let nw = try NWListener(using: params)
            nw.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    if let port = nw.port?.rawValue, let url = URL(string: "http://127.0.0.1:\(port)/") {
                        Task { @MainActor in
                            self.baseURL = url
                            self.errorMessage = nil
                        }
                    }
                case .failed(let err):
                    Task { @MainActor in
                        self.errorMessage = err.localizedDescription
                    }
                default:
                    break
                }
            }
            nw.newConnectionHandler = { [weak self] conn in
                self?.handle(conn)
            }
            listener = nw
            nw.start(queue: queue)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private nonisolated func handle(_ conn: NWConnection) {
        let root = webRoot
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
            guard let data, let req = String(data: data, encoding: .utf8),
                  let firstLine = req.split(separator: "\r\n", maxSplits: 1).first else {
                conn.cancel()
                return
            }
            let parts = firstLine.split(separator: " ")
            let rawPath = parts.count >= 2 ? String(parts[1]) : "/"
            if let fileURL = CartridgeModel.safeFileURL(forRequestPath: rawPath, under: root),
               let body = try? Data(contentsOf: fileURL) {
                let mime = CartridgeModel.mimeType(forExtension: fileURL.pathExtension)
                let header = [
                    "HTTP/1.1 200 OK",
                    "Content-Type: \(mime)",
                    "Content-Length: \(body.count)",
                    "Cross-Origin-Opener-Policy: same-origin",
                    "Cross-Origin-Embedder-Policy: credentialless",
                    "Cache-Control: no-cache",
                    "Connection: close",
                    "",
                    ""
                ].joined(separator: "\r\n")
                var resp = Data(header.utf8)
                resp.append(body)
                conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
            } else {
                let msg = Data("Not Found".utf8)
                let header = "HTTP/1.1 404 Not Found\r\nContent-Length: \(msg.count)\r\nConnection: close\r\n\r\n"
                var resp = Data(header.utf8)
                resp.append(msg)
                conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
            }
        }
    }
}
