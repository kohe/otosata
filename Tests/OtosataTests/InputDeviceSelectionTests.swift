import XCTest
@testable import Otosata

final class InputDeviceSelectionTests: XCTestCase {
    private let first = InputDevice(id: 10, uid: "mic-a", name: "USBマイク")
    private let second = InputDevice(id: 20, uid: "mic-b", name: "ヘッドセット")

    func testSystemDefaultChoiceTracksTheDefault() {
        XCTAssertEqual(InputDevice.resolve(uid: "", devices: [first,second], systemDefault: first), first)
        XCTAssertEqual(InputDevice.resolve(uid: "", devices: [first,second], systemDefault: second), second)
        XCTAssertNil(InputDevice.resolve(uid: "", devices: [first,second], systemDefault: nil))
    }

    func testExplicitChoiceIgnoresSystemDefaultAndNeverFallsBack() {
        XCTAssertEqual(InputDevice.resolve(uid: first.uid, devices: [first,second], systemDefault: second), first)
        XCTAssertNil(InputDevice.resolve(uid: first.uid, devices: [second], systemDefault: second))
        XCTAssertNil(InputDevice.resolve(uid: "unknown", devices: [first,second], systemDefault: first))
    }

    func testReconnectedDeviceIsResolvedByUIDInsteadOfOldNumericID() {
        let reconnected = InputDevice(id: 99, uid: first.uid, name: first.name)
        XCTAssertEqual(InputDevice.resolve(uid: first.uid, devices: [second,reconnected], systemDefault: second), reconnected)
    }
}
