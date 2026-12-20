import Cocoa
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Darwin
import SwiftUI
import SnapFlowKit

extension SnapFlowKit.Name {
	#if APP_STORE
	static let quickSearch = Self("quickSearch", default: .init(.space, modifiers: [.command, .shift]))
	#endif
	static let clipboardHistory = Self(
		"clipboardHistory",
		default: .init(.v, modifiers: [.command, .shift])
	)
	static let hyperSwitch = Self(
		"hyperSwitch",
		default: .init(.tab, modifiers: [.command]),
		defaultHandledExternally: true
	)
}

@NSApplicationMain
final class AppDelegate: NSObject, NSApplicationDelegate {
	private var statusItem: NSStatusItem!
	private var searchWindowController: SearchWindowController?
	#if !APP_STORE
	private var hyperSwitchWindowController: HyperSwitchWindowController?
	private let updater = GitHubReleaseUpdater()
	private var statusMenu: NSMenu!
	private var shortcutsPopover: NSPopover!
	private var permissionGuideWindowController: PermissionGuideWindowController?
	private var doubleCommandHotKey: DoubleCommandHotKey?
	private var commandTabHotKey: CommandTabHotKey?
	private var networkSpeedMonitor: NetworkSpeedMonitor?
	private var networkSpeedLabel: NSTextField?
	private var networkSpeedMenuItem: NSMenuItem?
	private var networkSpeedPreference = NetworkSpeedPreference()
	#endif
	private let clotheslinePreference = ClotheslinePreference(defaults: .standard)
	private let edgeKey = "showClotheslineAtTopEdge"
	private var edgeTimer: Timer?
	private var edgeTrigger = TopEdgeTrigger()
	private weak var edgeLine: ClotheslineView?
	private var clipboardMonitoringMenuItem: NSMenuItem?
	private var clipboardMonitoringPreference = ClipboardMonitoringPreference()
	private let clipboardHistoryManager = ClipboardHistoryManager(maxItems: 50)
	private let shortcutActionsModel = ShortcutActionsModel(run: runSoftOrScript)
	private var clipboardHistoryWindowController: ClipboardHistoryWindowController?
	private var pasteFlowWindowController: PasteFlowWindowController?
	#if APP_STORE
	private var settingsWindow: NSWindow?

	func applicationDidFinishLaunching(_ notification: Notification) {
		statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		statusItem.button?.title = "⌘"
		let menu = NSMenu()
		menu.addItem(withTitle: "设置与使用指南…", action: #selector(showSettings), keyEquivalent: "")
		menu.addItem(withTitle: "快速搜索…", action: #selector(showSearchWindow), keyEquivalent: "")
		menu.addItem(withTitle: "剪贴板历史…", action: #selector(handleClipboardHistoryHotKey), keyEquivalent: "")
		clipboardMonitoringMenuItem = menu.addItem(withTitle: "启用剪贴板历史/PasteFlow", action: #selector(toggleClipboardMonitoring), keyEquivalent: "")
		let styleItem = NSMenuItem(title: "使用晾衣绳样式", action: #selector(toggleClotheslineStyle(_:)), keyEquivalent: "")
		styleItem.target = self
		styleItem.state = clotheslinePreference.isEnabled ? .on : .off
		styleItem.toolTip = "取消勾选后，剪贴板历史将使用传统样式"
		menu.addItem(styleItem)
		let edgeItem = NSMenuItem(title: "鼠标停留在屏幕顶端显示剪贴板历史", action: #selector(toggleTopEdge(_:)), keyEquivalent: "")
		edgeItem.target = self
		edgeItem.toolTip = "在屏幕顶部稍停，查看剪贴板历史"
		menu.addItem(edgeItem)
		applyTopEdgePreference(edgeItem)
		menu.addItem(.separator())
		menu.addItem(withTitle: AppVersionLabel.text(), action: nil, keyEquivalent: "")
		menu.addItem(withTitle: "退出随取", action: #selector(quit), keyEquivalent: "q")
		for item in menu.items { item.target = self }
		statusItem.menu = menu
		if let appMenu = NSApp.mainMenu?.items.first?.submenu {
			appMenu.insertItem(.separator(), at: 0)
			for (index, item) in menu.items.prefix(3).enumerated() {
				if let copy = item.copy() as? NSMenuItem {
					appMenu.insertItem(copy, at: index)
				}
			}
		}
		setupClipboardHistory()
		SnapFlowKit.onKeyDown(for: .quickSearch) { [weak self] in self?.showSearchWindow() }
		showSettings()
	}

	@objc private func showSettings() {
		if settingsWindow == nil {
			let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
				styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
			window.title = "随取"
			window.isReleasedWhenClosed = false
			window.contentViewController = NSHostingController(rootView: ContentView(
				model: shortcutActionsModel, onShowHyperSwitchPreview: {}))
			window.center()
			settingsWindow = window
		}
		NSApp.activate(ignoringOtherApps: true)
		settingsWindow?.makeKeyAndOrderFront(nil)
	}

	@objc private func quit() { NSApp.terminate(nil) }
	#else
	private var updateMenuItem: NSMenuItem?
	private var isCheckingForUpdates = false
	private var isDownloadingUpdate = false

	func applicationDidFinishLaunching(_ notification: Notification) {
		setupStatusBar()
		setupShortcutsPopover()
		showPermissionGuideAfterInstallIfNeeded()
		setupDoubleCommandDetection()
		setupClipboardHistory()
		setupHyperSwitch()
		setupCommandTabDetection()
		checkForUpdatesAutomatically()
	}
	
	private func showPermissionGuideAfterInstallIfNeeded() {
		guard SnapFlowPermissionGuide.needsGuide else { return }
		let key = "permissionGuideExecutableDate"
		if let executable = Bundle.main.executableURL,
		   let values = try? executable.resourceValues(forKeys: [.contentModificationDateKey]),
		   let date = values.contentModificationDate {
			guard UserDefaults.standard.object(forKey: key) as? Date != date else { return }
			UserDefaults.standard.set(date, forKey: key)
		}
		DispatchQueue.main.async { [weak self] in
			self?.showPermissionGuide()
		}
	}

	private func setupStatusBar() {
		statusItem = NSStatusBar.system.statusItem(withLength: 72)

		if let button = statusItem.button {
			configureStatusBarButton(button)
			button.target = self
			button.action = #selector(toggleShortcutsPopover)
			button.sendAction(on: [.leftMouseUp, .rightMouseUp])
		}

		let menu = NSMenu()
		menu.addItem(NSMenuItem(title: "权限引导...", action: #selector(showPermissionGuideFromMenu), keyEquivalent: ""))
		let updateItem = NSMenuItem(title: "检查更新...", action: #selector(checkForUpdatesFromMenu), keyEquivalent: "")
		menu.addItem(updateItem)
		updateMenuItem = updateItem
		let networkSpeedItem = NSMenuItem(
			title: "显示菜单栏网速",
			action: #selector(toggleNetworkSpeed),
			keyEquivalent: ""
		)
		networkSpeedItem.target = self
		networkSpeedMenuItem = networkSpeedItem
		menu.addItem(networkSpeedItem)
		let clipboardMonitoringItem = NSMenuItem(
			title: "启用剪贴板历史/PasteFlow",
			action: #selector(toggleClipboardMonitoring),
			keyEquivalent: ""
		)
		clipboardMonitoringItem.target = self
		clipboardMonitoringMenuItem = clipboardMonitoringItem
		menu.addItem(clipboardMonitoringItem)
		updateClipboardMonitoringMenuItem()
		let styleItem = NSMenuItem(title: "使用晾衣绳样式", action: #selector(toggleClotheslineStyle(_:)), keyEquivalent: "")
		styleItem.target = self
		styleItem.state = clotheslinePreference.isEnabled ? .on : .off
		styleItem.toolTip = "取消勾选后，剪贴板历史和窗口切换将使用传统样式"
		menu.addItem(styleItem)
		let edgeItem = NSMenuItem(title: "鼠标停留在屏幕顶端显示面板", action: #selector(toggleTopEdge(_:)), keyEquivalent: "")
		edgeItem.target = self
		edgeItem.toolTip = "左半边显示剪贴板历史，右半边显示窗口切换"
		menu.addItem(edgeItem)
		applyTopEdgePreference(edgeItem)
		let versionItem = NSMenuItem(title: AppVersionLabel.text(), action: nil, keyEquivalent: "")
		versionItem.isEnabled = false
		menu.addItem(versionItem)
		menu.addItem(NSMenuItem.separator())
		menu.addItem(NSMenuItem(title: "退出随取", action: #selector(quitApp), keyEquivalent: "q"))
		statusMenu = menu
		applyNetworkSpeedPreference()
	}

	private func configureStatusBarButton(_ button: NSStatusBarButton) {
		button.image = nil
		button.title = ""
		button.attributedTitle = NSAttributedString(string: "")

		let iconView = NSImageView()
		iconView.translatesAutoresizingMaskIntoConstraints = false
		iconView.imageScaling = .scaleProportionallyDown
		if let image = NSImage(named: NSImage.Name("MenuBarIcon")) {
			image.size = NSSize(width: 18, height: 18)
			image.isTemplate = true
			iconView.image = image
		} else if #available(macOS 11.0, *) {
			iconView.image = NSImage(systemSymbolName: "command", accessibilityDescription: "随取")
		}

		let label = NSTextField(labelWithString: NetworkSpeedMonitor.format(.init(uploadBytesPerSecond: 0, downloadBytesPerSecond: 0)))
		label.translatesAutoresizingMaskIntoConstraints = false
		label.alignment = .center
		label.font = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .regular)
		label.textColor = .labelColor
		label.maximumNumberOfLines = 2
		networkSpeedLabel = label

		button.addSubview(iconView)
		button.addSubview(label)
		NSLayoutConstraint.activate([
			iconView.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 4),
			iconView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
			iconView.widthAnchor.constraint(equalToConstant: 18),
			iconView.heightAnchor.constraint(equalToConstant: 18),

			label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 2),
			label.widthAnchor.constraint(equalToConstant: 44),
			label.centerYAnchor.constraint(equalTo: button.centerYAnchor),
			label.heightAnchor.constraint(equalToConstant: 20)
		])
	}

	private func setupShortcutsPopover() {
		let popover = NSPopover()
		popover.behavior = .transient
		popover.animates = true
		popover.contentSize = NSSize(width: 560, height: 460)
                popover.contentViewController = NSHostingController(
                        rootView: ContentView(
                                model: shortcutActionsModel,
                                onShowHyperSwitchPreview: { [weak self] in
                                        self?.showHyperSwitchPreviewFromDebugButton()
                                }
                        )
                )
		shortcutsPopover = popover
	}

	@objc private func toggleShortcutsPopover() {
		guard let button = statusItem.button else { return }
		if NSApp.currentEvent?.type == .rightMouseUp {
			statusMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
			return
		}

		if shortcutsPopover.isShown {
			shortcutsPopover.performClose(nil)
		} else {
			NSApp.activate(ignoringOtherApps: true)
			shortcutsPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
			shortcutsPopover.contentViewController?.view.window?.makeKey()
		}
	}

	@objc private func quitApp() {
		NSApp.terminate(nil)
	}

	@objc private func checkForUpdatesFromMenu() {
		checkForUpdates(isAutomatic: false)
	}

	@objc private func showPermissionGuideFromMenu() {
		showPermissionGuide()
	}

	@objc private func toggleNetworkSpeed() {
		networkSpeedPreference.isEnabled = !networkSpeedPreference.isEnabled
		applyNetworkSpeedPreference()
	}

	private func applyNetworkSpeedPreference() {
		statusItem.length = networkSpeedPreference.isEnabled ? 72 : 26
		if networkSpeedPreference.isEnabled {
			networkSpeedLabel?.isHidden = false
			startNetworkSpeedMonitor()
		} else {
			networkSpeedMonitor?.stop()
			networkSpeedMonitor = nil
			networkSpeedLabel?.isHidden = true
		}
		updateNetworkSpeedMenuItem()
	}

	private func updateNetworkSpeedMenuItem() {
		networkSpeedMenuItem?.state = networkSpeedPreference.isEnabled ? .on : .off
	}

	#endif
	@objc private func toggleClotheslineStyle(_ sender: NSMenuItem) {
		clotheslinePreference.isEnabled.toggle()
		sender.state = clotheslinePreference.isEnabled ? .on : .off
	}

	@objc private func toggleTopEdge(_ sender: NSMenuItem) {
		UserDefaults.standard.set(sender.state != .on, forKey: edgeKey)
		applyTopEdgePreference(sender)
	}

	private func applyTopEdgePreference(_ item: NSMenuItem) {
		edgeLine = nil
		edgeTimer?.invalidate()
		edgeTimer = nil
		edgeTrigger = TopEdgeTrigger()
		let enabled = UserDefaults.standard.bool(forKey: edgeKey)
		item.state = enabled ? .on : .off
		guard enabled else { return }
		edgeTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
			self?.checkTopEdge()
		}
	}

	private func checkTopEdge() {
		let point = NSEvent.mouseLocation
		if let line = edgeLine, let window = line.window, window.isVisible,
		   !line.keepsOpen(at: point), NSEvent.pressedMouseButtons == 0 {
			edgeLine = nil
			line.dismiss?()
		}
		#if APP_STORE
		guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
		      edgeTrigger.update(point: point, frame: screen.frame, time: ProcessInfo.processInfo.systemUptime) != nil,
		      NSEvent.pressedMouseButtons == 0, NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
		      NSApp.keyWindow == nil, NSApp.modalWindow == nil, clipboardHistoryWindowController == nil else { return }
		handleClipboardHistoryHotKey()
		edgeLine = clipboardHistoryWindowController?.window?.contentView as? ClotheslineView
		#else
		guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
		      let panel = edgeTrigger.update(point: point, frame: screen.frame, time: ProcessInfo.processInfo.systemUptime),
		      NSEvent.pressedMouseButtons == 0, NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
		      !shortcutsPopover.isShown, NSApp.keyWindow == nil, NSApp.modalWindow == nil,
		      clipboardHistoryWindowController == nil, hyperSwitchWindowController == nil else { return }
		switch panel {
		case .clipboard:
			handleClipboardHistoryHotKey()
			edgeLine = clipboardHistoryWindowController?.window?.contentView as? ClotheslineView
		case .windows:
			guard !SnapFlowPermissionGuide.needsGuide else { return }
			showHyperSwitchPreviewWindow()
			edgeLine = hyperSwitchWindowController?.window?.contentView as? ClotheslineView
		}
		#endif
	}

	@objc private func toggleClipboardMonitoring() {
		clipboardMonitoringPreference.isEnabled = !clipboardMonitoringPreference.isEnabled
		applyClipboardMonitoringPreference()
	}

	private func applyClipboardMonitoringPreference() {
		if clipboardMonitoringPreference.isEnabled {
			clipboardHistoryManager.start()
		} else {
			clipboardHistoryManager.stop()
			pasteFlowWindowController?.closeWindow()
			clipboardHistoryWindowController?.closeWindow()
		}
		updateClipboardMonitoringMenuItem()
	}

	private func updateClipboardMonitoringMenuItem() {
		clipboardMonitoringMenuItem?.state = clipboardMonitoringPreference.isEnabled ? .on : .off
	}

	#if !APP_STORE
	private func showPermissionGuide() {
		if let controller = permissionGuideWindowController {
			controller.show()
			return
		}

		let controller = PermissionGuideWindowController { [weak self] in
			self?.permissionGuideWindowController = nil
		}
		permissionGuideWindowController = controller
		controller.show()
	}

	private func checkForUpdatesAutomatically() {
		DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
			self?.checkForUpdates(isAutomatic: true)
		}
	}

	private func checkForUpdates(isAutomatic: Bool) {
		guard !isDownloadingUpdate else {
			if !isAutomatic { showAlert(title: "正在更新", message: "安装完成后，随取将自动重新打开。") }
			return
		}
		guard !isCheckingForUpdates else {
			if !isAutomatic {
				showAlert(title: "正在检查更新", message: "随取正在检查最新版本。")
			}
			return
		}

		isCheckingForUpdates = true
		updater.checkForUpdate { [weak self] result in
			guard let self = self else { return }
			self.isCheckingForUpdates = false

			switch result {
			case .success(.upToDate):
				if !isAutomatic {
					self.showAlert(title: "已是最新版本", message: "随取已经是最新版本。")
				}
			case .success(.updateAvailable(let release, let asset)):
				self.showUpdateAvailableAlert(release: release, asset: asset)
			case .failure(let error):
				if !isAutomatic {
					self.showAlert(title: "检查更新失败", message: error.localizedDescription)
				}
			}
		}
	}

	private func showUpdateAvailableAlert(release: GitHubRelease, asset: GitHubReleaseAsset) {
		let alert = NSAlert()
		alert.messageText = "发现新版本 \(release.tagName)"
		alert.informativeText = "安装完成后，随取将自动重新打开。"
		alert.alertStyle = .informational
		alert.addButton(withTitle: "安装并重启")
		alert.addButton(withTitle: "稍后")

		guard alert.runModal() == .alertFirstButtonReturn else {
			return
		}

		installUpdate(asset, version: release.tagName)
	}

	private func installUpdate(_ asset: GitHubReleaseAsset, version: String) {
		guard !isDownloadingUpdate else { return }
		isDownloadingUpdate = true
		updateMenuItem?.title = "正在更新到 " + version + "…"
		updater.installUpdate(for: asset, version: version) { [weak self] result in
			switch result {
			case .success:
				NSApp.terminate(nil)
			case .failure(let error):
				self?.isDownloadingUpdate = false
				self?.updateMenuItem?.title = "检查更新..."
				self?.showAlert(title: "更新失败", message: error.localizedDescription)
			}
		}
	}

	private func showAlert(title: String, message: String) {
		let alert = NSAlert()
		alert.messageText = title
		alert.informativeText = message
		alert.alertStyle = .informational
		alert.runModal()
	}

	private func setupDoubleCommandDetection() {
		doubleCommandHotKey = DoubleCommandHotKey(threshold: 0.5) { [weak self] in
			self?.showSearchWindow()
		}
		doubleCommandHotKey?.start()
	}
	#endif

	@objc private func showSearchWindow() {
		if let controller = searchWindowController, controller.isVisible {
			controller.activateAndFocus()
			return
		}
		
		let controller = SearchWindowController(
			onSearch: handleSearch,
			onClose: { [weak self] in
				self?.searchWindowController = nil
			}
		)
		searchWindowController = controller
		controller.show()
	}

	private func setupClipboardHistory() {
		clipboardHistoryManager.onNewClipboardText = { [weak self] text in
			self?.showPasteFlowPanel(for: text)
		}
		applyClipboardMonitoringPreference()
		SnapFlowKit.onKeyDown(for: .clipboardHistory) { [weak self] in
			self?.handleClipboardHistoryHotKey()
		}
	}

	#if !APP_STORE
	private func setupHyperSwitch() {
		let migrationKey = "didMigrateHyperSwitchShortcutToCommandTab"
		if !UserDefaults.standard.bool(forKey: migrationKey) {
			SnapFlowKit.setShortcut(.init(.tab, modifiers: [.command]), for: .hyperSwitch)
			UserDefaults.standard.set(true, forKey: migrationKey)
		}

		SnapFlowKit.onKeyDown(for: .hyperSwitch) { [weak self] in
			self?.handleHyperSwitchHotKey()
		}
	}

	private func setupCommandTabDetection() {
		commandTabHotKey = CommandTabHotKey(
			shouldHandle: {
				SnapFlowKit.getShortcut(for: .hyperSwitch) == SnapFlowKit.Shortcut(.tab, modifiers: [.command])
			},
			onTrigger: { [weak self] direction in
				self?.handleHyperSwitchHotKey(direction)
			},
			onCancel: { [weak self] in
				guard let controller = self?.hyperSwitchWindowController, controller.isVisible else { return false }
				controller.closeWindow()
				return true
			}
		)
		commandTabHotKey?.start()
	}

	private func handleHyperSwitchHotKey(_ direction: HyperSwitchDirection = .forward) {
		guard !SnapFlowPermissionGuide.needsGuide else {
			showPermissionGuide()
			return
		}

		if let controller = hyperSwitchWindowController, controller.isVisible {
			controller.activateAndFocus()
			controller.select(direction)
			return
		}

		showHyperSwitchPreviewWindow(direction: direction)
	}

        private func showHyperSwitchPreviewFromDebugButton() {
                shortcutsPopover.performClose(nil)
                showHyperSwitchPreviewWindow()
        }

        private func showHyperSwitchPreviewWindow(direction: HyperSwitchDirection = .forward) {
                guard !SnapFlowPermissionGuide.needsGuide else {
                        showPermissionGuide()
                        return
                }

                if let controller = hyperSwitchWindowController, controller.isVisible {
                        controller.activateAndFocus()
                        return
                }

		let controller = HyperSwitchWindowController(useClothesline: clotheslinePreference.isEnabled) { [weak self] in
			self?.hyperSwitchWindowController = nil
		}
		hyperSwitchWindowController = controller
		controller.show(direction: direction)
	}
	#endif

	private func showPasteFlowPanel(for text: String) {
		guard clipboardMonitoringPreference.isEnabled else { return }
		guard let type = PasteFlowDetector.detect(text) else { return }

		pasteFlowWindowController?.closeWindow()

		guard let controller = PasteFlowWindowController(type: type, sourceText: text, onClose: { [weak self] closingController in
			if self?.pasteFlowWindowController === closingController {
				self?.pasteFlowWindowController = nil
			}
		}) else { return }
		pasteFlowWindowController = controller
		controller.show()
	}
	
	@objc private func handleClipboardHistoryHotKey() {
		guard clipboardMonitoringPreference.isEnabled else { return }

		if let controller = clipboardHistoryWindowController, controller.isVisible {
			controller.activateAndFocus()
			controller.selectNext()
			return
		}

		let previousApplication = NSWorkspace.shared.frontmostApplication
		
		let controller = ClipboardHistoryWindowController(
			items: clipboardHistoryManager.items,
			useClothesline: clotheslinePreference.isEnabled,
			onCommit: { [weak self] item in
				self?.commitClipboardHistoryItem(item, previousApplication: previousApplication)
			},
			onClose: { [weak self] in
				self?.clipboardHistoryWindowController = nil
			}
		)
		
		clipboardHistoryWindowController = controller
		controller.show()
	}

	private func commitClipboardHistoryItem(_ item: ClipboardHistoryItem, previousApplication: NSRunningApplication?) {
		clipboardHistoryManager.setClipboardItem(item)
		clipboardHistoryWindowController?.closeWindow()
		
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
			previousApplication?.activate(options: [])
		}
	}
	
	private func handleSearch(_ query: String) {
		searchWindowController?.closeWindow()
		
		let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
		
		if let result = QuickSearchCalculator.result(for: trimmedQuery) {
			copySearchCalculationResult(result, expression: trimmedQuery)
		} else if trimmedQuery.hasPrefix("pub ") {
			let searchTerm = trimmedQuery.dropFirst(4).trimmingCharacters(in: .whitespaces)
			if let url = URL(string: "https://pub.dev/packages?q=\(searchTerm.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? searchTerm)") {
				NSWorkspace.shared.open(url)
			}
		} else if trimmedQuery.hasPrefix("github ") {
			let searchTerm = trimmedQuery.dropFirst(7).trimmingCharacters(in: .whitespaces)
			if let url = URL(string: "https://github.com/search?q=\(searchTerm.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? searchTerm)&type=repositories") {
				NSWorkspace.shared.open(url)
			}
		} else {
			if let url = SearchEngine.saved.searchURL(for: trimmedQuery) {
				NSWorkspace.shared.open(url)
			}
		}
	}

	private func copySearchCalculationResult(_ result: String, expression: String) {
		let pasteboard = NSPasteboard.general
		pasteboard.clearContents()
		pasteboard.setString(result, forType: .string)

		let notification = NSUserNotification()
		notification.title = "\(expression) = \(result)"
		notification.informativeText = "结果已复制"
		NSUserNotificationCenter.default.deliver(notification)
	}

	#if !APP_STORE
	private func startNetworkSpeedMonitor() {
		guard networkSpeedMonitor == nil else { return }
		let monitor = NetworkSpeedMonitor { [weak self] speed in
			self?.networkSpeedLabel?.stringValue = NetworkSpeedMonitor.format(speed)
		}
		networkSpeedMonitor = monitor
		monitor.start()
	}
	#endif


}

#if !APP_STORE
struct NetworkSpeed: Equatable {
	let uploadBytesPerSecond: UInt64
	let downloadBytesPerSecond: UInt64
}

final class NetworkSpeedMonitor {
	private struct Snapshot {
		let uploadBytes: UInt64
		let downloadBytes: UInt64
		let time: TimeInterval
	}

	private let onUpdate: (NetworkSpeed) -> Void
	private var previousSnapshot: Snapshot?
	private var timer: Timer?

	init(onUpdate: @escaping (NetworkSpeed) -> Void) {
		self.onUpdate = onUpdate
	}

	deinit {
		stop()
	}

	func start() {
		stop()
		previousSnapshot = Self.currentSnapshot()
		onUpdate(NetworkSpeed(uploadBytesPerSecond: 0, downloadBytesPerSecond: 0))

		let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
			self?.poll()
		}
		timer.tolerance = 1
		RunLoop.main.add(timer, forMode: .common)
		self.timer = timer
	}

	func stop() {
		timer?.invalidate()
		timer = nil
	}

	static func format(_ speed: NetworkSpeed) -> String {
		"↑\(formatBytesPerSecond(speed.uploadBytesPerSecond))\n↓\(formatBytesPerSecond(speed.downloadBytesPerSecond))"
	}

	private static func formatBytesPerSecond(_ bytesPerSecond: UInt64) -> String {
		let units = ["B", "KB", "MB", "GB"]
		var value = Double(bytesPerSecond)
		var unitIndex = 0

		while value >= 1000, unitIndex < units.count - 1 {
			value /= 1024
			unitIndex += 1
		}

		let displayedValue = min(Int(value.rounded()), 999)
		return "\(displayedValue)\(units[unitIndex])"
	}

	private func poll() {
		let snapshot = Self.currentSnapshot()
		defer { previousSnapshot = snapshot }

		guard let previousSnapshot else { return }
		let elapsed = max(snapshot.time - previousSnapshot.time, 1)
		onUpdate(
			NetworkSpeed(
				uploadBytesPerSecond: delta(snapshot.uploadBytes, previousSnapshot.uploadBytes) / UInt64(elapsed),
				downloadBytesPerSecond: delta(snapshot.downloadBytes, previousSnapshot.downloadBytes) / UInt64(elapsed)
			)
		)
	}

	private func delta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
		current >= previous ? current - previous : 0
	}

	private static func currentSnapshot() -> Snapshot {
		var interfaces: UnsafeMutablePointer<ifaddrs>?
		var uploadBytes: UInt64 = 0
		var downloadBytes: UInt64 = 0

		guard getifaddrs(&interfaces) == 0 else {
			return Snapshot(uploadBytes: 0, downloadBytes: 0, time: Date().timeIntervalSinceReferenceDate)
		}
		defer { freeifaddrs(interfaces) }

		var pointer = interfaces
		while let current = pointer {
			defer { pointer = current.pointee.ifa_next }
			guard
				let address = current.pointee.ifa_addr,
				Int32(address.pointee.sa_family) == AF_LINK,
				(current.pointee.ifa_flags & UInt32(IFF_UP)) != 0,
				(current.pointee.ifa_flags & UInt32(IFF_LOOPBACK)) == 0,
				let data = current.pointee.ifa_data?.assumingMemoryBound(to: if_data.self).pointee
			else {
				continue
			}

			uploadBytes += UInt64(data.ifi_obytes)
			downloadBytes += UInt64(data.ifi_ibytes)
		}

		return Snapshot(
			uploadBytes: uploadBytes,
			downloadBytes: downloadBytes,
			time: Date().timeIntervalSinceReferenceDate
		)
	}
}

final class CommandTabHotKey {
	private let shouldHandle: () -> Bool
	private let onTrigger: (HyperSwitchDirection) -> Void
	private let onCancel: () -> Bool
	private var eventTap: CFMachPort?
	private var runLoopSource: CFRunLoopSource?

	init(shouldHandle: @escaping () -> Bool, onTrigger: @escaping (HyperSwitchDirection) -> Void, onCancel: @escaping () -> Bool) {
		self.shouldHandle = shouldHandle
		self.onTrigger = onTrigger
		self.onCancel = onCancel
	}

	deinit {
		stop()
	}

	func start() {
		stop()
		guard AXIsProcessTrusted() else { return }

		let keyDownMask = CGEventMask(1 << CGEventType.keyDown.rawValue)
		let callback: CGEventTapCallBack = { _, type, cgEvent, userInfo in
			guard let userInfo else {
				return Unmanaged.passUnretained(cgEvent)
			}

			if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
				let instance = Unmanaged<CommandTabHotKey>.fromOpaque(userInfo).takeUnretainedValue()
				if let eventTap = instance.eventTap {
					CGEvent.tapEnable(tap: eventTap, enable: true)
				}
				return Unmanaged.passUnretained(cgEvent)
			}

			guard type == .keyDown else {
				return Unmanaged.passUnretained(cgEvent)
			}

			let instance = Unmanaged<CommandTabHotKey>.fromOpaque(userInfo).takeUnretainedValue()
			let flags = NSEvent.ModifierFlags(rawValue: UInt(cgEvent.flags.rawValue)).intersection(.deviceIndependentFlagsMask)
			let keyCode = cgEvent.getIntegerValueField(.keyboardEventKeycode)
			guard instance.shouldHandle() else {
				return Unmanaged.passUnretained(cgEvent)
			}

			if keyCode == CGKeyCode(kVK_Escape), flags.subtracting(.capsLock) == .command, instance.onCancel() {
				return nil
			}

			guard keyCode == CGKeyCode(kVK_Tab),
			      let direction = HyperSwitchDirection.tab(modifiers: flags, requiresCommand: true) else {
				return Unmanaged.passUnretained(cgEvent)
			}

			DispatchQueue.main.async { [onTrigger = instance.onTrigger] in
				onTrigger(direction)
			}
			return nil
		}

		guard let eventTap = CGEvent.tapCreate(
			tap: .cgSessionEventTap,
			place: .headInsertEventTap,
			options: .defaultTap,
			eventsOfInterest: keyDownMask,
			callback: callback,
			userInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
		) else {
			return
		}

		self.eventTap = eventTap

		let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
		self.runLoopSource = runLoopSource

		CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
		CGEvent.tapEnable(tap: eventTap, enable: true)
	}

	func stop() {
		if let runLoopSource {
			CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
			self.runLoopSource = nil
		}

		if let eventTap {
			CGEvent.tapEnable(tap: eventTap, enable: false)
			CFMachPortInvalidate(eventTap)
			self.eventTap = nil
		}
	}
}

final class DoubleCommandHotKey {
	private let threshold: TimeInterval
	private let onTrigger: () -> Void
	private var pressCount = 0
	private var lastPressTime = Date.distantPast
	private var isCommandDown = false
	private var localMonitor: Any?
	private var globalMonitor: Any?
	private var eventTap: CFMachPort?
	private var runLoopSource: CFRunLoopSource?

	init(threshold: TimeInterval, onTrigger: @escaping () -> Void) {
		self.threshold = threshold
		self.onTrigger = onTrigger
	}

	deinit {
		stop()
	}

	func start() {
		stop()
		
		if installEventTap() {
			return
		}

		localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
			self?.handle(flags: event.modifierFlags)
			return event
		}

		globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
			self?.handle(flags: event.modifierFlags)
		}
	}

	func stop() {
		if let localMonitor {
			NSEvent.removeMonitor(localMonitor)
			self.localMonitor = nil
		}

		if let globalMonitor {
			NSEvent.removeMonitor(globalMonitor)
			self.globalMonitor = nil
		}

		if let runLoopSource {
			CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
			self.runLoopSource = nil
		}

		if let eventTap {
			CGEvent.tapEnable(tap: eventTap, enable: false)
			CFMachPortInvalidate(eventTap)
			self.eventTap = nil
		}
	}

	private func installEventTap() -> Bool {
		guard AXIsProcessTrusted() else {
			return false
		}
		
		let flagsChangedMask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)

		let callback: CGEventTapCallBack = { _, type, cgEvent, userInfo in
			guard
				type == .flagsChanged,
				let userInfo
			else {
				return Unmanaged.passUnretained(cgEvent)
			}

			let instance = Unmanaged<DoubleCommandHotKey>.fromOpaque(userInfo).takeUnretainedValue()
			let flags = NSEvent.ModifierFlags(rawValue: UInt(cgEvent.flags.rawValue))
			instance.handle(flags: flags)
			return Unmanaged.passUnretained(cgEvent)
		}

		guard let eventTap = CGEvent.tapCreate(
			tap: .cgSessionEventTap,
			place: .headInsertEventTap,
			options: .listenOnly,
			eventsOfInterest: flagsChangedMask,
			callback: callback,
			userInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
		) else {
			return false
		}

		self.eventTap = eventTap

		let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
		self.runLoopSource = runLoopSource

		CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
		CGEvent.tapEnable(tap: eventTap, enable: true)

		return true
	}
	
	private func handle(flags: NSEvent.ModifierFlags) {
		let deviceIndependentFlags = flags.intersection(.deviceIndependentFlagsMask)
		let commandNowDown = deviceIndependentFlags.contains(.command)

		if commandNowDown, !isCommandDown {
			isCommandDown = true
			handleCommandDown()
			return
		}

		if !commandNowDown, isCommandDown {
			isCommandDown = false
		}
	}

	private func handleCommandDown() {
		let now = Date()
		let timeSinceLastPress = now.timeIntervalSince(lastPressTime)

		if timeSinceLastPress <= threshold {
			pressCount += 1
		} else {
			pressCount = 1
		}

		lastPressTime = now

		guard pressCount >= 2 else {
			return
		}

		pressCount = 0
		lastPressTime = Date.distantPast

		DispatchQueue.main.async { [onTrigger] in
			onTrigger()
		}
	}
}

#endif

final class KeyableWindow: NSWindow {
	override var canBecomeKey: Bool { true }
	override var canBecomeMain: Bool { true }
}

// Keep the glass and its rounded shadow inside a transparent, borderless window.
final class FloatingPanelView: NSView {
	static let padding: CGFloat = 28
	private let cornerRadius: CGFloat = 22

	init(content: NSView) {
		super.init(frame: .zero)
		let surface = makeSurface(content)
		surface.translatesAutoresizingMaskIntoConstraints = false
		addSubview(surface)
		NSLayoutConstraint.activate([
			surface.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
			surface.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding),
			surface.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
			surface.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.padding)
		])
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	private func makeSurface(_ content: NSView) -> NSView {
		let surface: NSView
		if #available(macOS 26.0, *) {
			let glass = NSGlassEffectView()
			glass.cornerRadius = cornerRadius
			glass.clipsToBounds = true
			glass.contentView = content
			surface = glass
		} else {
			let effect = NSVisualEffectView()
			effect.state = .active
			effect.blendingMode = .behindWindow
			effect.material = .popover
			effect.wantsLayer = true
			effect.layer?.cornerRadius = cornerRadius
			effect.layer?.masksToBounds = true
			effect.layer?.borderWidth = 1
			effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
			effect.addSubview(content)
			surface = effect
		}
		content.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			content.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
			content.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
			content.topAnchor.constraint(equalTo: surface.topAnchor),
			content.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
		])
		return surface
	}

	override func draw(_ dirtyRect: NSRect) {
		super.draw(dirtyRect)
		let path = NSBezierPath(
			roundedRect: bounds.insetBy(dx: Self.padding, dy: Self.padding),
			xRadius: cornerRadius,
			yRadius: cornerRadius
		)
		NSGraphicsContext.saveGraphicsState()
		let shadow = NSShadow()
		shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
		shadow.shadowBlurRadius = 18
		shadow.shadowOffset = NSSize(width: 0, height: -6)
		shadow.set()
		NSColor.black.setFill()
		path.fill()
		NSGraphicsContext.restoreGraphicsState()
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current?.compositingOperation = .clear
		path.fill()
		NSGraphicsContext.restoreGraphicsState()
	}
}

private final class SearchResultButton: NSButton {
	override func draw(_ dirtyRect: NSRect) {
		if state == .on || isHighlighted {
			NSColor.controlAccentColor.withAlphaComponent(isHighlighted ? 0.26 : 0.15).setFill()
			NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
		}
		let iconRect = NSRect(x: 10, y: bounds.midY - 13, width: 26, height: 26)
		if let image {
			let rect = image.isTemplate ? iconRect.insetBy(dx: 4, dy: 4) : iconRect
			image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
		}
		let style = NSMutableParagraphStyle()
		style.lineBreakMode = .byTruncatingTail
		let font = NSFont.systemFont(ofSize: 14, weight: .medium)
		let textRect = NSRect(x: 46, y: bounds.midY - 9, width: max(0, bounds.width - 88), height: 19)
		(title as NSString).draw(in: textRect, withAttributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
		if state == .on {
			("↩" as NSString).draw(at: NSPoint(x: bounds.width - 28, y: bounds.midY - 10),
				withAttributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.controlAccentColor])
		}
	}
}

class SearchWindowController: NSWindowController, NSWindowDelegate {
	private let onSearch: (String) -> Void
	private let onClose: () -> Void
	private var searchField: NSSearchField?
	private var searchEnginePopUpButton: NSPopUpButton?
	private var applicationResultsStackView: NSStackView?
	private var applicationResultButtons = [NSButton]()
	private var applicationSearchResults = [ApplicationSearchResult]()
	private var selectedApplicationIndex = 0
	private lazy var installedApplications = ApplicationSearchResult.installedApplications()
	private var keyDownMonitor: Any?
	private var isClosing = false
	private let hintLabel = NSTextField(labelWithString: "")
	private var searchAction = "搜索"
	private static let collapsedHeight: CGFloat = 104 + 2 * FloatingPanelView.padding
	private static let resultHeight: CGFloat = 42

	var isVisible: Bool {
		guard let window else { return false }
		return window.isVisible && !isClosing
	}
	
	init(onSearch: @escaping (String) -> Void, onClose: @escaping () -> Void) {
		self.onSearch = onSearch
		self.onClose = onClose
		let window = KeyableWindow(
			contentRect: CGRect(x: 0, y: 0, width: 680 + 2 * FloatingPanelView.padding, height: Self.collapsedHeight),
			styleMask: [.borderless],
			backing: .buffered,
			defer: false
		)
		window.title = "Quick Search"
		window.center()
		window.isMovableByWindowBackground = true
		window.level = .floating
		window.isOpaque = false
		window.backgroundColor = .clear
		window.hasShadow = false
		window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
		super.init(window: window)
		
		window.delegate = self
		setupContentView()
	}
	
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	private func setupContentView() {
		guard let window else { return }
		
		let contentView = NSView()
		window.contentView = FloatingPanelView(content: contentView)

		let row = NSStackView()
		row.translatesAutoresizingMaskIntoConstraints = false
		row.orientation = .horizontal
		row.alignment = .centerY
		row.spacing = 10
		contentView.addSubview(row)
		
		if #available(macOS 11.0, *) {
			let iconView = NSImageView()
			iconView.translatesAutoresizingMaskIntoConstraints = false
			iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
			iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
			iconView.contentTintColor = .secondaryLabelColor
			row.addArrangedSubview(iconView)
			NSLayoutConstraint.activate([
				iconView.widthAnchor.constraint(equalToConstant: 22),
				iconView.heightAnchor.constraint(equalToConstant: 22)
			])
		} else {
			let label = NSTextField(labelWithString: "🔍")
			label.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
			label.textColor = .secondaryLabelColor
			row.addArrangedSubview(label)
		}
		
		let searchField = NSSearchField()
		searchField.translatesAutoresizingMaskIntoConstraints = false
		searchField.placeholderString = "搜索应用、网页或输入算式"
		searchField.font = NSFont.systemFont(ofSize: 21)
		searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
		searchField.focusRingType = .none
		searchField.isBezeled = false
		searchField.isBordered = false
		searchField.drawsBackground = false
		searchField.delegate = self
		self.searchField = searchField
		row.addArrangedSubview(searchField)

		let searchEnginePopUpButton = NSPopUpButton(frame: .zero, pullsDown: false)
		searchEnginePopUpButton.translatesAutoresizingMaskIntoConstraints = false
		for searchEngine in SearchEngine.allCases {
			searchEnginePopUpButton.addItem(withTitle: searchEngine.title)
			searchEnginePopUpButton.lastItem?.representedObject = searchEngine.rawValue
		}
		searchEnginePopUpButton.selectItem(withTitle: SearchEngine.saved.title)
		searchEnginePopUpButton.setContentHuggingPriority(.required, for: .horizontal)
		searchEnginePopUpButton.setContentCompressionResistancePriority(.required, for: .horizontal)
		searchEnginePopUpButton.target = self
		searchEnginePopUpButton.action = #selector(searchEngineChanged)
		self.searchEnginePopUpButton = searchEnginePopUpButton
		row.addArrangedSubview(searchEnginePopUpButton)
		
		let divider = NSBox()
		divider.boxType = .separator
		divider.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(divider)

		hintLabel.translatesAutoresizingMaskIntoConstraints = false
		hintLabel.font = .systemFont(ofSize: 12)
		hintLabel.textColor = .secondaryLabelColor
		contentView.addSubview(hintLabel)

		let closeHint = NSTextField(labelWithString: "Esc  关闭")
		closeHint.translatesAutoresizingMaskIntoConstraints = false
		closeHint.font = .systemFont(ofSize: 12, weight: .medium)
		closeHint.textColor = .secondaryLabelColor
		contentView.addSubview(closeHint)

		let applicationResultsStackView = NSStackView()
		applicationResultsStackView.translatesAutoresizingMaskIntoConstraints = false
		applicationResultsStackView.orientation = .vertical
		applicationResultsStackView.alignment = .leading
		applicationResultsStackView.spacing = 2
		self.applicationResultsStackView = applicationResultsStackView
		contentView.addSubview(applicationResultsStackView)

		NSLayoutConstraint.activate([
			row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
			row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
			row.topAnchor.constraint(equalTo: contentView.topAnchor),
			row.heightAnchor.constraint(equalToConstant: 64),
			divider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			divider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
			divider.centerYAnchor.constraint(equalTo: row.bottomAnchor),

			applicationResultsStackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
			applicationResultsStackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
			applicationResultsStackView.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 8),

			hintLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
			hintLabel.centerYAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
			closeHint.trailingAnchor.constraint(equalTo: row.trailingAnchor),
			closeHint.centerYAnchor.constraint(equalTo: hintLabel.centerYAnchor)
		])

		if let cell = searchField.cell as? NSSearchFieldCell {
			cell.searchButtonCell = nil
		}

		keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
			if event.keyCode == 53 {
				self?.closeWindow()
				return nil
			}
			if event.keyCode == 125 {
				self?.selectApplicationResult(offset: 1)
				return (self?.resultCount ?? 0) > 0 ? nil : event
			}
			if event.keyCode == 126 {
				self?.selectApplicationResult(offset: -1)
				return (self?.resultCount ?? 0) > 0 ? nil : event
			}
			if event.keyCode == 36 || event.keyCode == 76 {
				if self?.runSelectedResult() == true {
					return nil
				}
			}
			return event
		}
	}

	@objc
	private func searchEngineChanged() {
		guard
			let rawValue = searchEnginePopUpButton?.selectedItem?.representedObject as? String,
			let searchEngine = SearchEngine(rawValue: rawValue)
		else {
			return
		}

		SearchEngine.saved = searchEngine
		updateApplicationResults(for: searchField?.stringValue ?? "")
		window?.makeFirstResponder(searchField)
	}
	
	func show() {
		isClosing = false
		installedApplications = ApplicationSearchResult.installedApplications()
		updateApplicationResults(for: searchField?.stringValue ?? "")
		window?.alphaValue = 0
		window?.center()
		window?.makeKeyAndOrderFront(nil)
		NSApp.activate(ignoringOtherApps: true)
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.12
			self.window?.animator().alphaValue = 1
		}
		DispatchQueue.main.async { [weak self] in
			self?.window?.makeFirstResponder(self?.searchField)
		}
	}
	
	func activateAndFocus() {
		guard let window, !isClosing else { return }
		window.makeKeyAndOrderFront(nil)
		NSApp.activate(ignoringOtherApps: true)
		DispatchQueue.main.async { [weak self] in
			self?.window?.makeFirstResponder(self?.searchField)
		}
	}
	
	func closeWindow() {
		guard !isClosing else { return }
		isClosing = true
		
		guard let window else { return }
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.12
			window.animator().alphaValue = 0
		} completionHandler: {
			window.close()
		}
	}
	
	func windowWillClose(_ notification: Notification) {
		if let keyDownMonitor {
			NSEvent.removeMonitor(keyDownMonitor)
			self.keyDownMonitor = nil
		}
		onClose()
	}
	
	func windowDidResignKey(_ notification: Notification) {
		closeWindow()
	}

	private func updateApplicationResults(for query: String) {
		let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
		applicationSearchResults = ApplicationSearchResult.filtered(installedApplications, query: trimmedQuery)
		selectedApplicationIndex = 0
		applicationResultButtons.forEach { $0.removeFromSuperview() }
		applicationResultButtons = applicationSearchResults.enumerated().map { index, result in
			let button = makeResultButton(title: result.name, tag: index, action: #selector(openApplicationResult(_:)))
			let icon = NSWorkspace.shared.icon(forFile: result.url.path)
			icon.size = NSSize(width: 26, height: 26)
			button.image = icon
			return button
		}
		if !trimmedQuery.isEmpty {
			let result = SearchEngine.saved.actionPreview(for: trimmedQuery)
			searchAction = result.action
			let button = makeResultButton(title: result.title, tag: applicationSearchResults.count, action: #selector(searchInBrowser))
			if #available(macOS 11.0, *) {
				button.image = NSImage(systemSymbolName: result.symbol, accessibilityDescription: nil)
			}
			applicationResultButtons.append(button)
		}
		if let stack = applicationResultsStackView {
			for button in applicationResultButtons {
				stack.addArrangedSubview(button)
				button.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
			}
			stack.isHidden = resultCount == 0
		}
		updateApplicationSelection()
		resizeWindow()
	}

	private func makeResultButton(title: String, tag: Int, action: Selector) -> NSButton {
		let button = SearchResultButton(title: title, target: self, action: action)
		button.translatesAutoresizingMaskIntoConstraints = false
		button.tag = tag
		button.isBordered = false
		button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
		button.heightAnchor.constraint(equalToConstant: Self.resultHeight).isActive = true
		return button
	}

	private func selectApplicationResult(offset: Int) {
		guard resultCount > 0 else { return }
		selectedApplicationIndex = (selectedApplicationIndex + offset + resultCount) % resultCount
		updateApplicationSelection()
	}

	private func updateApplicationSelection() {
		if resultCount == 0 {
			hintLabel.stringValue = "快捷搜索    pub 软件包名    ·    github 仓库名"
		} else {
			let action = selectedApplicationIndex < applicationSearchResults.count ? "打开应用" : searchAction
			hintLabel.stringValue = (resultCount > 1 ? "↑ ↓  选择结果      " : "") + "↩  " + action
		}
		for (index, button) in applicationResultButtons.enumerated() {
			button.state = index == selectedApplicationIndex ? .on : .off
		}
	}

	private var resultCount: Int {
		applicationResultButtons.count
	}

	private func runSelectedResult() -> Bool {
		if selectedApplicationIndex == applicationSearchResults.count {
			searchCurrentTextInBrowser()
			return true
		}
		guard applicationSearchResults.indices.contains(selectedApplicationIndex) else { return false }
		let result = applicationSearchResults[selectedApplicationIndex]
		closeWindow()
		NSWorkspace.shared.openApplication(at: result.url, configuration: NSWorkspace.OpenConfiguration())
		return true
	}

	@objc
	private func openApplicationResult(_ sender: NSButton) {
		selectedApplicationIndex = sender.tag
		_ = runSelectedResult()
	}

	@objc
	private func searchInBrowser() {
		searchCurrentTextInBrowser()
	}

	private func searchCurrentTextInBrowser() {
		guard let text = searchField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
			return
		}
		onSearch(text)
		closeWindow()
	}

	private func resizeWindow() {
		guard let window, let stack = applicationResultsStackView else { return }
		let rows = CGFloat(resultCount) * (Self.resultHeight + stack.spacing)
		let targetHeight = Self.collapsedHeight + (resultCount == 0 ? 0 : rows + 8 - stack.spacing)
		guard abs(window.frame.height - targetHeight) > 0.5 else { return }
		var frame = window.frame
		frame.origin.y += frame.height - targetHeight
		frame.size.height = targetHeight
		window.setFrame(frame, display: true, animate: false)
	}
}

extension SearchWindowController: NSSearchFieldDelegate {
	func controlTextDidEndEditing(_ obj: Notification) {
		if resultCount > 0 {
			return
		}
		if let text = searchField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
			onSearch(text)
			closeWindow()
		}
	}

	func controlTextDidChange(_ obj: Notification) {
		updateApplicationResults(for: searchField?.stringValue ?? "")
	}
	
	func textField(_ textField: NSTextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
		if string == "\r" {
			if runSelectedResult() {
				return false
			}
			let text = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
			if !text.isEmpty {
				onSearch(text)
				closeWindow()
			}
			return false
		}
		return true
	}
}

final class ClipboardHistoryWindowController: NSWindowController, NSWindowDelegate {
	private let onCommit: (ClipboardHistoryItem) -> Void
	private let onClose: () -> Void
	private var items: [ClipboardHistoryItem]
	private var collectionView: PanelCollectionView?
	private var keyDownMonitor: Any?
	private var isClosing = false

	var isVisible: Bool {
		guard let window else { return false }
		return window.isVisible && !isClosing
	}
	
	init(
		items: [ClipboardHistoryItem],
		useClothesline: Bool,
		onCommit: @escaping (ClipboardHistoryItem) -> Void,
		onClose: @escaping () -> Void
	) {
		self.items = items
		self.onCommit = onCommit
		self.onClose = onClose
		
		let window = KeyableWindow(
			contentRect: CGRect(x: 0, y: 0, width: 760, height: 260),
			styleMask: [.borderless],
			backing: .buffered,
			defer: false
		)
		window.title = "Clipboard History"
		if !useClothesline {
			window.center()
			window.isMovableByWindowBackground = true
			window.hasShadow = true
		}
		window.level = .floating
		window.isOpaque = false
		window.backgroundColor = .clear
		window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
		
		super.init(window: window)
		
		window.delegate = self
		setupContentView(useClothesline: useClothesline)
	}
	
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	func show() {
		isClosing = false
		window?.alphaValue = 0
		reloadAndSelectFirst()
		activateAndFocus()
		
		if let line = window?.contentView as? ClotheslineView {
			line.dismiss = { [weak self] in self?.closeWindow() }
			window?.layoutIfNeeded()
			line.reveal()
			return
		}
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.12
			self.window?.animator().alphaValue = 1
		}
	}

	func activateAndFocus() {
		guard let window, !isClosing else { return }
		NSApp.activate(ignoringOtherApps: true)
		window.makeKeyAndOrderFront(nil)
		
		DispatchQueue.main.async { [weak self] in
			self?.window?.makeFirstResponder(self?.collectionView)
		}
	}
	
	func closeWindow() {
		guard !isClosing else { return }
		isClosing = true
		
		guard let window else { return }
		if let line = window.contentView as? ClotheslineView {
			line.retract()
			return
		}
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.12
			window.animator().alphaValue = 0
		} completionHandler: {
			window.close()
		}
	}
	
	func selectNext() {
		selectItem(at: ClipboardHistorySelection.nextIndex(current: selectedIndex, count: items.count))
	}
	
	private func reloadAndSelectFirst() {
		collectionView?.reloadData()
		if !items.isEmpty {
			selectItem(at: 0)
		}
	}
	
	private func commitSelectedRow() {
		commitItem(at: selectedIndex)
	}
	
	private var selectedIndex: Int {
		collectionView?.selectionIndexPaths.first?.item ?? -1
	}

	private func selectPrevious() {
		selectItem(at: ClipboardHistorySelection.previousIndex(current: selectedIndex, count: items.count))
	}

	private func selectItem(at index: Int) {
		guard let collectionView, index >= 0, index < items.count else { return }
		collectionView.selectCard(at: index)
	}

	private func commitItem(at index: Int) {
		guard index >= 0, index < items.count else { return }
		onCommit(items[index])
	}
	
	private func traditionalCollection(in window: NSWindow) -> PanelCollectionView {
		let rootView = NSView()

		let backgroundView = NSVisualEffectView()
		backgroundView.translatesAutoresizingMaskIntoConstraints = false
		backgroundView.state = .active
		backgroundView.blendingMode = .behindWindow
		backgroundView.material = .hudWindow
		backgroundView.wantsLayer = true
		backgroundView.layer?.cornerRadius = 16
		backgroundView.layer?.borderWidth = 1
		backgroundView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
		backgroundView.layer?.masksToBounds = true
		rootView.addSubview(backgroundView)

		let contentView = NSView()
		contentView.translatesAutoresizingMaskIntoConstraints = false
		backgroundView.addSubview(contentView)

		let titleLabel = NSTextField(labelWithString: "剪贴板历史（最多 50 条）")
		titleLabel.translatesAutoresizingMaskIntoConstraints = false
		titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
		titleLabel.textColor = .labelColor
		contentView.addSubview(titleLabel)

		let hintLabel = NSTextField(labelWithString: "⌘⇧V 切换    ⏎ 复制并切回原 App    Esc 关闭")
		hintLabel.translatesAutoresizingMaskIntoConstraints = false
		hintLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
		hintLabel.textColor = .secondaryLabelColor
		contentView.addSubview(hintLabel)

		let scrollView = NSScrollView()
		scrollView.translatesAutoresizingMaskIntoConstraints = false
		scrollView.hasVerticalScroller = false
		scrollView.hasHorizontalScroller = true
		scrollView.borderType = .noBorder
		scrollView.drawsBackground = false
		contentView.addSubview(scrollView)

		let layout = NSCollectionViewFlowLayout()
		layout.scrollDirection = .horizontal
		layout.itemSize = NSSize(width: 220, height: 148)
		layout.minimumInteritemSpacing = 10
		layout.minimumLineSpacing = 10
		layout.sectionInset = NSEdgeInsets(top: 2, left: 2, bottom: 8, right: 2)

		let collectionView = PanelCollectionView()
		collectionView.translatesAutoresizingMaskIntoConstraints = false
		collectionView.collectionViewLayout = layout
		collectionView.backgroundColors = [.clear]
		collectionView.isSelectable = true
		collectionView.allowsMultipleSelection = false
		scrollView.documentView = collectionView

		window.contentView = rootView
		NSLayoutConstraint.activate([
			backgroundView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
			backgroundView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
			backgroundView.topAnchor.constraint(equalTo: rootView.topAnchor),
			backgroundView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

			contentView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor, constant: 18),
			contentView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor, constant: -18),
			contentView.topAnchor.constraint(equalTo: backgroundView.topAnchor, constant: 14),
			contentView.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor, constant: -12),

			titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
			titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

			hintLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			hintLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

			scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			scrollView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
			scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
		])
		return collectionView
	}

	private func setupContentView(useClothesline: Bool) {
		guard let window else { return }
		
		let hint = items.isEmpty ? "剪贴板历史为空    Esc 关闭" : "剪贴板历史    ← → 选择    ⏎ 复制并切回原 App    Esc 关闭"
		let collectionView = useClothesline
			? ClotheslineView(window: window, count: items.count, hint: hint).collection
			: traditionalCollection(in: window)
		collectionView.dataSource = self
		collectionView.delegate = self
		collectionView.onItemClick = { [weak self] index in
			self?.commitItem(at: index)
		}
		collectionView.register(
			useClothesline ? HangingClipboardItemView.self : ClipboardHistoryItemView.self,
			forItemWithIdentifier: ClipboardHistoryItemView.identifier
		)

		self.collectionView = collectionView

		keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
			guard let self, !self.isClosing else { return event }
			
			if event.keyCode == 53 {
				self.closeWindow()
				return nil
			}
			
			if event.keyCode == 36 {
				self.commitSelectedRow()
				return nil
			}
			
			if event.keyCode == 125 {
				self.selectNext()
				return nil
			}
			
			if event.keyCode == 124 {
				self.selectNext()
				return nil
			}

			if event.keyCode == 123 || event.keyCode == 126 {
				self.selectPrevious()
				return nil
			}
			
			return event
		}
	}
	
	func windowWillClose(_ notification: Notification) {
		if let keyDownMonitor {
			NSEvent.removeMonitor(keyDownMonitor)
			self.keyDownMonitor = nil
		}
		onClose()
	}
	
	func windowDidResignKey(_ notification: Notification) {
		closeWindow()
	}
}

extension ClipboardHistoryWindowController: NSCollectionViewDataSource, NSCollectionViewDelegate {
	func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
		items.count
	}

	func collectionView(
		_ collectionView: NSCollectionView,
		itemForRepresentedObjectAt indexPath: IndexPath
	) -> NSCollectionViewItem {
		let item = collectionView.makeItem(withIdentifier: ClipboardHistoryItemView.identifier, for: indexPath)
		guard let historyItem = item as? ClipboardHistoryItemView else { return item }
		historyItem.item = items[indexPath.item]
		return historyItem
	}
}

private final class HangingClipboardItemView: ClipboardHistoryItemView {
	override var useClothesline: Bool { true }
}

class ClipboardHistoryItemView: NSCollectionViewItem {
	var useClothesline: Bool { false }
	private var imageHeight: CGFloat { useClothesline ? 112 : 72 }
	static let identifier = NSUserInterfaceItemIdentifier("ClipboardHistoryItem")
	private let sourceIconView = NSImageView()
	private let sourceLabel = NSTextField(labelWithString: "")
	private let previewImageView = NSImageView()
	private let label = NSTextField(labelWithString: "")
	private var previewHeightConstraint: NSLayoutConstraint?

	var item: ClipboardHistoryItem? {
		didSet {
			configureItem()
		}
	}

	override var isSelected: Bool {
		didSet {
			updateSelection()
		}
	}

	override func loadView() {
		let inset: CGFloat = useClothesline ? 24 : 12
		if useClothesline {
			view = ClotheslineCard()
		} else {
			view = NSView()
			view.wantsLayer = true
			view.layer?.cornerRadius = 8
			view.layer?.borderWidth = 1
		}

		sourceIconView.translatesAutoresizingMaskIntoConstraints = false
		sourceIconView.imageScaling = .scaleProportionallyUpOrDown
		sourceIconView.image = NSWorkspace.shared.icon(forFileType: NSFileTypeForHFSTypeCode(OSType(kGenericApplicationIcon)))
		view.addSubview(sourceIconView)

		sourceLabel.translatesAutoresizingMaskIntoConstraints = false
		sourceLabel.lineBreakMode = .byTruncatingTail
		sourceLabel.maximumNumberOfLines = 1
		sourceLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
		sourceLabel.textColor = .secondaryLabelColor
		view.addSubview(sourceLabel)

		previewImageView.translatesAutoresizingMaskIntoConstraints = false
		previewImageView.imageScaling = .scaleProportionallyUpOrDown
		previewImageView.wantsLayer = true
		previewImageView.layer?.cornerRadius = 6
		previewImageView.layer?.masksToBounds = true
		view.addSubview(previewImageView)

		label.translatesAutoresizingMaskIntoConstraints = false
		label.lineBreakMode = .byWordWrapping
		label.maximumNumberOfLines = 0
		label.usesSingleLineMode = false
		label.font = NSFont.systemFont(ofSize: 13, weight: .regular)
		label.textColor = .labelColor
		view.addSubview(label)

		let previewHeightConstraint = previewImageView.heightAnchor.constraint(equalToConstant: imageHeight)
		self.previewHeightConstraint = previewHeightConstraint

		NSLayoutConstraint.activate([
			sourceIconView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			sourceIconView.topAnchor.constraint(equalTo: view.topAnchor, constant: useClothesline ? 53 : 10),
			sourceIconView.widthAnchor.constraint(equalToConstant: 16),
			sourceIconView.heightAnchor.constraint(equalToConstant: 16),
			sourceLabel.leadingAnchor.constraint(equalTo: sourceIconView.trailingAnchor, constant: 6),
			sourceLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			sourceLabel.centerYAnchor.constraint(equalTo: sourceIconView.centerYAnchor),
			previewImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			previewImageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			previewImageView.topAnchor.constraint(equalTo: sourceIconView.bottomAnchor, constant: 8),
			previewHeightConstraint,
			label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			label.topAnchor.constraint(equalTo: previewImageView.bottomAnchor, constant: 8),
			label.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: useClothesline ? -21 : -10)
		])

		updateSelection()
	}

	private func configureItem() {
		guard let item else {
			sourceLabel.stringValue = ClipboardHistorySelection.sourceText(for: nil)
			sourceIconView.image = nil
			previewImageView.image = nil
			label.stringValue = ""
			return
		}

		sourceLabel.stringValue = ClipboardHistorySelection.sourceText(for: item.source.appName)
		sourceIconView.image = sourceIcon(for: item.source)

		switch item.content {
		case let .text(text):
			previewImageView.isHidden = true
			previewHeightConstraint?.constant = 0
			previewImageView.image = nil
			label.isHidden = false
			label.stringValue = ClipboardHistorySelection.displayText(for: text)
		case let .image(data):
			previewImageView.isHidden = false
			previewHeightConstraint?.constant = imageHeight
			previewImageView.image = NSImage(data: data)
			label.isHidden = false
			label.stringValue = ClipboardHistorySelection.previewTitle(for: item)
		case let .files(urls):
			previewImageView.isHidden = false
			previewHeightConstraint?.constant = imageHeight
			previewImageView.image = urls.first.map { NSWorkspace.shared.icon(forFile: $0.path) }
			label.isHidden = false
			label.stringValue = ClipboardHistorySelection.previewTitle(for: item)
		}
	}

	private func sourceIcon(for source: ClipboardHistorySource) -> NSImage {
		if let bundleURL = source.bundleURL {
			return NSWorkspace.shared.icon(forFile: bundleURL.path)
		}

		if let bundleIdentifier = source.bundleIdentifier,
		   let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
			return NSWorkspace.shared.icon(forFile: url.path)
		}

		return NSWorkspace.shared.icon(forFileType: NSFileTypeForHFSTypeCode(OSType(kGenericApplicationIcon)))
	}

	private func updateSelection() {
		if let card = view as? ClotheslineCard {
			card.selected = isSelected
			return
		}
		view.layer?.backgroundColor = (
			isSelected
				? NSColor.controlAccentColor.withAlphaComponent(0.22)
				: NSColor.controlBackgroundColor.withAlphaComponent(0.18)
		).cgColor
		view.layer?.borderColor = (
			isSelected
				? NSColor.controlAccentColor
				: NSColor.separatorColor.withAlphaComponent(0.35)
		).cgColor
	}
}
