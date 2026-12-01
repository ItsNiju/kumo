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

    func test720pKeyIsDistinctFromOtherQualities() {
        let id = "custom.706C9D6A-1234-5678-9ABC-DEF012345678"
        let keys = [
            VideoSpec(maxWidth: nil, fps: 0).key(for: id),    // original
            VideoSpec(maxWidth: 2560, fps: 0).key(for: id),   // display
            VideoSpec(maxWidth: 1920, fps: 24).key(for: id),  // 1080p
            VideoSpec(maxWidth: 1280, fps: 0).key(for: id),   // 720p
        ]

        XCTAssertEqual(Set(keys).count, keys.count)
    }

    @MainActor
    func test720pQualityProduces1280SpecWithoutChangingFrameRate() {
        XCTAssertTrue(VideoQuality.allCases.contains(.hd720))

        let defaults = UserDefaults.standard
        let savedQuality = defaults.string(forKey: Settings.videoQuality)
        let savedFrameRate = defaults.object(forKey: Settings.frameRate)
        defer {
            if let savedQuality {
                defaults.set(savedQuality, forKey: Settings.videoQuality)
            } else {
                defaults.removeObject(forKey: Settings.videoQuality)
            }
            if let savedFrameRate {
                defaults.set(savedFrameRate, forKey: Settings.frameRate)
            } else {
                defaults.removeObject(forKey: Settings.frameRate)
            }
        }

        defaults.set(VideoQuality.hd720.rawValue, forKey: Settings.videoQuality)
        defaults.set(60, forKey: Settings.frameRate)

        XCTAssertEqual(VideoSpec.current(onBattery: false), VideoSpec(maxWidth: 1280, fps: 60))
    }
}
