#if !APP_STORE
import Cocoa
import ApplicationServices
import CoreGraphics
import SnapFlowKit

struct HyperSwitchWindow {
	let windowID: CGWindowID
	let title: String
	let appName: String
	let bundleIdentifier: String?
	let processID: pid_t
	let bounds: CGRect
	let icon: NSImage
	let snapshot: CGImage?
}

enum HyperSwitchWindowProvider {
	static func hasScreenCaptureAccess() -> Bool {
		if #available(macOS 10.15, *) {
			return CGPreflightScreenCaptureAccess()
		}
		return true
	}

	static func requestScreenCaptureAccessIfNeeded() {
		if #available(macOS 10.15, *), !CGPreflightScreenCaptureAccess() {
			CGRequestScreenCaptureAccess()
		}
	}

	static func visibleWindows(previewLimit: Int = 12) -> [HyperSwitchWindow] {
		guard
			let rawWindows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
				as? [[String: Any]]
		else {
			return []
		}

		let windows = rawWindows.compactMap(candidate)
		let selected = HyperSwitchCandidate.select(windows, allSpaceIDs: allSpaceIDs())
		return selected.enumerated().map { index, item in
			makeWindow(item, includePreview: index < previewLimit)
		}
	}

	private static func allSpaceIDs() -> Set<CGWindowID> {
		let numbers = NSWindow.windowNumbers(options: [.allApplications, .allSpaces]) ?? []
		return Set(numbers.map(\.uint32Value))
	}

	static func activate(_ item: HyperSwitchWindow) {
		guard AXIsProcessTrusted(),
		      let application = NSRunningApplication(processIdentifier: item.processID),
		      application.bundleIdentifier == item.bundleIdentifier else { return }
		// Some apps expose no usable AX window outside the active Space.
		// Only activate by process when the selected ID is still its sole window.
		if let raw = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
			let windows = raw.compactMap(candidate).filter { $0.processID == item.processID }
			let current = HyperSwitchCandidate.select(windows, allSpaceIDs: allSpaceIDs())
			if HyperSwitchCandidate.canActivateApplication(for: item.windowID, in: current) {
				if application.activate(options: [.activateIgnoringOtherApps]) { return }
			}
		}
		let appElement = AXUIElementCreateApplication(item.processID)
		guard let windowElement = axWindow(in: appElement, matching: item) else { return }

		guard AXUIElementPerformAction(windowElement, kAXRaiseAction as CFString) == .success else { return }
		application.activate(options: [.activateIgnoringOtherApps])
		AXUIElementSetAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, windowElement)
		AXUIElementSetAttributeValue(windowElement, kAXMainAttribute as CFString, kCFBooleanTrue)
	}

	private static func candidate(_ info: [String: Any]) -> HyperSwitchCandidate? {
		guard let id = info[kCGWindowNumber as String] as? CGWindowID,
		      let pid = info[kCGWindowOwnerPID as String] as? pid_t,
		      pid != ProcessInfo.processInfo.processIdentifier,
		      info[kCGWindowLayer as String] as? Int == 0 else { return nil }
		let identity = identity(info)
		guard let bounds = identity.bounds, bounds.width >= 80, bounds.height >= 60,
		      let name = (info[kCGWindowOwnerName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
		      !name.isEmpty else { return nil }
		return HyperSwitchCandidate(
			id: id, processID: pid, appName: name, identity: identity,
			onScreen: info[kCGWindowIsOnscreen as String] as? Bool == true
		)
	}

	private static func makeWindow(_ item: HyperSwitchCandidate, includePreview: Bool) -> HyperSwitchWindow {
		let application = NSRunningApplication(processIdentifier: item.processID)
		let icon = application?.icon ?? NSWorkspace.shared.icon(forFileType: "app")
		icon.size = NSSize(width: 32, height: 32)

		return HyperSwitchWindow(
			windowID: item.id,
			title: item.identity.title,
			appName: item.appName,
			bundleIdentifier: application?.bundleIdentifier,
			processID: item.processID,
			bounds: item.identity.bounds ?? .zero,
			icon: icon,
			snapshot: includePreview ? snapshot(for: item.id) : nil
		)
	}

	private static func snapshot(for windowID: CGWindowID) -> CGImage? {
		CGWindowListCreateImage(
			.null,
			.optionIncludingWindow,
			windowID,
			[.boundsIgnoreFraming, .bestResolution]
		)
	}

	private static func axWindow(in appElement: AXUIElement, matching item: HyperSwitchWindow) -> AXUIElement? {
		let windows = axWindows(appElement)

		// Core Graphics and Accessibility both use top-left screen coordinates.
		// Refresh the selected window by ID in case it moved or closed since the preview.
		guard let currentWindows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else {
			return nil
		}
		let processWindows = currentWindows.filter {
			$0[kCGWindowOwnerPID as String] as? pid_t == item.processID &&
				$0[kCGWindowLayer as String] as? Int == 0
		}
		guard let index = processWindows.firstIndex(where: { $0[kCGWindowNumber as String] as? CGWindowID == item.windowID }) else {
			return nil
		}
		let identities = processWindows.map(identity)
		let target = identities[index]
		guard target.uniqueMatch(in: identities) == index else { return nil }
		let candidates = windows.map(axIdentity)
		let onScreen = processWindows[index][kCGWindowIsOnscreen as String] as? Bool == true
		let match = target.accessibilityMatch(in: candidates, processWindows: identities, onScreen: onScreen) { index in
			axValue(windows[index], "AXFullScreen") as? Bool == true
		}
		guard let match else { return nil }
		return windows[match]
	}

	private static func identity(_ info: [String: Any]) -> HyperSwitchWindowIdentity {
		let title = (info[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
		return HyperSwitchWindowIdentity(title: title, bounds: bounds)
	}

	private static func axIdentity(_ window: AXUIElement) -> HyperSwitchWindowIdentity {
		let title = (axValue(window, kAXTitleAttribute) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		return HyperSwitchWindowIdentity(title: title, bounds: axBounds(window))
	}

	private static func axWindows(_ app: AXUIElement) -> [AXUIElement] {
		var windows = axValue(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
		// A full-screen Space can expose its window only through AXMainWindow or AXFocusedWindow.
		for key in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
			guard let value = axValue(app, key), CFGetTypeID(value) == AXUIElementGetTypeID(),
			      !windows.contains(where: { CFEqual($0, value) }) else { continue }
			windows.append(value as! AXUIElement)
		}
		return windows
	}

	private static func axBounds(_ window: AXUIElement) -> CGRect? {
		var origin = CGPoint.zero
		var size = CGSize.zero
		func read(_ key: String, type: AXValueType, into pointer: UnsafeMutableRawPointer) -> Bool {
			var raw: CFTypeRef?
			guard AXUIElementCopyAttributeValue(window, key as CFString, &raw) == .success,
			      let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return false }
			return AXValueGetValue(raw as! AXValue, type, pointer)
		}
		guard read(kAXPositionAttribute, type: .cgPoint, into: &origin),
		      read(kAXSizeAttribute, type: .cgSize, into: &size) else { return nil }
		return CGRect(origin: origin, size: size)
	}

	private static func axValue(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
			return nil
		}
		return value
	}
}

final class HyperSwitchWindowController: NSWindowController, NSWindowDelegate {
	private let onClose: () -> Void
	private var windows: [HyperSwitchWindow]
	private var selectedIndex = 0
	private var keyDownMonitor: Any?
	private var localFlagsMonitor: Any?
	private var globalFlagsMonitor: Any?
	private var isClosing = false
	private weak var scrollView: NSScrollView?
	private weak var hintLabel: NSTextField?
	private var gridView: HyperSwitchGridView?
	private var gridHeightConstraint: NSLayoutConstraint?
	private var rowViews = [NSView]()
	private let positionLabel = NSTextField(labelWithString: "")
	private static let initialWindowSize = NSSize(width: 720, height: 390)
	private static let windowHorizontalChrome: CGFloat = 40 + 2 * FloatingPanelView.padding

	private let useClothesline: Bool
	private var collection: PanelCollectionView?
	private var commandHeld = false
	private var pendingSelection: HyperSwitchWindow?

	var isVisible: Bool {
		guard let window else { return false }
		return window.isVisible && !isClosing
	}

	init(useClothesline: Bool, onClose: @escaping () -> Void) {
		self.useClothesline = useClothesline
		self.onClose = onClose
		self.windows = []

		let window = KeyableWindow(
			contentRect: CGRect(origin: .zero, size: Self.initialWindowSize),
			styleMask: [.borderless],
			backing: .buffered,
			defer: false
		)
		window.title = "HyperSwitch"
		window.level = .floating
		window.isOpaque = false
		window.backgroundColor = .clear
		window.hasShadow = false
		window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]

		super.init(window: window)

		window.delegate = self
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	func show(direction: HyperSwitchDirection?) {
		isClosing = false
		SnapFlowKit.disable(.hyperSwitch)
		HyperSwitchWindowProvider.requestScreenCaptureAccessIfNeeded()
		// The event tap dispatches asynchronously. Command may already be up.
		commandHeld = direction != nil && SnapFlowKit.getShortcut(for: .hyperSwitch)?.modifiers.contains(.command) == true
		let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
		windows = HyperSwitchWindowProvider.visibleWindows()
		selectedIndex = direction?.initialIndex(
			count: windows.count, frontmostFirst: windows.first?.processID == frontmostPID
		) ?? 0
		defer {
			if commandHeld {
				commitIfCommandReleased(flags: NSEvent.modifierFlags)
			}
		}
		setupContentView()
		window?.alphaValue = 0
		window?.makeKeyAndOrderFront(nil)
		window?.layoutIfNeeded()
		if !useClothesline {
			updateDocumentSize()
			window?.center()
		}
		updateSelection()
		NSApp.activate(ignoringOtherApps: true)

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
	}

	func select(_ direction: HyperSwitchDirection) {
		select(offset: direction.rawValue)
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

	private func setupContentView() {
		guard let window else { return }

		let hint: String
		if windows.isEmpty {
			hint = "没有可切换的窗口    Esc 关闭"
		} else if !windows.contains(where: { $0.snapshot != nil }), !HyperSwitchWindowProvider.hasScreenCaptureAccess() {
			hint = "请在系统设置 > 隐私与安全性 > 屏幕录制中允许随取"
		} else {
			hint = commandHeld ? "窗口切换    Tab 选择    松开 Command 切换    Esc 关闭" : "窗口切换    ← → 选择    ⏎ 切换    Esc 关闭"
		}
		if useClothesline {
			let collection = ClotheslineView(window: window, count: windows.count, hint: hint).collection
			self.collection = collection
			collection.register(WindowItem.self, forItemWithIdentifier: WindowItem.identifier)
			collection.dataSource = self
			collection.onItemClick = { [weak self] index in
				self?.selectedIndex = index
				self?.commitSelection()
			}
			collection.reloadData()
		} else {
			setupTraditionalGrid(in: window)
		}

		keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
			guard let self, !self.isClosing else { return event }
			switch event.keyCode {
			case 48:
				guard let direction = HyperSwitchDirection.tab(modifiers: event.modifierFlags, requiresCommand: false) else { return event }
				self.select(direction)
				return nil
			case 125, 124:
				self.select(offset: 1)
				return nil
			case 126, 123:
				self.select(offset: -1)
				return nil
			case 36, 76:
				self.commitSelection()
				return nil
			case 53:
				self.closeWindow()
				return nil
			default:
				return event
			}
		}

		localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
			self?.commitIfCommandReleased(flags: event.modifierFlags)
			return event
		}

		globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
			self?.commitIfCommandReleased(flags: event.modifierFlags)
		}

	}

	private func setupTraditionalGrid(in window: NSWindow) {
		window.isMovableByWindowBackground = true
		let contentView = NSView()
		let titleLabel = NSTextField(labelWithString: "窗口切换")
		titleLabel.translatesAutoresizingMaskIntoConstraints = false
		titleLabel.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
		contentView.addSubview(titleLabel)

		positionLabel.translatesAutoresizingMaskIntoConstraints = false
		positionLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
		positionLabel.textColor = .secondaryLabelColor
		contentView.addSubview(positionLabel)

		let hintLabel = NSTextField(labelWithString: "")
		hintLabel.translatesAutoresizingMaskIntoConstraints = false
		hintLabel.font = .systemFont(ofSize: 12)
		hintLabel.textColor = .secondaryLabelColor
		hintLabel.lineBreakMode = .byTruncatingTail
		self.hintLabel = hintLabel
		contentView.addSubview(hintLabel)

		let gridView = HyperSwitchGridView()
		gridView.translatesAutoresizingMaskIntoConstraints = false
		let gridHeightConstraint = gridView.heightAnchor.constraint(equalToConstant: HyperSwitchLayout.cardSize.height)
		self.gridHeightConstraint = gridHeightConstraint
		self.gridView = gridView

		let scrollView = NSScrollView()
		scrollView.translatesAutoresizingMaskIntoConstraints = false
		scrollView.drawsBackground = false
		scrollView.borderType = .noBorder
		scrollView.hasHorizontalScroller = false
		scrollView.hasVerticalScroller = false
		scrollView.autohidesScrollers = true
		scrollView.documentView = gridView
		self.scrollView = scrollView
		contentView.addSubview(scrollView)

		window.contentView = FloatingPanelView(content: contentView)
		NSLayoutConstraint.activate([
			titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
			titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 17),
			positionLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 10),
			positionLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
			hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: positionLabel.trailingAnchor, constant: 8),
			hintLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
			hintLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

			scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
			scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
			scrollView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
			scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),

			gridView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
			gridView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
			gridView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
			gridHeightConstraint
		])

		updateHint()
		rowViews = windows.enumerated().map(makeRow)

		if windows.isEmpty {
			let emptyLabel = NSTextField(labelWithString: "没有可切换的窗口")
			emptyLabel.textColor = .secondaryLabelColor
			emptyLabel.translatesAutoresizingMaskIntoConstraints = false
			let container = NSView()
			container.addSubview(emptyLabel)
			NSLayoutConstraint.activate([
				emptyLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
				emptyLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor)
			])
			rowViews = [container]
		}
		gridView.setCards(rowViews)
		updateDocumentSize()
	}

	private func updateHint() {
		guard windows.count > 1 else {
			hintLabel?.stringValue = "Esc  关闭"
			return
		}
		if !windows.contains(where: { $0.snapshot != nil }), !HyperSwitchWindowProvider.hasScreenCaptureAccess() {
			hintLabel?.stringValue = "允许屏幕录制后可预览窗口"
		} else {
			hintLabel?.stringValue = commandHeld ? "Tab  选择    松开 ⌘ 切换    Esc  关闭" : "← →  选择    ⏎  切换    Esc  关闭"
		}
	}

	private func makeRow(index: Int, item: HyperSwitchWindow) -> NSView {
		let card = HyperSwitchCardView(index: index)
		card.translatesAutoresizingMaskIntoConstraints = true
		card.target = self
		card.action = #selector(rowClicked(_:))

		let preview = HyperSwitchPreviewView()
		preview.translatesAutoresizingMaskIntoConstraints = false
		preview.setPreview(item.snapshot, fallback: item.icon)
		card.contentView.addSubview(preview)

		let iconView = NSImageView()
		iconView.translatesAutoresizingMaskIntoConstraints = false
		iconView.image = item.icon
		iconView.isHidden = item.snapshot == nil
		card.contentView.addSubview(iconView)

		let appLabel = NSTextField(labelWithString: item.appName)
		appLabel.translatesAutoresizingMaskIntoConstraints = false
		appLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
		appLabel.lineBreakMode = .byTruncatingTail
		card.contentView.addSubview(appLabel)

		let titleLabel = NSTextField(labelWithString: item.title.isEmpty ? "无标题窗口" : item.title)
		titleLabel.translatesAutoresizingMaskIntoConstraints = false
		titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
		titleLabel.textColor = .secondaryLabelColor
		titleLabel.lineBreakMode = .byTruncatingTail
		card.contentView.addSubview(titleLabel)

		NSLayoutConstraint.activate([
			preview.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 9),
			preview.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -9),
			preview.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 9),
			preview.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -53),

			iconView.leadingAnchor.constraint(equalTo: preview.leadingAnchor, constant: 3),
			iconView.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 10),
			iconView.widthAnchor.constraint(equalToConstant: 32),
			iconView.heightAnchor.constraint(equalToConstant: 32),

			appLabel.leadingAnchor.constraint(equalTo: iconView.leadingAnchor, constant: item.snapshot == nil ? 0 : 40),
			appLabel.trailingAnchor.constraint(equalTo: preview.trailingAnchor, constant: -3),
			appLabel.topAnchor.constraint(equalTo: iconView.topAnchor, constant: -1),
			titleLabel.leadingAnchor.constraint(equalTo: appLabel.leadingAnchor),
			titleLabel.trailingAnchor.constraint(equalTo: appLabel.trailingAnchor),
			titleLabel.topAnchor.constraint(equalTo: appLabel.bottomAnchor, constant: 1)
		])

		return card
	}

	private func select(offset: Int) {
		guard !windows.isEmpty else { return }
		selectedIndex = (selectedIndex + offset + windows.count) % windows.count
		updateSelection()
	}

	private func updateSelection() {
		guard windows.indices.contains(selectedIndex) else { return }
		if let collection {
			collection.selectCard(at: selectedIndex)
			return
		}
		positionLabel.stringValue = windows.isEmpty ? "" : "\(selectedIndex + 1) / \(windows.count)"
		for (index, rowView) in rowViews.enumerated() {
			(rowView as? HyperSwitchCardView)?.setSelected(index == selectedIndex)
		}
		scrollSelectedCardIntoView()
	}

	private func commitSelection() {
		guard !isClosing, windows.indices.contains(selectedIndex) else { return }
		pendingSelection = windows[selectedIndex]
		closeWindow()
	}

	private func commitIfCommandReleased(flags: NSEvent.ModifierFlags) {
		if flags.contains(.command) {
			commandHeld = true
		} else if commandHeld {
			commitSelection()
		}
	}

	private func updateDocumentSize() {
		guard let window, let scrollView, let gridView else { return }
		window.layoutIfNeeded()
		let screen = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? Self.initialWindowSize
		let maxWidth = min(screen.width - 80, 1480) - Self.windowHorizontalChrome
		let layout = HyperSwitchLayout(count: windows.count, maxWidth: maxWidth)
		gridView.columns = layout.columns
		gridHeightConstraint?.constant = layout.size.height
		let chromeHeight = window.frame.height - scrollView.frame.height
		let height = min(screen.height - 80, 780, ceil(chromeHeight + layout.size.height))
		scrollView.hasVerticalScroller = layout.size.height > height - chromeHeight
		var frame = window.frame
		let width = layout.size.width + Self.windowHorizontalChrome
		frame.origin.x += (frame.width - width) / 2
		frame.origin.y += frame.height - height
		frame.size = NSSize(width: width, height: height)
		window.setFrame(frame, display: true, animate: false)
		window.layoutIfNeeded()
		gridView.layoutSubtreeIfNeeded()
	}

	private func scrollSelectedCardIntoView() {
		guard
			let scrollView,
			rowViews.indices.contains(selectedIndex)
		else {
			return
		}

		let row = rowViews[selectedIndex]
		scrollView.contentView.scrollToVisible(row.frame)
		scrollView.reflectScrolledClipView(scrollView.contentView)
	}

	@objc private func rowClicked(_ sender: HyperSwitchCardView) {
		selectedIndex = sender.index
		commitSelection()
	}

	func windowWillClose(_ notification: Notification) {
		if let keyDownMonitor {
			NSEvent.removeMonitor(keyDownMonitor)
			self.keyDownMonitor = nil
		}
		if let localFlagsMonitor {
			NSEvent.removeMonitor(localFlagsMonitor)
			self.localFlagsMonitor = nil
		}
		if let globalFlagsMonitor {
			NSEvent.removeMonitor(globalFlagsMonitor)
			self.globalFlagsMonitor = nil
		}
		SnapFlowKit.enable(.hyperSwitch)
		if let item = pendingSelection {
			pendingSelection = nil
			DispatchQueue.main.async {
				HyperSwitchWindowProvider.activate(item)
			}
		}
		onClose()
	}

	func windowDidResignKey(_ notification: Notification) {
		closeWindow()
	}
}

extension HyperSwitchWindowController: NSCollectionViewDataSource {
	func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
		windows.count
	}

	func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
		let cell = collectionView.makeItem(withIdentifier: WindowItem.identifier, for: indexPath)
		(cell as? WindowItem)?.configure(windows[indexPath.item])
		return cell
	}
}

private final class WindowItem: NSCollectionViewItem {
	static let identifier = NSUserInterfaceItemIdentifier("WindowItem")
	private lazy var content = WindowCardContent(in: view)

	override var isSelected: Bool {
		didSet { (view as? ClotheslineCard)?.selected = isSelected }
	}

	override func loadView() {
		view = ClotheslineCard()
	}

	func configure(_ item: HyperSwitchWindow) {
		content.configure(item)
	}
}

private final class WindowCardContent {
	private let preview = HyperSwitchPreviewView()
	private let iconView = NSImageView()
	private let appLabel = NSTextField(labelWithString: "")
	private let titleLabel = NSTextField(labelWithString: "")

	func configure(_ item: HyperSwitchWindow) {
		preview.setPreview(item.snapshot, fallback: item.icon)
		iconView.image = item.icon
		appLabel.stringValue = item.appName
		titleLabel.stringValue = item.title.isEmpty ? "无标题窗口" : item.title
	}

	init(in view: NSView) {
		let inset: CGFloat = 28
		preview.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(preview)

		iconView.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(iconView)

		appLabel.translatesAutoresizingMaskIntoConstraints = false
		appLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
		appLabel.lineBreakMode = .byTruncatingTail
		view.addSubview(appLabel)

		titleLabel.translatesAutoresizingMaskIntoConstraints = false
		titleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
		titleLabel.textColor = .secondaryLabelColor
		titleLabel.lineBreakMode = .byTruncatingTail
		view.addSubview(titleLabel)

		NSLayoutConstraint.activate([
			preview.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			preview.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			preview.topAnchor.constraint(equalTo: view.topAnchor, constant: 51),
			preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: 9.0 / 16.0),

			iconView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			iconView.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 8),
			iconView.widthAnchor.constraint(equalToConstant: 28),
			iconView.heightAnchor.constraint(equalToConstant: 28),

			appLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
			appLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			appLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),

			titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
			titleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
			titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 8)
		])
	}
}

final class HyperSwitchGridView: NSView {
	private let cardSize = HyperSwitchLayout.cardSize
	private let spacing = HyperSwitchLayout.spacing
	var columns = 1 {
		didSet { needsLayout = true }
	}
	private var cards = [NSView]()

	override var isFlipped: Bool {
		true
	}

	func setCards(_ cards: [NSView]) {
		self.cards.forEach { $0.removeFromSuperview() }
		self.cards = cards
		cards.forEach { addSubview($0) }
		needsLayout = true
	}

	override func layout() {
		super.layout()
		let stride = (bounds.width + spacing) / CGFloat(columns)
		for (index, card) in cards.enumerated() {
			let column = index % columns
			let row = index / columns
			let itemsInRow = min(columns, cards.count - row * columns)
			let inset = CGFloat(columns - itemsInRow) * stride / 2
			card.frame = NSRect(
				x: inset + CGFloat(column) * stride,
				y: CGFloat(row) * (cardSize.height + spacing),
				width: max(0, stride - spacing),
				height: cardSize.height
			)
		}
	}
}

final class HyperSwitchCardView: NSView {
	let index: Int
	let contentView = NSView()
	weak var target: AnyObject?
	var action: Selector?
	private var selected = false

	init(index: Int) {
		self.index = index
		super.init(frame: .zero)
		wantsLayer = true
		layer?.cornerRadius = 15
		contentView.autoresizingMask = [.width, .height]
		addSubview(contentView)
		addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidChangeEffectiveAppearance() {
		super.viewDidChangeEffectiveAppearance()
		setSelected(selected)
	}

	@objc private func clicked() {
		guard let action else { return }
		NSApp.sendAction(action, to: target, from: self)
	}

	func setSelected(_ selected: Bool) {
		self.selected = selected
		let color = selected ? NSColor.controlAccentColor : NSColor.labelColor
		layer?.backgroundColor = color.withAlphaComponent(selected ? 0.16 : 0.045).cgColor
		layer?.borderWidth = selected ? 2.5 : 1
		layer?.borderColor = color.withAlphaComponent(selected ? 1 : 0.08).cgColor
	}
}

final class HyperSwitchPreviewView: NSView {
	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		wantsLayer = true
		layer?.cornerRadius = 8
		layer?.masksToBounds = true
		layer?.backgroundColor = NSColor.black.withAlphaComponent(0.09).cgColor
		layer?.contentsGravity = .resizeAspect
		layer?.minificationFilter = .trilinear
		layer?.magnificationFilter = .linear
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		layer?.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
	}

	func setPreview(_ snapshot: CGImage?, fallback icon: NSImage) {
		subviews.forEach { $0.removeFromSuperview() }
		layer?.contents = nil
		if let snapshot {
			layer?.contentsGravity = .resizeAspect
			layer?.contents = snapshot
			return
		}

		let imageView = NSImageView(image: icon)
		imageView.translatesAutoresizingMaskIntoConstraints = false
		imageView.imageScaling = .scaleProportionallyUpOrDown
		addSubview(imageView)
		NSLayoutConstraint.activate([
			imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
			imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
			imageView.widthAnchor.constraint(equalToConstant: 56),
			imageView.heightAnchor.constraint(equalToConstant: 56)
		])
	}
}
#endif
