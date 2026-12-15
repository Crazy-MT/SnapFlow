import Cocoa
import XCTest

final class HyperSwitchSelectionTests: XCTestCase {
	func testGridBalancesLastRowAndRespectsScreenWidth() {
		let layout = HyperSwitchLayout(count: 7, maxWidth: 1384)
		XCTAssertEqual(layout.columns, 4)
		XCTAssertEqual(layout.size, NSSize(width: 980, height: 376))
		let narrow = HyperSwitchLayout(count: 12, maxWidth: 800)
		XCTAssertEqual(narrow.columns, 3)
		XCTAssertLessThanOrEqual(narrow.size.width, 800)
	}

	func testGridKeepsSingleCardOnSmallScreens() {
		let layout = HyperSwitchLayout(count: 0, maxWidth: 210)
		XCTAssertEqual(layout.columns, 1)
		XCTAssertEqual(layout.size.width, 210)
	}

	func testCommandTabDirectionAndUnrelatedModifiers() {
		XCTAssertEqual(HyperSwitchDirection.tab(modifiers: .command, requiresCommand: true), .forward)
		XCTAssertEqual(HyperSwitchDirection.tab(modifiers: [.shift, .command, .capsLock], requiresCommand: true), .backward)
		XCTAssertNil(HyperSwitchDirection.tab(modifiers: .shift, requiresCommand: true))
		XCTAssertEqual(HyperSwitchDirection.tab(modifiers: .shift, requiresCommand: false), .backward)
		for extra in [NSEvent.ModifierFlags.option, .control, .function] {
			XCTAssertNil(HyperSwitchDirection.tab(modifiers: [.command, extra], requiresCommand: true))
			XCTAssertNil(HyperSwitchDirection.tab(modifiers: [.shift, extra], requiresCommand: false))
		}
	}

	func testSameTitleAndUntitledWindowsRequireUniqueGeometry() {
		for title in ["", "Document"] {
			let target = HyperSwitchWindowIdentity(title: title, bounds: CGRect(x: 20, y: 30, width: 400, height: 300))
			let other = HyperSwitchWindowIdentity(title: title, bounds: .zero)
			XCTAssertEqual(target.uniqueMatch(in: [other, target]), 1)
			XCTAssertNil(target.uniqueMatch(in: [target, target]))
			XCTAssertNil(target.uniqueMatch(in: [other]))
			if !title.isEmpty {
				XCTAssertNil(target.uniqueMatch(in: [.init(title: "", bounds: target.bounds)]))
			}
			XCTAssertNil(target.uniqueMatch(in: [target, .init(title: title, bounds: nil)]))
		}
	}
}
