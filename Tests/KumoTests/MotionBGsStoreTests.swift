import XCTest
@testable import Kumo

final class MotionBGsStoreTests: XCTestCase {
    @MainActor
    func testFirstPageWithNoItemsReportsLayoutChange() async {
        let store = MotionBGsStore { _ in
            MotionBGs.Page(items: [], pagingBase: "/tag:anime/")
        }

        await store.load(path: "/tag:anime/").value

        XCTAssertEqual(store.error, "MotionBGs may have changed its layout.")
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.hasMore)
        XCTAssertFalse(store.loading)
    }

    @MainActor
    func testEmptyLaterPageEndsResultsWithoutError() async {
        let first = MBItem(
            id: 11111,
            slug: "cherry-blossom-branch",
            title: "Cherry Blossom Branch",
            quality: "4K",
            imageFile: "cherry-blossom-branch.3840x2160.jpg"
        )
        let store = MotionBGsStore { path in
            if path == "/tag:anime/" {
                return MotionBGs.Page(items: [first], pagingBase: "/tag:anime/")
            }
            return MotionBGs.Page(items: [], pagingBase: "/tag:anime/")
        }

        await store.load(path: "/tag:anime/").value
        XCTAssertEqual(store.items.map(\.id), [11111])
        XCTAssertTrue(store.hasMore)
        XCTAssertNil(store.error)

        await store.load(path: "/tag:anime/2/", nextPage: 2).value
        XCTAssertEqual(store.items.map(\.id), [11111])
        XCTAssertFalse(store.hasMore)
        XCTAssertFalse(store.loading)
        XCTAssertNil(store.error)
    }
}
