import SwiftUI
import SnapFlowKit

final class ShortcutAction: ObservableObject, Identifiable {
	let id: String
	let shortcut: SnapFlowKit.Name
	private let defaults: UserDefaults
	private let pathKey: String

	@Published var path: String {
		didSet { defaults.set(path, forKey: pathKey) }
	}

	init(id: String, defaults: UserDefaults, run: @escaping (String) -> Void) {
		self.id = id
		self.defaults = defaults
		shortcut = SnapFlowKit.Name(id)
		switch id {
		case "testShortcut1": pathKey = "path1"
		case "testShortcut2": pathKey = "path2"
		case "testShortcut3": pathKey = "path3"
		default: pathKey = "shortcutPath." + id
		}
		path = defaults.string(forKey: pathKey) ?? ""
		SnapFlowKit.onKeyDown(for: shortcut) { [weak self] in
			guard let self else { return }
			run(self.path)
		}
	}

	func remove() {
		SnapFlowKit.removeBinding(for: shortcut)
		defaults.removeObject(forKey: pathKey)
	}
}

final class ShortcutActionsModel: ObservableObject {
	@Published private(set) var actions: [ShortcutAction]
	private let defaults: UserDefaults
	private let run: (String) -> Void
	private static let listKey = "shortcutActionIDs"

	static var storage: UserDefaults {
		if #available(macOS 11.0, *) {
			return UserDefaults(suiteName: "appStorage") ?? .standard
		}
		return .standard
	}

	init(defaults: UserDefaults = ShortcutActionsModel.storage, run: @escaping (String) -> Void) {
		self.defaults = defaults
		self.run = run
		// Legacy slots keep their original recorder names and path keys.
		let ids = defaults.stringArray(forKey: Self.listKey) ?? (1...3).map { "testShortcut" + String($0) }
		actions = ids.map { ShortcutAction(id: $0, defaults: defaults, run: run) }
	}

	func add() {
		actions.append(ShortcutAction(id: UUID().uuidString, defaults: defaults, run: run))
		saveOrder()
	}

	func remove(_ action: ShortcutAction) {
		actions.removeAll { $0.id == action.id }
		saveOrder()
		action.remove()
	}

	private func saveOrder() {
		defaults.set(actions.map(\.id), forKey: Self.listKey)
	}
}

#if APP_STORE
enum ApplicationBookmark {
	static func key(for url: URL) -> String? {
		guard url.isFileURL, url.pathExtension.lowercased() == "app" else { return nil }
		return "applicationBookmark:" + url.path
	}
}
#else
enum ShortcutScript {
	static func process(for url: URL) -> Process {
		let task = Process()
		if ["scpt", "applescript"].contains(url.pathExtension.lowercased()) {
			task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
			task.arguments = [url.path]
		} else if FileManager.default.isExecutableFile(atPath: url.path) {
			task.executableURL = url
			task.arguments = []
		} else {
			task.executableURL = URL(fileURLWithPath: "/bin/zsh")
			task.arguments = [url.path]
		}
		return task
	}
}
#endif
