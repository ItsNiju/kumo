import XCTest
@testable import Kumo

final class MotionBGsTests: XCTestCase {
    func testPagedPath() {
        XCTAssertEqual(MotionBGs.pagedPath("/tag:anime/", page: 1), "/tag:anime/")
        XCTAssertEqual(MotionBGs.pagedPath("/tag:anime/", page: 2), "/tag:anime/2/")
        XCTAssertEqual(MotionBGs.pagedPath("/tag:anime/", page: 37), "/tag:anime/37/")
    }

    func testParseListingFixture() throws {
        let html = try fixture(named: "motionbgs-listing")
        let items = MotionBGs.parse(html)

        XCTAssertEqual(items.map(\.id), [11111, 22222, 33333])
        XCTAssertEqual(items.map(\.slug), ["cherry-blossom-branch", "neon-tokyo", "minimal-loop"])

        let cherry = try XCTUnwrap(items.first)
        XCTAssertEqual(cherry.title, "Cherry Blossom Branch")
        XCTAssertEqual(cherry.quality, "4K")
        XCTAssertEqual(cherry.imageFile, "cherry-blossom-branch.3840x2160.jpg")

        let neon = items[1]
        XCTAssertEqual(neon.title, "Neon Tokyo & Rain") // &amp; is decoded
        XCTAssertEqual(neon.quality, "4K")            // surrounding whitespace is trimmed
        XCTAssertEqual(neon.imageFile, "neon-tokyo.3840x2160.jpg")

        let minimal = items[2]
        XCTAssertEqual(minimal.title, "minimal-loop") // falls back to the slug
        XCTAssertEqual(minimal.quality, "")
        XCTAssertEqual(minimal.imageFile, "minimal-loop.1920x1080.jpg")
    }

    func testParseEmptyHTMLReturnsNoItems() {
        XCTAssertTrue(MotionBGs.parse("<html><body><p>Nothing here</p></body></html>").isEmpty)
    }

    private func fixture(named name: String) throws -> String {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "html", subdirectory: "Fixtures"),
            "Missing Fixtures/\(name).html in the test bundle"
        )
        return try String(contentsOf: url, encoding: .utf8)
    }
}
