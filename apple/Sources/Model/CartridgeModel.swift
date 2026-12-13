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

    /// Normalize a user-entered RomM or ROMarr server URL (defaults to http:// for LAN hosts).
    static func normalizeServerURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            withScheme = trimmed
        } else {
            withScheme = "http://" + trimmed
        }
        guard var comps = URLComponents(string: withScheme),
              let host = comps.host, !host.isEmpty else {
            return nil
        }
        while comps.path.hasSuffix("/") {
            comps.path.removeLast()
        }
        return comps.url
    }

    /// Build a RomM / ROMarr API endpoint URL safely under a normalized base URL.
    static func rommAPIURL(base: URL, path: String) -> URL? {
        let clean = path.hasPrefix("/") ? path : "/" + path
        return URL(string: clean, relativeTo: base)?.absoluteURL
    }
}
