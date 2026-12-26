import Cocoa
import XCTest

final class HyperSwitchSelectionTests: XCTestCase {
	func testFirstTabSkipsOnlyTheCurrentWindow() {
		XCTAssertEqual(HyperSwitchDirection.forward.initialIndex(count: 3, frontmostFirst: true), 1)
		XCTAssertEqual(HyperSwitchDirection.forward.initialIndex(count: 3, frontmostFirst: false), 0)
		XCTAssertEqual(HyperSwitchDirection.backward.initialIndex(count: 3, frontmostFirst: true), 2)
		XCTAssertEqual(HyperSwitchDirection.forward.initialIndex(count: 1, frontmostFirst: true), 0)
		XCTAssertEqual(HyperSwitchDirection.backward.initialIndex(count: 0, frontmostFirst: false), 0)
	}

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
		let recordedFlags = NSEvent.ModifierFlags(rawValue: 0x2010_0000)
		XCTAssertEqual(HyperSwitchDirection.tab(modifiers: recordedFlags, requiresCommand: true), .forward)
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

	private func candidate(_ id: CGWindowID, onScreen: Bool) -> HyperSwitchCandidate {
		HyperSwitchCandidate(id: id, processID: 1, appName: "App", identity: .init(title: "", bounds: .zero), onScreen: onScreen)
	}

	func testOtherSpacesFollowVisibleWindowsWithoutDuplicatesOrBackgroundHelpers() {
		let windows = [candidate(1, onScreen: false), candidate(2, onScreen: true),
		               candidate(3, onScreen: false), candidate(4, onScreen: true),
		               candidate(5, onScreen: false)]
		let selected = HyperSwitchCandidate.select(windows, allSpaceIDs: [1, 2, 4, 5])
		XCTAssertEqual(selected.map(\.id), [2, 4, 1, 5])
	}

	func testSwitchingToFullScreenSpaceKeepsOrdinaryWindows() {
		let ids: Set<CGWindowID> = [1, 2, 3, 4, 5]
		for visible: Set<CGWindowID> in [[1, 2, 3], [1, 4], [1, 5]] {
			let windows = ids.sorted().map { candidate($0, onScreen: visible.contains($0)) }
			let selected = HyperSwitchCandidate.select(windows, allSpaceIDs: ids)
			XCTAssertEqual(selected.map(\.id), visible.sorted() + ids.subtracting(visible).sorted())
		}
	}

	func testApplicationActivationRequiresSoleOffscreenWindowAndFreshID() {
		let target = candidate(1, onScreen: false)
		let visible = candidate(2, onScreen: true)
		XCTAssertTrue(HyperSwitchCandidate.canActivateApplication(for: 1, in: [target]))
		XCTAssertFalse(HyperSwitchCandidate.canActivateApplication(for: 1, in: [target, visible]))
		XCTAssertFalse(HyperSwitchCandidate.canActivateApplication(for: 2, in: [visible]))
		XCTAssertFalse(HyperSwitchCandidate.canActivateApplication(for: 3, in: [target]))
		XCTAssertFalse(HyperSwitchCandidate.canActivateApplication(for: 1, in: []))
	}

	func testPreviewLimitDoesNotTruncateWindowList() {
		let windows = (1...14).map { candidate(CGWindowID($0), onScreen: $0 <= 13) }
		let selected = HyperSwitchCandidate.select(windows, allSpaceIDs: [14])
		XCTAssertEqual(selected.map(\.id), windows.map(\.id))
	}

	func testMissingScreenRecordingTitleMatchesUniqueAccessibilityFrame() {
		let target = HyperSwitchWindowIdentity(title: "", bounds: .zero)
		let window = HyperSwitchWindowIdentity(title: "GitUI", bounds: .zero)
		XCTAssertEqual(target.uniqueMatch(in: [window]), 0)
		XCTAssertNil(target.uniqueMatch(in: [window, window]))
	}

	func testDifferentBrowserTitlesRequireUniqueOnScreenGeometry() {
		let bounds = CGRect(x: 0, y: 33, width: 1512, height: 949)
		let target = HyperSwitchWindowIdentity(title: "Browser", bounds: bounds)
		let page = HyperSwitchWindowIdentity(title: "Page - Browser", bounds: bounds)
		func match(_ cg: [HyperSwitchWindowIdentity], _ ax: [HyperSwitchWindowIdentity], visible: Bool = true) -> Int? {
			target.accessibilityMatch(in: ax, processWindows: cg, onScreen: visible) { _ in false }
		}
		XCTAssertEqual(match([target], [page]), 0)
		XCTAssertNil(match([target], [page], visible: false))
		XCTAssertNil(match([target, page], [page]))
		XCTAssertNil(match([target], [page, page]))
		XCTAssertNil(match([target], [.init(title: "Other", bounds: .zero)]))
	}

	func testFullScreenWindowWithMissingAccessibilityTitleRequiresUniqueFrameOnBothSides() {
		let target = HyperSwitchWindowIdentity(title: "GitKraken", bounds: .zero)
		let unnamed = HyperSwitchWindowIdentity(title: "", bounds: .zero)
		let other = HyperSwitchWindowIdentity(title: "Other", bounds: .zero)
		XCTAssertEqual(target.accessibilityMatch(in: [unnamed], processWindows: [target]) { _ in true }, 0)
		XCTAssertNil(target.accessibilityMatch(in: [unnamed], processWindows: [target]) { _ in false })
		XCTAssertNil(target.accessibilityMatch(in: [unnamed, other], processWindows: [target]) { _ in true })
		XCTAssertNil(target.accessibilityMatch(in: [unnamed], processWindows: [target, other]) { _ in true })
		XCTAssertNil(target.accessibilityMatch(in: [other], processWindows: [target]) { _ in true })
	}
}
