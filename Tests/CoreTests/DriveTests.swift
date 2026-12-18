import XCTest
@testable import Core

final class DriveTests: XCTestCase {
    func testVisibleVolumes() throws {
        let drives = try XCTUnwrap(Drive.mounted())
        XCTAssertEqual(drives.first?.id, "/")
        XCTAssertEqual(Set(drives.map(\.id)).count, drives.count)
        XCTAssertFalse(drives.contains { $0.id == "/dev" })
    }

    func testDisconnectedDrivePaths() {
        let root = URL(fileURLWithPath: "/Volumes/NAS", isDirectory: true)
        XCTAssertTrue(Drive.contains(root, under: root))
        XCTAssertTrue(Drive.contains(root.appendingPathComponent("Projekt"), under: root))
        XCTAssertFalse(Drive.contains(URL(fileURLWithPath: "/Volumes/NAS 2"), under: root))
    }
}

extension DriveTests {
    func testOnlySelectedNetworkMountIsDisconnected() async throws {
        let url = URL(fileURLWithPath: "/Volumes/Filme", isDirectory: true)
        let share = Drive(url: url, name: "Filme", network: true)
        let local = Drive(url: url, name: "USB", network: false)
        let other = Drive(url: URL(fileURLWithPath: "/Volumes/NAS"), name: "NAS", network: true)
        var calls: [URL] = []
        try await share.disconnect(mounted: { [share, other] }, unmount: { calls.append($0) })
        for (drive, current) in [(share, [local]), (share, [other]), (local, [local])] {
            do {
                try await drive.disconnect(mounted: { current }, unmount: { calls.append($0) })
                XCTFail("Unzulässiges Trennen")
            } catch { XCTAssertEqual((error as? CocoaError)?.code, .fileNoSuchFile) }
        }
        XCTAssertEqual(calls, [url])
    }

    func testEjectUsesCurrentPaneVolume() {
        let nas = Drive(url: URL(fileURLWithPath: "/Volumes/NAS"), name: "NAS", network: true)
        let usb = Drive(url: nas.url.appendingPathComponent("USB"), name: "USB", network: false)
        let drives = [nas, usb]
        XCTAssertEqual(Drive.networkVolume(at: nas.url.appendingPathComponent("Filme"), in: drives), nas)
        XCTAssertNil(Drive.networkVolume(at: usb.url, in: drives))
        XCTAssertNil(Drive.networkVolume(at: URL(fileURLWithPath: "/Volumes/NAS 2"), in: drives))
    }

    func testCopyUsesShare() {
        let share = Drive(url: URL(fileURLWithPath: "/Volumes/NAS"), name: "NAS", network: true)
        let remote = share.url.appendingPathComponent("Video/Film.mov")
        let local = URL(fileURLWithPath: "/Volumes/NAS 2")
        XCTAssertTrue(share.usedByCopy(sources: [local, remote], destination: local))
        XCTAssertTrue(share.usedByCopy(sources: [local], destination: share.url))
        XCTAssertFalse(share.usedByCopy(sources: [local], destination: local))
    }
}
