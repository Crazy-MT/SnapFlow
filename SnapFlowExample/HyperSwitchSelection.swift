import Cocoa

enum HyperSwitchDirection: Int {
	case forward = 1
	case backward = -1

	func initialIndex(count: Int, frontmostFirst: Bool) -> Int {
		guard count > 1 else { return 0 }
		if self == .backward { return count - 1 }
		return frontmostFirst ? 1 : 0
	}

	static func tab(modifiers: NSEvent.ModifierFlags, requiresCommand: Bool) -> Self? {
		// CGEvent can include non-key flags in the device-independent mask.
		var flags = modifiers.intersection([.command, .shift, .control, .option, .function, .numericPad, .help])
		if requiresCommand && !flags.contains(.command) { return nil }
		flags.remove(.command)
		switch flags {
		case []: return .forward
		case .shift: return .backward
		default: return nil
		}
	}
}

struct HyperSwitchWindowIdentity {
	let title: String
	let bounds: CGRect?

	// Browsers may report different CG and AX titles. Require unique geometry
	// on both sides before accepting an on-screen title mismatch.
	func accessibilityMatch(in windows: [Self], processWindows: [Self], onScreen: Bool = false,
	                        isFullScreen: (Int) -> Bool) -> Int? {
		if let match = uniqueMatch(in: windows) { return match }
		guard !title.isEmpty, let bounds else { return nil }
		let frame = Self(title: "", bounds: bounds)
		guard frame.uniqueMatch(in: processWindows) != nil,
		      let index = frame.uniqueMatch(in: windows) else { return nil }
		if onScreen && !windows[index].title.isEmpty { return index }
		return windows[index].title.isEmpty && isFullScreen(index) ? index : nil
	}

	func uniqueMatch(in windows: [Self]) -> Int? {
		guard let bounds else { return nil }
		var match: Int?
		for (index, window) in windows.enumerated() {
			guard title.isEmpty || window.title.isEmpty || title == window.title else { continue }
			guard let frame = window.bounds else { return nil }
			guard frame == bounds else { continue }
			guard match == nil, title.isEmpty || window.title == title else { return nil }
			match = index
		}
		return match
	}
}

struct HyperSwitchLayout {
	static let cardSize = NSSize(width: 236, height: 182)
	static let spacing: CGFloat = 12
	let columns: Int
	let size: NSSize

	init(count: Int, maxWidth: CGFloat) {
		let items = max(1, count)
		let stride = Self.cardSize.width + Self.spacing
		let capacity = max(1, Int((maxWidth + Self.spacing) / stride))
		let rows = (items + capacity - 1) / capacity
		columns = (items + rows - 1) / rows
		size = NSSize(
			width: min(maxWidth, CGFloat(columns) * stride - Self.spacing),
			height: CGFloat(rows) * (Self.cardSize.height + Self.spacing) - Self.spacing
		)
	}
}

struct HyperSwitchCandidate {
	let id: CGWindowID
	let processID: pid_t
	let appName: String
	let identity: HyperSwitchWindowIdentity
	let onScreen: Bool

	static func canActivateApplication(for id: CGWindowID, in processWindows: [Self]) -> Bool {
		processWindows.count == 1 && processWindows[0].id == id && !processWindows[0].onScreen
	}

	static func select(_ windows: [Self], allSpaceIDs: Set<CGWindowID>) -> [Self] {
		// Core Graphics also lists ordered-out helper windows. AppKit reports which
		// window numbers are actually displayed on a Space, including full-screen Spaces.
		windows.filter(\.onScreen) + windows.filter { !$0.onScreen && allSpaceIDs.contains($0.id) }
	}
}
