import XCTest
@testable import Core

final class RateTests: XCTestCase {
    func testTimeWeightedRateAndWindow() {
        var history = RateHistory()
        history.record(bytes: 0, time: 0)
        history.record(bytes: 500, time: 0.5)
        XCTAssertEqual(history.peak, 1000)
        history.record(bytes: 500, time: 0.6)
        XCTAssertGreaterThan(history.samples.last!.speed, 0)
        XCTAssertLessThan(history.samples.last!.speed, 1000)
        for i in 1...70 { history.record(bytes: 500, time: Double(i)) }
        XCTAssertLessThan(history.samples.last!.speed, 1)
        XCTAssertLessThan(history.samples.count, 35)
        XCTAssertEqual(history.peak, 1000)
    }
}
