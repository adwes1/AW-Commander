import XCTest
@testable import Core

final class SMBTests: XCTestCase {
    func testAddress() {
        XCTAssertEqual(SMB.address("nas.local")?.host, "nas.local")
        XCTAssertEqual(SMB.address("smb://192.168.1.1/Meine Filme")?.lastPathComponent, "Meine Filme")
        for input in ["", "smb://", "ftp://server", "user:pw@server", "nas/share/deep", "nas/..", "nas?test", "nas#test"] {
            XCTAssertNil(SMB.address(input), input)
        }
    }

    func testShareNames() {
        let names = ["Filme", "Büro Daten", String(repeating: "A", count: 53)]
        let lines = names.map { $0 + String(repeating: " ", count: max(0, 48 - $0.utf8.count)) + "Disk    Beschreibung" }
        let printer = "Printer" + String(repeating: " ", count: 41) + "Printer "
        XCTAssertEqual(SMB.diskShares((["Share", printer] + lines + ["3 shares listed"]).joined(separator: "\n")), names)
    }
}
