import Cocoa

/**
Global keyboard shortcuts for your macOS app.
*/
public enum SnapFlowKit {
	/// :nodoc:
	public typealias KeyAction = () -> Void

	// Older preferences can share one combination. Its first enabled owner receives events.
	private static var owners = [Shortcut: [String]]()
	private static var activeShortcuts = Set<Shortcut>()

	// Not currently used. For the future.
	private static var keyDownHandlers = [Shortcut: [KeyAction]]()
	private static var keyUpHandlers = [Shortcut: [KeyAction]]()

	private static var userDefaultsKeyDownHandlers = [Name: [KeyAction]]()
	private static var userDefaultsKeyUpHandlers = [Name: [KeyAction]]()

	/// When `true`, event handlers will not be called for registered keyboard shortcuts.
	static var isPaused = false

	@discardableResult
	private static func register(_ shortcut: Shortcut, for name: Name) -> Bool {
		if name.defaultHandledExternally && shortcut == name.defaultShortcut { return true }
		if var names = owners[shortcut] {
			if !names.contains(name.rawValue) {
				names.append(name.rawValue)
				owners[shortcut] = names
			}
			return true
		}

		guard CarbonSnapFlowKit.register(shortcut, onKeyDown: handleOnKeyDown, onKeyUp: handleOnKeyUp) else {
			return false
		}
		owners[shortcut] = [name.rawValue]
		return true
	}

	private static func unregister(_ shortcut: Shortcut, for name: Name) {
		owners[shortcut]?.removeAll { $0 == name.rawValue }
		guard owners[shortcut]?.isEmpty == true else { return }
		owners.removeValue(forKey: shortcut)
		CarbonSnapFlowKit.unregister(shortcut)
		activeShortcuts.remove(shortcut)
	}

	// TODO: Doc comment and make this public.
	static func unregisterAll() {
		CarbonSnapFlowKit.unregisterAll()
		owners.removeAll()
		activeShortcuts.removeAll()

		// TODO: Should remove user defaults too.
	}

	// TODO: Also add `.isEnabled(_ name: Name)`.
	/**
	Disable a keyboard shortcut.
	*/
	public static func disable(_ name: Name) {
		guard let shortcut = getShortcut(for: name) else {
			return
		}

		unregister(shortcut, for: name)
	}

	/**
	Enable a disabled keyboard shortcut.
	*/
	public static func enable(_ name: Name) {
		guard let shortcut = getShortcut(for: name) else {
			return
		}

		register(shortcut, for: name)
	}

	/**
	Reset the keyboard shortcut for one or more names.

	If the `Name` has a default shortcut, it will reset to that.

	```
	import SwiftUI
	import SnapFlowKit

	struct PreferencesView: View {
		var body: some View {
			VStack {
				// …
				Button("Reset All") {
					SnapFlowKit.reset(
						.toggleUnicornMode,
						.showRainbow
					)
				}
			}
		}
	}
	```
	*/
	public static func reset(_ names: Name...) {
		reset(names)
	}

	/**
	Reset the keyboard shortcut for one or more names.

	If the `Name` has a default shortcut, it will reset to that.

	- Note: This overload exists as Swift doesn't support splatting.

	```
	import SwiftUI
	import SnapFlowKit

	struct PreferencesView: View {
		var body: some View {
			VStack {
				// …
				Button("Reset All") {
					SnapFlowKit.reset(
						.toggleUnicornMode,
						.showRainbow
					)
				}
			}
		}
	}
	```
	*/
	public static func reset(_ names: [Name]) {
		for name in names {
			setShortcut(name.defaultShortcut, for: name)
		}
	}

	/**
	Set the keyboard shortcut for a name.

	Setting it to `nil` removes the shortcut, even if the `Name` has a default shortcut defined. Use `.reset()` if you want it to respect the default shortcut.

	You would usually not need this as the user would be the one setting the shortcut in a preferences user-interface, but it can be useful when, for example, migrating from a different keyboard shortcuts package.
	*/
	@discardableResult
	public static func setShortcut(_ shortcut: Shortcut?, for name: Name) -> Bool {
		guard let shortcut = shortcut else {
			userDefaultsRemove(name: name)
			return true
		}

		return userDefaultsSet(name: name, shortcut: shortcut)
	}

	/**
	Get the keyboard shortcut for a name.
	*/
	public static func getShortcut(for name: Name) -> Shortcut? {
		guard
			let data = UserDefaults.standard.string(forKey: userDefaultsKey(for: name))?.data(using: .utf8),
			let decoded = try? JSONDecoder().decode(Shortcut.self, from: data)
		else {
			return nil
		}

		return decoded
	}

	private static func handleOnKeyDown(_ shortcut: Shortcut) {
		guard !isPaused else {
			return
		}

		guard !activeShortcuts.contains(shortcut) else {
			return
		}

		activeShortcuts.insert(shortcut)

		if let handlers = keyDownHandlers[shortcut] {
			for handler in handlers {
				handler()
			}
		}

		for (name, handlers) in userDefaultsKeyDownHandlers {
			guard owners[shortcut]?.first == name.rawValue else {
				continue
			}

			for handler in handlers {
				handler()
			}
		}
	}

	private static func handleOnKeyUp(_ shortcut: Shortcut) {
		activeShortcuts.remove(shortcut)

		guard !isPaused else {
			return
		}

		if let handlers = keyUpHandlers[shortcut] {
			for handler in handlers {
				handler()
			}
		}

		for (name, handlers) in userDefaultsKeyUpHandlers {
			guard owners[shortcut]?.first == name.rawValue else {
				continue
			}

			for handler in handlers {
				handler()
			}
		}
	}

	static func simulateKeyDown(for shortcut: Shortcut) {
		handleOnKeyDown(shortcut)
	}

	static func simulateKeyUp(for shortcut: Shortcut) {
		handleOnKeyUp(shortcut)
	}

	/**
	Listen to the keyboard shortcut with the given name being pressed.

	You can register multiple listeners.

	You can safely call this even if the user has not yet set a keyboard shortcut. It will just be inactive until they do.

	```
	import Cocoa
	import SnapFlowKit

	@NSApplicationMain
	final class AppDelegate: NSObject, NSApplicationDelegate {
		func applicationDidFinishLaunching(_ notification: Notification) {
			SnapFlowKit.onKeyDown(for: .toggleUnicornMode) { [self] in
				isUnicornMode.toggle()
			}
		}
	}
	```
	*/
	public static func onKeyDown(for name: Name, action: @escaping KeyAction) {
		if userDefaultsKeyDownHandlers[name] == nil {
			userDefaultsKeyDownHandlers[name] = []
		}

		userDefaultsKeyDownHandlers[name]?.append(action)

		// If the keyboard shortcut already exist, we register it.
		if let shortcut = getShortcut(for: name) {
			register(shortcut, for: name)
		}
	}

	/**
	Listen to the keyboard shortcut with the given name being pressed.

	You can register multiple listeners.

	You can safely call this even if the user has not yet set a keyboard shortcut. It will just be inactive until they do.

	```
	import Cocoa
	import SnapFlowKit

	@NSApplicationMain
	final class AppDelegate: NSObject, NSApplicationDelegate {
		func applicationDidFinishLaunching(_ notification: Notification) {
			SnapFlowKit.onKeyUp(for: .toggleUnicornMode) { [self] in
				isUnicornMode.toggle()
			}
		}
	}
	```
	*/
	public static func onKeyUp(for name: Name, action: @escaping KeyAction) {
		if userDefaultsKeyUpHandlers[name] == nil {
			userDefaultsKeyUpHandlers[name] = []
		}

		userDefaultsKeyUpHandlers[name]?.append(action)

		// If the keyboard shortcut already exist, we register it.
		if let shortcut = getShortcut(for: name) {
			register(shortcut, for: name)
		}
	}

	/// Permanently remove a user-created binding and its listeners.
	public static func removeBinding(for name: Name) {
		let shortcut = getShortcut(for: name)
		userDefaultsKeyDownHandlers.removeValue(forKey: name)
		userDefaultsKeyUpHandlers.removeValue(forKey: name)
		UserDefaults.standard.removeObject(forKey: userDefaultsKey(for: name))
		if let shortcut {
			unregister(shortcut, for: name)
		}
		userDefaultsDidChange(name: name)
	}

	private static let userDefaultsPrefix = "SnapFlowKit_"

	private static func userDefaultsKey(for shortcutName: Name) -> String { "\(userDefaultsPrefix)\(shortcutName.rawValue)"
	}

	static func userDefaultsDidChange(name: Name) {
		// TODO: Use proper UserDefaults observation instead of this.
		NotificationCenter.default.post(name: .shortcutByNameDidChange, object: nil, userInfo: ["name": name])
	}

	static func isAssignedToAnotherName(_ shortcut: Shortcut, excluding name: Name) -> Bool {
		let ownKey = userDefaultsKey(for: name)
		return UserDefaults.standard.dictionaryRepresentation().contains { key, value in
			guard key != ownKey, key.hasPrefix(userDefaultsPrefix), let json = value as? String else { return false }
			return (try? JSONDecoder().decode(Shortcut.self, from: Data(json.utf8))) == shortcut
		}
	}

	private static func userDefaultsSet(name: Name, shortcut: Shortcut) -> Bool {
		guard !isAssignedToAnotherName(shortcut, excluding: name),
		      let encoded = try? JSONEncoder().encode(shortcut).string,
		      register(shortcut, for: name) else { return false }

		if let previous = getShortcut(for: name), previous != shortcut {
			unregister(previous, for: name)
		}
		UserDefaults.standard.set(encoded, forKey: userDefaultsKey(for: name))
		userDefaultsDidChange(name: name)
		return true
	}

	static func userDefaultsRemove(name: Name) {
		guard let shortcut = getShortcut(for: name) else {
			return
		}

		UserDefaults.standard.set(false, forKey: userDefaultsKey(for: name))
		unregister(shortcut, for: name)
		userDefaultsDidChange(name: name)
	}

	static func userDefaultsContains(name: Name) -> Bool {
		UserDefaults.standard.object(forKey: userDefaultsKey(for: name)) != nil
	}
}

extension Notification.Name {
	static let shortcutByNameDidChange = Self("SnapFlowKit_shortcutByNameDidChange")
}
