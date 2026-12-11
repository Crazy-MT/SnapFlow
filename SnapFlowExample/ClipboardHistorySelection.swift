import AppKit

struct ClipboardHistorySource: Equatable {
	let appName: String?
	let bundleIdentifier: String?
	let bundleURL: URL?

	init(appName: String?, bundleIdentifier: String? = nil, bundleURL: URL? = nil) {
		self.appName = appName
		self.bundleIdentifier = bundleIdentifier
		self.bundleURL = bundleURL
	}
}

enum ClipboardHistoryContent: Equatable {
	case text(String)
	case image(Data)
	case files([URL])
}

struct ClipboardHistoryItem: Equatable {
	let content: ClipboardHistoryContent
	let source: ClipboardHistorySource

	init(content: ClipboardHistoryContent, source: ClipboardHistorySource) {
		self.content = content
		self.source = source
	}

	init(content: String, sourceAppName: String?) {
		self.content = .text(content)
		self.source = ClipboardHistorySource(appName: sourceAppName)
	}

	var sourceAppName: String? {
		source.appName
	}
}

enum ClipboardHistorySelection {
	static func nextIndex(current: Int, count: Int) -> Int {
		guard count > 0 else { return -1 }
		return (max(current, 0) + 1) % count
	}

	static func previousIndex(current: Int, count: Int) -> Int {
		guard count > 0 else { return -1 }
		return (max(current, 0) - 1 + count) % count
	}

	static func replacingSelection(with index: Int, count: Int) -> Set<Int> {
		guard index >= 0, index < count else { return [] }
		return [index]
	}

	static func displayText(for text: String) -> String {
		text
	}

	static func previewTitle(for item: ClipboardHistoryItem) -> String {
		switch item.content {
		case let .text(text):
			return text
		case .image:
			return "图片"
		case let .files(urls):
			if urls.count == 1 {
				return urls[0].lastPathComponent
			}

			return "\(urls.count) 个文件"
		}
	}

	static func sourceText(for sourceAppName: String?) -> String {
		let appName = sourceAppName?.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let appName, !appName.isEmpty else {
			return "来自 未知应用"
		}

		return "来自 \(appName)"
	}

	static func inserting(
		_ item: ClipboardHistoryItem,
		into items: [ClipboardHistoryItem],
		maxItems: Int
	) -> [ClipboardHistoryItem] {
		var updatedItems = items.filter { $0.content != item.content }
		updatedItems.insert(item, at: 0)
		if updatedItems.count > maxItems {
			updatedItems.removeLast(updatedItems.count - maxItems)
		}

		return updatedItems
	}
}

final class ClipboardHistoryManager {
	private let pasteboard: NSPasteboard
	private let maxItems: Int
	private(set) var items: [ClipboardHistoryItem] = []
	private var lastChangeCount: Int
	private var timer: Timer?

	/// 轮询发现新复制的文本时回调。
	/// 仅在轮询路径触发，不在 `setClipboardItem`（用户主动回写历史）时触发。
	var onNewClipboardText: ((String) -> Void)?

	init(maxItems: Int, pasteboard: NSPasteboard = .general) {
		self.pasteboard = pasteboard
		self.maxItems = maxItems
		self.lastChangeCount = pasteboard.changeCount
	}

	func start() {
		stop()
		lastChangeCount = pasteboard.changeCount
		let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
			self?.pollPasteboard()
		}
		timer.tolerance = 0.5
		RunLoop.main.add(timer, forMode: .common)
		self.timer = timer
	}

	func stop() {
		timer?.invalidate()
		timer = nil
	}

	func setClipboardItem(_ item: ClipboardHistoryItem) {
		guard let item = normalizedItem(item), writeItemToPasteboard(item) else { return }
		lastChangeCount = pasteboard.changeCount

		items = ClipboardHistorySelection.inserting(
			item,
			into: items,
			maxItems: maxItems
		)
	}

	func pollPasteboard() {
		let changeCount = pasteboard.changeCount
		guard changeCount != lastChangeCount else { return }
		lastChangeCount = changeCount

		let excludedTypes: Set<NSPasteboard.PasteboardType> = [
			.init("org.nspasteboard.ConcealedType"), .init("org.nspasteboard.TransientType")
		]
		guard !(pasteboard.pasteboardItems ?? []).contains(where: {
			!excludedTypes.isDisjoint(with: $0.types)
		}) else { return }

		guard let item = itemFromPasteboard(source: currentSource()) else { return }

		if items.first?.content == item.content { return }

		items = ClipboardHistorySelection.inserting(
			item,
			into: items,
			maxItems: maxItems
		)

		if case let .text(text) = item.content {
			onNewClipboardText?(text)
		}
	}

	private func itemFromPasteboard(source: ClipboardHistorySource) -> ClipboardHistoryItem? {
		if let urls = pasteboard.readObjects(
			forClasses: [NSURL.self],
			options: [.urlReadingFileURLsOnly: true]
		) as? [URL], !urls.isEmpty {
			return ClipboardHistoryItem(content: .files(urls), source: source)
		}

		if let imageData = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff), !imageData.isEmpty {
			return ClipboardHistoryItem(content: .image(imageData), source: source)
		}

		guard let string = pasteboard.string(forType: .string) else { return nil }
		let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return nil }

		return ClipboardHistoryItem(content: .text(string), source: source)
	}

	private func writeItemToPasteboard(_ item: ClipboardHistoryItem) -> Bool {
		pasteboard.clearContents()

		switch item.content {
		case let .text(text):
			return pasteboard.setString(text, forType: .string)
		case let .image(data):
			if let image = NSImage(data: data) {
				return pasteboard.writeObjects([image])
			}

			return pasteboard.setData(data, forType: .tiff)
		case let .files(urls):
			return pasteboard.writeObjects(urls as [NSURL])
		}
	}

	private func normalizedItem(_ item: ClipboardHistoryItem) -> ClipboardHistoryItem? {
		switch item.content {
		case let .text(text):
			let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
			guard !trimmed.isEmpty else { return nil }
			return item
		case let .image(data):
			guard !data.isEmpty else { return nil }
			return item
		case let .files(urls):
			guard !urls.isEmpty else { return nil }
			return item
		}
	}

	private func currentSource() -> ClipboardHistorySource {
		let application = NSWorkspace.shared.frontmostApplication
		return ClipboardHistorySource(
			appName: application?.localizedName,
			bundleIdentifier: application?.bundleIdentifier,
			bundleURL: application?.bundleURL
		)
	}
}
