import XCTest
@testable import SnapFlowKit

final class ShortcutActionsModelTests: XCTestCase {
	#if APP_STORE
	func testApplicationBookmarksOnlyAcceptLocalApps() {
		XCTAssertEqual(ApplicationBookmark.key(for: URL(fileURLWithPath: "/Applications/Test.app")), "applicationBookmark:/Applications/Test.app")
		XCTAssertNil(ApplicationBookmark.key(for: URL(fileURLWithPath: "/tmp/test.scpt")))
		XCTAssertNil(ApplicationBookmark.key(for: URL(string: "https://example.com/Test.app")!))
	}
	#else
	func testAppleScriptRunsWithItsOwnInterpreter() throws {
		let script = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".applescript")
		defer { try? FileManager.default.removeItem(at: script) }
		try "return 2 + 3".write(to: script, atomically: true, encoding: .utf8)
		let task = ShortcutScript.process(for: script)
		let output = Pipe()
		task.standardOutput = output
		try task.run()
		task.waitUntilExit()
		XCTAssertEqual(task.terminationStatus, 0)
		XCTAssertEqual(String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8), "5\n")
		XCTAssertEqual(ShortcutScript.process(for: script.deletingPathExtension().appendingPathExtension("scpt")).executableURL?.path, "/usr/bin/osascript")
	}
	#endif

	func testLegacySlotsAndDynamicBindings() throws {
		let suite = UUID().uuidString
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		defaults.set("/legacy", forKey: "path2")
		var launches = [String]()
		let model = ShortcutActionsModel(defaults: defaults) { launches.append($0) }
		XCTAssertEqual(model.actions[1].id, "testShortcut2")
		XCTAssertEqual(model.actions[1].path, "/legacy")
		for _ in 0..<50 { model.add() }
		XCTAssertEqual(Set(model.actions.map(\.id)).count, 53)
		let added = try XCTUnwrap(model.actions.last)
		let key = SnapFlowKit.Shortcut(.b, modifiers: [.command, .option])
		added.path = "/new"
		SnapFlowKit.setShortcut(key, for: added.shortcut)
		SnapFlowKit.simulateKeyDown(for: key)
		SnapFlowKit.simulateKeyUp(for: key)
		XCTAssertEqual(launches, ["/new"])
		let restored = ShortcutActionsModel(defaults: defaults) { _ in }
		XCTAssertEqual(restored.actions.last?.id, added.id)
		XCTAssertEqual(restored.actions.last?.path, "/new")
		for action in model.actions { model.remove(action) }
		SnapFlowKit.simulateKeyDown(for: key)
		SnapFlowKit.simulateKeyUp(for: key)
		XCTAssertEqual(launches, ["/new"])
		XCTAssertNil(SnapFlowKit.getShortcut(for: added.shortcut))
		XCTAssertTrue(ShortcutActionsModel(defaults: defaults) { _ in }.actions.isEmpty)
	}
}
