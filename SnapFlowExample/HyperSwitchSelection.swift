import Cocoa

enum HyperSwitchDirection: Int {
	case forward = 1
	case backward = -1

	static func tab(modifiers: NSEvent.ModifierFlags, requiresCommand: Bool) -> Self? {
		var flags = modifiers.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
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
