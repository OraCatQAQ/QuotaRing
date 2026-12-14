import CoreImage
import XCTest

@testable import QuotaRingPhone

final class PhoneChecks: XCTestCase {
  func testRejectsArbitraryHosts() {
    let pin = String(repeating: "0", count: 64)
    let code = String(repeating: "z", count: 32)
    for address in [
      "100.63.0.1", "100.128.0.1", "127.0.0.1", "user@example.org", "8.8.8.8", "172.32.1.1", "192.168.0.315", "10.01.0.0",
    ] {
      XCTAssertThrowsError(
        try Connection(qr: "qring://pair?host=\(address)&port=47971&pin=\(pin)&code=\(code)"))
    }
  }
  #if targetEnvironment(simulator)
    func testPhoneBridge() async throws {
      guard
        let url = Bundle(for: Self.self).url(forResource: "QuotaRing-test", withExtension: "png")
      else { throw XCTSkip("Run with server/mobile_test.go") }
      guard Connection.saved() == nil else { throw XCTSkip("Existing simulator connection") }
      let image = try XCTUnwrap(CIImage(contentsOf: url))
      let all =
        CIDetector(ofType: CIDetectorTypeQRCode, context: nil)?.features(in: image)
        as? [CIQRCodeFeature]
      let link = try Connection(qr: XCTUnwrap(all?.first?.messageString))
      XCTAssertEqual(link.host, "10.0.2.2")
      // Android emulators use the 10.0.2.2 alias for host loopback. iOS Simulator shares loopback.
      let wrong = Connection(
        host: "127.0.0.1", pin: String(repeating: "0", count: 64), token: link.token)
      do {
        _ = try await Pinned(wrong, port: 47982).fetch(pair: true)
        XCTFail("wrong certificate accepted")
      } catch {}
      let local = Connection(host: "127.0.0.1", pin: link.pin, token: link.token)
      defer { Connection.clear() }
      let result = try await Pinned(local, port: 47982).fetch(pair: true)
      XCTAssertEqual(result.providers.map(\.id), ["codex", "antigravity", "grok", "zcode"])
      let saved = try XCTUnwrap(Connection.saved())
      XCTAssertNotEqual(saved.token, link.token)
      let fresh = try await Pinned(saved, port: 47982).fetch(pair: false)
      XCTAssertEqual(fresh.providers.count, 4)
      let server = Pinned(saved, port: 47982)
      let initial = try await server.tasks(after: 0, wait: false)
      XCTAssertTrue(initial.events.isEmpty)
      let delivery = try await server.tasks(after: initial.cursor, wait: true)
      XCTAssertEqual(delivery.events.map(\.provider), ["test"])
      let repeated = try await server.tasks(after: delivery.cursor, wait: false)
      XCTAssertTrue(repeated.events.isEmpty)
      do {
        _ = try await Pinned(local, port: 47982).fetch(pair: true)
        XCTFail("reused code accepted")
      } catch { XCTAssertEqual(error as? LinkError, .expired) }
    }
  #endif
}
