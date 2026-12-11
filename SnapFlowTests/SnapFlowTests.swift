import XCTest
@testable import SnapFlowKit

final class SnapFlowTests: XCTestCase {
	override func setUpWithError() throws {
		SnapFlowKit.unregisterAll()
		UserDefaults.standard.removeAll()
	}

	func testSetShortcutAndReset() throws {
		let defaultShortcut = SnapFlowKit.Shortcut(.c)
		let shortcut1 = SnapFlowKit.Shortcut(.a)
		let shortcut2 = SnapFlowKit.Shortcut(.b)

		let shortcutName1 = SnapFlowKit.Name("testSetShortcutAndReset1")
		let shortcutName2 = SnapFlowKit.Name("testSetShortcutAndReset2", default: defaultShortcut)

		SnapFlowKit.setShortcut(shortcut1, for: shortcutName1)
		SnapFlowKit.setShortcut(shortcut2, for: shortcutName2)

		XCTAssertEqual(SnapFlowKit.getShortcut(for: shortcutName1), shortcut1)
		XCTAssertEqual(SnapFlowKit.getShortcut(for: shortcutName2), shortcut2)

		SnapFlowKit.reset(shortcutName1, shortcutName2)

		XCTAssertNil(SnapFlowKit.getShortcut(for: shortcutName1))
		XCTAssertEqual(SnapFlowKit.getShortcut(for: shortcutName2), defaultShortcut)
	}

	func testKeyDownOnlyTriggersOnceUntilKeyUp() {
		let shortcut = SnapFlowKit.Shortcut(.a, modifiers: [.command])
		let shortcutName = SnapFlowKit.Name("testKeyDownOnlyTriggersOnceUntilKeyUp")
		var triggerCount = 0

		SnapFlowKit.setShortcut(shortcut, for: shortcutName)
		SnapFlowKit.onKeyDown(for: shortcutName) {
			triggerCount += 1
		}

		SnapFlowKit.simulateKeyDown(for: shortcut)
		SnapFlowKit.simulateKeyDown(for: shortcut)

		XCTAssertEqual(triggerCount, 1)

		SnapFlowKit.simulateKeyUp(for: shortcut)
		SnapFlowKit.simulateKeyDown(for: shortcut)

		XCTAssertEqual(triggerCount, 2)
	}

	func testDuplicateShortcutKeepsBothPreviousBindings() {
		let first = SnapFlowKit.Name("first")
		let second = SnapFlowKit.Name("second")
		let a = SnapFlowKit.Shortcut(.a, modifiers: [.command, .option, .control, .shift])
		let b = SnapFlowKit.Shortcut(.b, modifiers: [.command, .option, .control, .shift])
		defer {
			SnapFlowKit.removeBinding(for: first)
			SnapFlowKit.removeBinding(for: second)
		}

		XCTAssertTrue(SnapFlowKit.setShortcut(a, for: first))
		XCTAssertTrue(SnapFlowKit.setShortcut(b, for: second))
		XCTAssertFalse(SnapFlowKit.setShortcut(a, for: second))
		XCTAssertEqual(SnapFlowKit.getShortcut(for: first), a)
		XCTAssertEqual(SnapFlowKit.getShortcut(for: second), b)
	}

	func testLegacyDuplicatesTransferRegistrationWhenFirstBindingIsCleared() throws {
		let first = SnapFlowKit.Name("oldFirst")
		let second = SnapFlowKit.Name("oldSecond")
		let shortcut = SnapFlowKit.Shortcut(.c, modifiers: [.command, .option, .control, .shift])
		let json = String(decoding: try JSONEncoder().encode(shortcut), as: UTF8.self)
		var calls = [String]()
		for name in [first, second] {
			UserDefaults.standard.set(json, forKey: "SnapFlowKit_" + name.rawValue)
			SnapFlowKit.onKeyDown(for: name) { calls.append(name.rawValue) }
		}
		defer {
			SnapFlowKit.removeBinding(for: first)
			SnapFlowKit.removeBinding(for: second)
		}
		SnapFlowKit.simulateKeyDown(for: shortcut)
		SnapFlowKit.simulateKeyUp(for: shortcut)
		XCTAssertEqual(calls, ["oldFirst"])

		SnapFlowKit.setShortcut(nil, for: first)
		XCTAssertFalse(CarbonSnapFlowKit.register(shortcut, onKeyDown: { _ in }, onKeyUp: { _ in }))
		SnapFlowKit.simulateKeyDown(for: shortcut)
		SnapFlowKit.simulateKeyUp(for: shortcut)
		XCTAssertEqual(calls, ["oldFirst", "oldSecond"])
	}

	func testFailedRegistrationKeepsOriginalShortcutAndCanBeRetried() {
		let name = SnapFlowKit.Name("retry")
		let old = SnapFlowKit.Shortcut(.d, modifiers: [.command, .option, .control, .shift])
		let new = SnapFlowKit.Shortcut(.e, modifiers: [.command, .option, .control, .shift])
		defer {
			SnapFlowKit.removeBinding(for: name)
			CarbonSnapFlowKit.unregister(new)
		}

		XCTAssertTrue(SnapFlowKit.setShortcut(old, for: name))
		XCTAssertTrue(CarbonSnapFlowKit.register(new, onKeyDown: { _ in }, onKeyUp: { _ in }))
		XCTAssertFalse(SnapFlowKit.setShortcut(new, for: name))
		XCTAssertEqual(SnapFlowKit.getShortcut(for: name), old)
		XCTAssertFalse(CarbonSnapFlowKit.register(old, onKeyDown: { _ in }, onKeyUp: { _ in }))

		CarbonSnapFlowKit.unregister(new)
		XCTAssertTrue(SnapFlowKit.setShortcut(new, for: name))
		XCTAssertEqual(SnapFlowKit.getShortcut(for: name), new)
	}

	func testExternalDefaultCanBeRestoredWhileCarbonKeyIsUnavailable() {
		let shortcut = SnapFlowKit.Shortcut(.f, modifiers: [.command, .option, .control, .shift])
		XCTAssertTrue(CarbonSnapFlowKit.register(shortcut, onKeyDown: { _ in }, onKeyUp: { _ in }))
		let name = SnapFlowKit.Name("external", default: shortcut, defaultHandledExternally: true)
		defer {
			SnapFlowKit.removeBinding(for: name)
			CarbonSnapFlowKit.unregister(shortcut)
		}
		XCTAssertEqual(SnapFlowKit.getShortcut(for: name), shortcut)
		SnapFlowKit.setShortcut(nil, for: name)
		SnapFlowKit.reset(name)
		XCTAssertEqual(SnapFlowKit.getShortcut(for: name), shortcut)
	}
}
