import Foundation
import XCTest
@testable import Skim

final class PDFDownloadSecurityTests: XCTestCase {
    func testRemoteBoundaryRejectsInsecureCredentialsAndPrivateDestinations() throws {
        let rejected = [
            "http://example.com/report.pdf",
            "https://reader:secret@example.com/report.pdf",
            "https://localhost/report.pdf",
            "https://127.0.0.1/report.pdf",
            "https://2130706433/report.pdf", // integer form of 127.0.0.1
            "https://[::1]/report.pdf",
            "https://[::ffff:127.0.0.1]/report.pdf",
            "https://[fec0::1]/report.pdf", // deprecated site-local range
            "https://[100::1]/report.pdf", // discard-only range
            "https://[64:ff9b:1::1]/report.pdf", // local-use NAT64 prefix
            "https://[2001:2::1]/report.pdf", // benchmarking range
            "https://10.0.0.8/report.pdf",
            "https://169.254.1.1/report.pdf",
        ]

        for value in rejected {
            let url = try XCTUnwrap(URL(string: value))
            XCTAssertThrowsError(
                try PDFDownloadService.validateRemoteURL(url),
                "The direct-link importer unexpectedly accepted \(value)")
        }
    }

    func testStoredLinkProvenanceDropsBearerLikeComponents() throws {
        let input = try XCTUnwrap(URL(
            string: "https://user:pass@example.com:8443/private/capability-token.pdf?signature=secret#page=4"))
        let stored = PDFDownloadService.redactedForStorage(input)

        XCTAssertEqual(stored.scheme, "https")
        XCTAssertEqual(stored.host, "example.com")
        XCTAssertEqual(stored.port, 8_443)
        XCTAssertTrue(stored.path.isEmpty)
        XCTAssertNil(stored.user)
        XCTAssertNil(stored.password)
        XCTAssertNil(stored.query)
        XCTAssertNil(stored.fragment)
        XCTAssertFalse(stored.absoluteString.contains("capability-token"))
        XCTAssertFalse(stored.absoluteString.contains("secret"))

        let fallback = PDFDownloadService.redactedForStorage(
            try XCTUnwrap(URL(string: "relative/private-token.pdf?secret=yes")))
        XCTAssertEqual(fallback.absoluteString, "https://redacted.invalid")
        XCTAssertFalse(fallback.absoluteString.contains("private-token"))
    }
}
