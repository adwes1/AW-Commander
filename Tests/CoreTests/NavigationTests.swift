import XCTest
import Core

final class NavigationTests: XCTestCase {
    let ids = [1, 2, 3]

    func testMarkAndAdvance() {
        var nav = Navigation<Int>()
        nav.reload(ids, sameFolder: false)
        nav.toggle(in: ids)
        XCTAssertEqual(nav.cursor, 2)
        nav.move(1, in: ids)
        XCTAssertEqual(nav.targets, [1])
        nav.toggle(in: ids)
        XCTAssertEqual(nav.cursor, 3)
        XCTAssertEqual(nav.targets, [1, 3])
        nav.toggle(in: ids)
        XCTAssertEqual(nav.targets, [1])
        nav.clear()
        XCTAssertEqual(nav.targets, [3])
    }

    func testReloadAndParent() {
        var nav = Navigation<Int>()
        nav.reload(ids, sameFolder: false, returningTo: 2)
        nav.toggle(in: ids)
        nav.reload([2, 3], sameFolder: true)
        XCTAssertEqual(nav.marks, [2])
        XCTAssertEqual(nav.cursor, 3)
        nav.reload([1], sameFolder: true)
        XCTAssertEqual(nav.targets, [1])
        nav.reload([], sameFolder: false)
        nav.toggle(in: [])
        XCTAssertNil(nav.cursor)
        XCTAssertTrue(nav.targets.isEmpty)
    }

    func testMouseSelectionAndBounds() {
        var nav = Navigation<Int>()
        nav.select([1, 2])
        XCTAssertEqual(nav.targets, [1, 2])
        nav.move(-3, in: ids)
        XCTAssertEqual(nav.targets, [1])
        nav.move(8, in: ids)
        XCTAssertEqual(nav.targets, [3])
    }
}
