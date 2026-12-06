import XCTest

final class Home: XCTestCase {
  func testHomeGesture() throws {
    let app = XCUIApplication()
    app.launch()
    let status = app.staticTexts["status"]
    XCTAssertTrue(status.waitForExistence(timeout: 15))
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'playing' OR label == 'unsupported' OR label == 'setup failed'"), object: status)
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 30), .completed)
    if status.label == "unsupported" { throw XCTSkip("AVKit reports PiP is unavailable on this simulator") }
    XCTAssertEqual(status.label, "playing")
    Thread.sleep(forTimeInterval: 3)
    XCUIDevice.shared.press(.home)
    Thread.sleep(forTimeInterval: 5)
  }
}
