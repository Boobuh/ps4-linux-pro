import XCTest
@testable import PS4LinuxCore

final class Ps4LogTests: XCTestCase {
    func testSotPathHint() {
        XCTAssertTrue(Ps4Log.sotPathHint().contains("ps4-boot.log"))
    }

    func testWriteDoesNotThrow() {
        Ps4Log.defaultStage = "test"
        Ps4Log.info("unit-test-line")
        Ps4Log.warn("unit-warn")
        Ps4Log.error("unit-error")
    }
}
