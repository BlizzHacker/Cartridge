import Foundation

/// Pure model utilities for Cartridge's local loopback asset server and server URL validation.
enum CartridgeModel {
    /// Resolve a requested HTTP path strictly inside `root`, rejecting path traversal.
    static func safeFileURL(forRequestPath rawPath: String, under root: URL) -> URL? {
        let stripped = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        let clean = (stripped == "/" || stripped.isEmpty) ? "index.html" : String(stripped.dropFirst())
        guard let decoded = clean.removingPercentEncoding,
              !decoded.contains("\0"),
              !decoded.contains("\\") else {
            return nil
        }
        let candidate = root.appendingPathComponent(decoded).standardizedFileURL
        let base = root.standardizedFileURL
        let basePath = base.path.hasSuffix("/") ? base.path : base.path + "/"
        guard candidate.path.hasPrefix(basePath) || candidate.path == base.path else {
            return nil
        }
        return candidate
    }

    static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "ico": return "image/x-icon"
        case "wasm": return "application/wasm"
        case "woff2": return "font/woff2"
        default: return "application/octet-stream"
        }
    }
}
