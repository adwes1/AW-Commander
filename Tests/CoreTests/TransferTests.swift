import XCTest
@testable import Core

final class TransferTests: XCTestCase {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var source: URL { root.appendingPathComponent("source") }
    var out: URL { root.appendingPathComponent("out") }
    let fm = FileManager.default
    let bytes = Data(repeating: 71, count: 3_145_733)
    override func setUpWithError() throws {
        for dir in [source, out] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        try bytes.write(to: source.appendingPathComponent(".data"))
    }
    override func tearDownWithError() throws { try fm.removeItem(at: root) }

    func testStreamAndSymlink() throws {
        try fm.createSymbolicLink(atPath: source.appendingPathComponent("link").path, withDestinationPath: ".data")
        let copier = Copier(allowClone: false, cancelled: { false }, progress: { _ in })
        try copier.run([source], to: out)
        XCTAssertEqual(copier.stats.bytes, Int64(bytes.count))
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("source/.data")), bytes)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: out.appendingPathComponent("source/link").path), ".data")
    }
    func testCollisionAndRecursion() throws {
        let copier = Copier(cancelled: { false }, progress: { _ in })
        try Data([1]).write(to: out.appendingPathComponent("source"))
        XCTAssertThrowsError(try copier.run([source], to: out))
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("source")), Data([1]))
        XCTAssertThrowsError(try copier.run([root], to: source))
    }
    func testCancelRemovesStage() throws {
        let copier = Copier(allowClone: false, cancelled: { [weak self] in
            guard let self else { return true }
            guard let stage = try? fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil).first else { return false }
            let file = stage.appendingPathComponent("payload/.data")
            return (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 > 0
        }, progress: { _ in })
        XCTAssertThrowsError(try copier.run([source], to: out)) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertGreaterThan(copier.stats.bytes, 0)
        XCTAssertEqual(copier.stats.total, Int64(bytes.count))
        XCTAssertEqual(copier.stats.committed, 0)
        XCTAssertEqual(copier.stats.remaining, Int64(bytes.count) - copier.stats.bytes)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: out.path), [])
    }
    func testProgressIncludesNestedFilesAndSkipsLinks() throws {
        let nested = source.appendingPathComponent("nested")
        try fm.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data([1, 2, 3]).write(to: nested.appendingPathComponent("small"))
        try fm.createSymbolicLink(at: source.appendingPathComponent("loop"), withDestinationURL: source)
        var samples = [TransferStats]()
        let copier = Copier(cancelled: { false }, progress: { samples.append($0) })
        try copier.run([source], to: out)
        XCTAssertEqual(samples.compactMap(\.total).first, Int64(bytes.count + 3))
        XCTAssertEqual(copier.stats.committed, Int64(bytes.count + 3))
        XCTAssertEqual(copier.stats.remaining, 0)
    }

    func testFIFO() throws {
        let queue = Transfers()
        let end = expectation(description: "both")
        end.expectedFulfillmentCount = 2
        var events: [Int] = []
        for i in 1...2 {
            queue.enqueue([source], to: out, cancelled: { false }) { _, error, finished in
                events.append(i)
                if finished {
                    XCTAssertEqual(error == nil, i == 1)
                    end.fulfill()
                }
            }
        }
        wait(for: [end], timeout: 10)
        XCTAssertEqual(events, events.sorted())
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("source/.data")), bytes)
    }
}
