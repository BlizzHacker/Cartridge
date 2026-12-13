import XCTest

final class CartridgeModelTests: XCTestCase {
    func testSafeFileURLRejectsTraversal() {
        let root = URL(fileURLWithPath: "/tmp/cartridge-web", isDirectory: true)
        XCTAssertEqual(CartridgeModel.safeFileURL(forRequestPath: "/", under: root)?.lastPathComponent, "index.html")
        XCTAssertEqual(CartridgeModel.safeFileURL(forRequestPath: "/app.js?v=1", under: root)?.lastPathComponent, "app.js")
        XCTAssertNil(CartridgeModel.safeFileURL(forRequestPath: "/../../etc/passwd", under: root))
        XCTAssertNil(CartridgeModel.safeFileURL(forRequestPath: "/%2e%2e/secret", under: root))
    }

    func testMimeTypes() {
        XCTAssertEqual(CartridgeModel.mimeType(forExtension: "wasm"), "application/wasm")
        XCTAssertEqual(CartridgeModel.mimeType(forExtension: "js"), "application/javascript; charset=utf-8")
        XCTAssertEqual(CartridgeModel.mimeType(forExtension: "html"), "text/html; charset=utf-8")
    }
}
