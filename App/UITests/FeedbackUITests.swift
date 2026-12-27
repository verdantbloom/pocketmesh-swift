import UIKit
import XCTest

/// Uses the feedback form against a stand-in server. A real report would become a public issue, so every launch
/// names a port of this machine.
@MainActor
final class FeedbackUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(port: Int, _ arguments: String...) {
        app.launchArguments = ["-fresh", "YES"] + arguments + ["-feedbackPort", String(port)]
        app.launch()
        XCTAssertTrue(element("viewport").waitForExistence(timeout: 60))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func openForm() {
        app.buttons["File"].tap()
        app.buttons["Send feedback"].tap()
        XCTAssertTrue(element("feedback-text").waitForExistence(timeout: 30))
    }

    private func type(_ text: String) {
        element("feedback-text").tap()
        element("feedback-text").typeText(text)
    }

    private func keepScreenshot(_ name: String) {
        // Time for sheets and the keyboard to finish sliding.
        sleep(1)
        keep(XCTAttachment(screenshot: XCUIScreen.main.screenshot()), name)
    }

    private func keep(_ attachment: XCTAttachment, _ name: String) {
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSendsAPictureThatShowsTheSolid() throws {
        let server = try StandInServer()
        defer { server.stop() }
        launch(port: server.port)
        // Selected faces are orange, which nothing else on the screen is.
        element("viewport").tap()
        app.buttons["Edit"].tap()
        app.buttons["All"].tap()
        XCTAssertEqual(element("selected").label, "6 faces selected")
        openForm()
        XCTAssertTrue(element("feedback-preview").exists)
        XCTAssertEqual(
            element("feedback-public").label,
            "Your message and picture will be public on GitHub. Leave out anything private.")
        keepScreenshot("8-feedback")

        element("feedback-send").tap()
        XCTAssertTrue(element("feedback-problem").waitForExistence(timeout: 5), "an empty message must not go")
        app.buttons["🐞 Bug"].tap()
        type("With a picture")
        keepScreenshot("9-feedback-typed")
        XCTAssertEqual(server.requests.count, 0, "nothing may be sent before Send")
        element("feedback-send").tap()
        XCTAssertTrue(app.staticTexts["Thank you! Sent."].waitForExistence(timeout: 30))
        keepScreenshot("10-feedback-sent")

        let request = try XCTUnwrap(server.request(withText: "With a picture"))
        XCTAssertEqual(request.line, "POST /api/feedback HTTP/1.1")
        XCTAssertEqual(request.headers["content-type"], "application/json")
        XCTAssertEqual(request.headers["origin"], "https://mesh.verdantbloom.bar")
        XCTAssertLessThan(request.body.count, 2 << 20)
        let json = request.json
        XCTAssertEqual(json["app"] as? String, "pocketmesh-swift")
        XCTAssertEqual(json["chip"] as? String, "bug")
        XCTAssertEqual(json["title"] as? String, "pocketmesh")
        XCTAssertNotNil((json["id"] as? String)?.wholeMatch(of: /[0-9a-f]{16}/))
        let state = try XCTUnwrap(json["state"] as? [String: Any])
        XCTAssertEqual(state as? [String: Int], ["objects": 1, "vertices": 8, "edges": 12, "faces": 6])
        let body = String(decoding: request.body, as: UTF8.self)
        XCTAssertFalse(body.contains("Untitled") || body.contains("Cube"), "names the document or an object")
        var words = json
        words["image"] = nil
        keep(XCTAttachment(string: "\(words)"), "11-feedback-report")

        let image = try XCTUnwrap(json["image"] as? String)
        let start = "data:image/jpeg;base64,"
        XCTAssertTrue(image.hasPrefix(start))
        let jpeg = try XCTUnwrap(Data(base64Encoded: String(image.dropFirst(start.count))))
        XCTAssertLessThanOrEqual(jpeg.count, 780 * 1024)
        let picture = try XCTUnwrap(UIImage(data: jpeg))
        keep(XCTAttachment(data: jpeg, uniformTypeIdentifier: "public.jpeg"), "12-feedback-picture")
        let share = try solidShare(picture)
        XCTAssertGreaterThan(share, 0.03, "the picture must show the solid")
        XCTAssertLessThan(share, 0.6)
        app.buttons["OK"].tap()
        XCTAssertTrue(element("feedback-thanks").waitForNonExistence(timeout: 10))
        XCTAssertEqual(server.requests.count, 1)
    }

    /// Which part of the picture has the colour of selected faces: much more red than blue, and green in between.
    private func solidShare(_ picture: UIImage) throws -> Double {
        let image = try XCTUnwrap(picture.cgImage)
        let (width, height) = (image.width, image.height)
        XCTAssertGreaterThan(min(width, height), 300)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var count = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let (red, green, blue) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
            if red > 60 && red > 2 * blue && red > green && green > blue { count += 1 }
        }
        return Double(count) / Double(width * height)
    }

    func testSwitchedOffMeansNoPictureAndErrorsLoseTheirNames() throws {
        let server = try StandInServer()
        defer { server.stop() }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("Secret name.pmesh")
        launch(port: server.port, "-open", missing.path)
        XCTAssertTrue(element("error").waitForExistence(timeout: 30))
        XCTAssertTrue(element("error").label.contains("Secret name"), element("error").label)
        openForm()
        let picture = app.switches["feedback-picture"]
        // The row is one switch that holds another; only the inner one can be tapped.
        let inner = picture.switches.firstMatch
        (inner.exists ? inner : picture).tap()
        XCTAssertTrue(element("feedback-preview").waitForNonExistence(timeout: 5))
        XCTAssertEqual(
            element("feedback-public").label, "Your message will be public on GitHub. Leave out anything private.")
        type("No picture")
        keepScreenshot("13-feedback-no-picture")
        element("feedback-send").tap()
        XCTAssertTrue(app.staticTexts["Thank you! Sent."].waitForExistence(timeout: 30))

        let request = try XCTUnwrap(server.request(withText: "No picture"))
        XCTAssertNil(request.json["image"])
        let body = String(decoding: request.body, as: UTF8.self)
        XCTAssertFalse(body.contains("image"), body)
        XCTAssertFalse(body.contains("Secret"), body)
        let state = try XCTUnwrap(request.json["state"] as? [String: Any])
        XCTAssertTrue((state["error"] as? String)?.contains("…") == true, body)
    }

    func testAPictureHidesNames() throws {
        let server = try StandInServer()
        defer { server.stop() }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("Secret name.pmesh")
        launch(port: server.port, "-open", missing.path)
        XCTAssertTrue(element("error").waitForExistence(timeout: 30))
        element("viewport").tap()
        XCTAssertEqual(element("selected").label, "Cube selected")
        openForm()
        type("Error with a picture")
        element("feedback-send").tap()
        XCTAssertTrue(app.staticTexts["Thank you! Sent."].waitForExistence(timeout: 30))
        let image = try XCTUnwrap(server.request(withText: "Error with a picture")?.json["image"] as? String)
        let jpeg = try XCTUnwrap(Data(base64Encoded: String(image.split(separator: ",")[1])))
        // For somebody to read: neither the file nor the cube may be named in it.
        keep(XCTAttachment(data: jpeg, uniformTypeIdentifier: "public.jpeg"), "14-feedback-error-picture")
        app.buttons["OK"].tap()
        XCTAssertTrue(element("feedback-thanks").waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("error").label.contains("Secret name"), "the name comes back")
        XCTAssertEqual(element("selected").label, "Cube selected")
    }

    func testWithoutANetworkItGoesAtTheNextStart() throws {
        // Nothing listens on port 1.
        launch(port: 1)
        openForm()
        type("Later")
        element("feedback-send").tap()
        XCTAssertTrue(element("feedback-result").waitForExistence(timeout: 30))
        XCTAssertTrue(element("feedback-result").label.contains("saved"), element("feedback-result").label)
        keepScreenshot("15-feedback-saved")
        app.terminate()

        let server = try StandInServer()
        defer { server.stop() }
        launch(port: server.port)
        let request = try XCTUnwrap(server.request(withText: "Later"))
        XCTAssertNotNil(request.json["image"])
        // Time to take it out of the queue.
        sleep(2)
        app.terminate()
        launch(port: server.port)
        sleep(5)
        XCTAssertEqual(server.requests.count, 1, "it must go only once")
    }
}
