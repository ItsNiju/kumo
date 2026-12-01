import XCTest
@testable import Kumo

final class VideoSpecTests: XCTestCase {
    func testKeyIncludesWallpaperAndSpec() {
        let wallpaperID = "custom.706C9D6A-1234-5678-9ABC-DEF012345678"

        XCTAssertEqual(
            VideoSpec(maxWidth: 1280, fps: 0).key(for: wallpaperID),
            "custom.706C9D6A-1234-5678-9ABC-DEF012345678-1280w-0fps"
        )
        XCTAssertEqual(
            VideoSpec(maxWidth: 1920, fps: 24).key(for: wallpaperID),
            "custom.706C9D6A-1234-5678-9ABC-DEF012345678-1920w-24fps"
        )
        XCTAssertEqual(
            VideoSpec(maxWidth: nil, fps: 0).key(for: wallpaperID),
            "custom.706C9D6A-1234-5678-9ABC-DEF012345678-0w-0fps"
        )
    }

    func testKeyIsStableForEqualSpecs() {
        let a = VideoSpec(maxWidth: 1280, fps: 30)
        let b = VideoSpec(maxWidth: 1280, fps: 30)

        XCTAssertEqual(a.key(for: "custom.abc"), b.key(for: "custom.abc"))
        XCTAssertNotEqual(a.key(for: "custom.abc"), VideoSpec(maxWidth: 1280, fps: 60).key(for: "custom.abc"))
    }
}
