import XCTest
@testable import RelayShared

final class RelayConstantsTests: XCTestCase {
    func testFixedPortsAreDistinctAndInValidRange() {
        XCTAssertNotEqual(RelayConstants.pairingPort, RelayConstants.transferPort)
        XCTAssertTrue((1024...65535).contains(Int(RelayConstants.pairingPort)))
        XCTAssertTrue((1024...65535).contains(Int(RelayConstants.transferPort)))
    }
}
