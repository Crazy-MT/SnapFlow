import AppKit
import XCTest

final class ClipboardHistorySelectionTests: XCTestCase {
	func testResumingMonitoringSkipsPausedAndConcealedCopiesAndPreservesWhitespace() throws {
		let pasteboard = NSPasteboard.withUniqueName()
		let history = ClipboardHistoryManager(maxItems: 5, pasteboard: pasteboard)
		defer { history.stop(); pasteboard.releaseGlobally() }
		var actions = [String]()
		history.onNewClipboardText = { actions.append($0) }
		history.start()
		history.stop()
		pasteboard.clearContents()
		pasteboard.setString("paused", forType: .string)
		history.start()
		history.pollPasteboard()
		for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
			pasteboard.clearContents()
			let item = NSPasteboardItem()
			item.setString("private", forType: .string)
			item.setData(Data(), forType: .init(marker))
			XCTAssertTrue(pasteboard.writeObjects([item]))
			history.pollPasteboard()
		}
		XCTAssertTrue(history.items.isEmpty)
		XCTAssertTrue(actions.isEmpty)
		let text = "  indented\n"
		pasteboard.clearContents()
		pasteboard.setString(text, forType: .string)
		history.pollPasteboard()
		let saved = try XCTUnwrap(history.items.first)
		XCTAssertEqual(saved.content, .text(text))
		XCTAssertEqual(actions, [text])
		history.setClipboardItem(saved)
		XCTAssertEqual(pasteboard.string(forType: .string), text)
	}


	func testSelectsNextItemHorizontallyWithWrapping() {
		XCTAssertEqual(ClipboardHistorySelection.nextIndex(current: 0, count: 3), 1)
		XCTAssertEqual(ClipboardHistorySelection.nextIndex(current: 2, count: 3), 0)
	}

	func testSelectsPreviousItemHorizontallyWithWrapping() {
		XCTAssertEqual(ClipboardHistorySelection.previousIndex(current: 0, count: 3), 2)
		XCTAssertEqual(ClipboardHistorySelection.previousIndex(current: 2, count: 3), 1)
	}

	@MainActor
	func testReplacingSelectionKeepsOnlyOneSelectedItemAndScrollsItIntoView() throws {
		final class Items: NSObject, NSCollectionViewDataSource {
			func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { 50 }

			func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
				let item = NSCollectionViewItem()
				item.view = ClotheslineCard()
				return item
			}
		}

		_ = NSApplication.shared
		let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
		let line = ClotheslineView(window: window, count: 50, hint: "")
		let collection = line.collection
		let items = Items()
		collection.dataSource = items
		collection.reloadData()
		line.layoutSubtreeIfNeeded()
		for index in [0, 49, 0] {
			collection.selectCard(at: index)
			let path = IndexPath(item: index, section: 0)
			XCTAssertEqual(collection.selectionIndexPaths, [path])
			let attributes = try XCTUnwrap(collection.collectionViewLayout?.layoutAttributesForItem(at: path))
			XCTAssertTrue(collection.visibleRect.contains(attributes.frame))
			let frame = attributes.frame
			let paper = CGRect(x: 10, y: 28, width: frame.width - 20, height: frame.height - 38)
			let peg = CGRect(x: frame.width / 2 - 6, y: 3, width: 12, height: 44)
			for angle in [-0.26, 0.26] {
				let transform = ClotheslineMotion.transform(angle: angle, scale: 1.035, width: frame.width)
				for part in [paper, peg] {
					let swept = part.applying(CATransform3DGetAffineTransform(transform))
						.offsetBy(dx: frame.minX, dy: frame.minY)
						.insetBy(dx: 0, dy: -10)
					XCTAssertTrue(collection.visibleRect.contains(swept), "Clipped at index \(index): \(swept)")
				}
			}
		}
	}

	func testDisplayTextPreservesNewlines() {
		XCTAssertEqual(
			ClipboardHistorySelection.displayText(for: "第一行\n第二行"),
			"第一行\n第二行"
		)
	}

	func testSourceTextUsesAppName() {
		XCTAssertEqual(
			ClipboardHistorySelection.sourceText(for: "Safari"),
			"来自 Safari"
		)
	}

	func testSourceTextFallsBackForEmptyAppName() {
		XCTAssertEqual(
			ClipboardHistorySelection.sourceText(for: "   "),
			"来自 未知应用"
		)
	}

	func testInsertingDuplicateContentKeepsLatestSource() {
		let items = [
			ClipboardHistoryItem(content: "hello", sourceAppName: "Safari")
		]

		XCTAssertEqual(
			ClipboardHistorySelection.inserting(
				ClipboardHistoryItem(content: "hello", sourceAppName: "Notes"),
				into: items,
				maxItems: 10
			),
			[
				ClipboardHistoryItem(content: "hello", sourceAppName: "Notes")
			]
		)
	}

	func testPreviewTitleDescribesImageItem() {
		XCTAssertEqual(
			ClipboardHistorySelection.previewTitle(
				for: ClipboardHistoryItem(
					content: .image(Data([1, 2, 3])),
					source: ClipboardHistorySource(appName: "Preview")
				)
			),
			"图片"
		)
	}

	func testPreviewTitleDescribesFileItems() {
		XCTAssertEqual(
			ClipboardHistorySelection.previewTitle(
				for: ClipboardHistoryItem(
					content: .files([
						URL(fileURLWithPath: "/tmp/a.txt"),
						URL(fileURLWithPath: "/tmp/b.txt")
					]),
					source: ClipboardHistorySource(appName: "Finder")
				)
			),
			"2 个文件"
		)
	}

	func testContentIdentityKeepsDifferentTypesSeparate() {
		let items = [
			ClipboardHistoryItem(
				content: .text("hello"),
				source: ClipboardHistorySource(appName: "Safari")
			)
		]

		XCTAssertEqual(
			ClipboardHistorySelection.inserting(
				ClipboardHistoryItem(
					content: .image(Data("hello".utf8)),
					source: ClipboardHistorySource(appName: "Preview")
				),
				into: items,
				maxItems: 10
			).count,
			2
		)
	}
}

final class TopEdgeTriggerTests: XCTestCase {
	private let frame = CGRect(x: -1200, y: 100, width: 1200, height: 800)

	func testRequiresContinuousDwellOnOneSide() {
		var trigger = TopEdgeTrigger()
		let left = CGPoint(x: -900, y: 899)
		let right = CGPoint(x: -300, y: 899)
		XCTAssertNil(trigger.update(point: left, frame: frame, time: 0))
		XCTAssertNil(trigger.update(point: right, frame: frame, time: 0.2))
		XCTAssertNil(trigger.update(point: right, frame: frame, time: 0.4))
		XCTAssertEqual(trigger.update(point: right, frame: frame, time: 0.6), .windows)
	}

	func testMustLeaveEdgeBeforeReopening() {
		var trigger = TopEdgeTrigger()
		let point = CGPoint(x: -800, y: 899)
		XCTAssertNil(trigger.update(point: point, frame: frame, time: 0))
		XCTAssertEqual(trigger.update(point: point, frame: frame, time: 0.4), .clipboard)
		XCTAssertNil(trigger.update(point: CGPoint(x: -800, y: 895), frame: frame, time: 1))
		XCTAssertNil(trigger.update(point: point, frame: frame, time: 2))
		XCTAssertNil(trigger.update(point: point, frame: frame, time: 3))
		XCTAssertNil(trigger.update(point: CGPoint(x: -800, y: 850), frame: frame, time: 4))
		XCTAssertNil(trigger.update(point: point, frame: frame, time: 5))
		XCTAssertEqual(trigger.update(point: point, frame: frame, time: 5.4), .clipboard)
	}
}

final class ClotheslineMotionTests: XCTestCase {
	func testClipStaysFixedWhileCardSwingsAndLifts() {
		let pivot = CGPoint(x: 130, y: 16)
		let motion = ClotheslineMotion.transform(angle: 0.2, scale: 1.035, width: 260)
		let moved = pivot.applying(CATransform3DGetAffineTransform(motion))
		XCTAssertEqual(moved.x, pivot.x, accuracy: 0.001)
		XCTAssertEqual(moved.y, pivot.y, accuracy: 0.001)
	}

	func testSwingReversesAndSettles() {
		XCTAssertGreaterThan(ClotheslineMotion.angle(at: 0, degrees: 13, tilt: 0), 0)
		XCTAssertLessThan(ClotheslineMotion.angle(at: 0.45, degrees: 13, tilt: 0), 0)
		XCTAssertEqual(ClotheslineMotion.angle(at: 4, degrees: 13, tilt: 0), 0, accuracy: 0.001)
		XCTAssertEqual(ClotheslineMotion.angle(at: 0, degrees: 4, tilt: 0), 0)
	}
}

final class ClotheslineRippleTests: XCTestCase {
	func testMotionReachesBothNeighborsLaterAndWeakensWithDistance() {
		let wave = ClotheslineRipple(x: 600, start: 0, direction: 1)
		let center = ClotheslineRipple.sample([wave], x: 600, time: 0.12)
		XCTAssertGreaterThan(center.drop, 4)
		XCTAssertEqual(ClotheslineRipple.sample([wave], x: 860, time: 0.05).angle, 0)
		let left = ClotheslineRipple.sample([wave], x: 340, time: 0.21)
		let right = ClotheslineRipple.sample([wave], x: 860, time: 0.21)
		XCTAssertEqual(left.angle, right.angle)
		XCTAssertGreaterThan(left.drop, 1)
		XCTAssertLessThan(abs(left.angle), abs(center.angle))
	}

	func testOppositeSweepsCancelRotationAndWaveSettles() {
		let waves = [1.0, -1.0].map { ClotheslineRipple(x: 500, start: 0, direction: $0) }
		XCTAssertEqual(ClotheslineRipple.sample(waves, x: 500, time: 0.1).angle, 0)
		XCTAssertEqual(ClotheslineRipple.sample(waves, x: 760, time: 1.8).drop, 0)
		XCTAssertEqual(ClotheslineRipple.pin(x: 0, width: 1200), 0)
		XCTAssertEqual(ClotheslineRipple.pin(x: 1200, width: 1200), 0)
	}
}
