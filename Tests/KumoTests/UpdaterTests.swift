import XCTest
@testable import Kumo

final class UpdaterTests: XCTestCase {
    func testNewerComparesEachComponentNumerically() {
        XCTAssertTrue(Updater.isNewer("1.10.0", than: "1.9.3"))
        XCTAssertTrue(Updater.isNewer("1.3.1", than: "1.3"))
        XCTAssertTrue(Updater.isNewer("2.0", than: "1.99.99"))
        XCTAssertTrue(Updater.isNewer("1.3.0.1", than: "1.3"))
    }

    func testSameOrOlderIsNotNewer() {
        XCTAssertFalse(Updater.isNewer("1.3.2", than: "1.3.2"))
        XCTAssertFalse(Updater.isNewer("1.3", than: "1.3.0"))
        XCTAssertFalse(Updater.isNewer("1.9.3", than: "1.10.0"))
        XCTAssertFalse(Updater.isNewer("0.0.0", than: "1.0"))
    }
}
