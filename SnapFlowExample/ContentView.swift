import SwiftUI
import AppKit
import SnapFlowKit

private struct ShortcutRow: View {
	@ObservedObject var action: ShortcutAction
	let number: Int
	let onDelete: () -> Void

	var body: some View {
		HStack {
			Text("快捷键 \(number)")
				.frame(minWidth: 60, alignment: .leading)
			SnapFlowKit.Recorder(for: action.shortcut)
			TextField("未选择路径", text: $action.path)
				.textFieldStyle(.roundedBorder)
			Button("浏览…") {
				selectSoftwareOrScript { action.path = $0 }
			}
			Button("删除", action: onDelete)
				.accessibility(label: Text("删除快捷键 \(number)"))
		}
	}
}

struct UsageGuideRow: View {
	let title: String
	let detail: String

	var body: some View {
		VStack(alignment: .leading, spacing: 3) {
			Text(title)
				.font(.subheadline)
				.fontWeight(.semibold)
			Text(detail)
				.font(.caption)
				.foregroundColor(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
	}
}

private struct PasteFlowActionToggle: View {
	let action: PasteFlowAction
	@State private var enabled: Bool

	init(action: PasteFlowAction) {
		self.action = action
		_enabled = State(initialValue: action.isEnabled())
	}

	var body: some View {
		HStack {
			Text(action.title)
			Spacer()
			Toggle(action.title, isOn: Binding(
					get: { enabled },
					set: { value in
						enabled = value
						action.setEnabled(value)
					}
				))
			.labelsHidden()
			.controlSize(.small)
			.toggleStyle(SwitchToggleStyle())
		}
	}
}

private enum SettingsTab: String, CaseIterable {
	case actions = "智能动作"
	case shortcuts = "快捷键"
	case guide = "使用指南"
}

struct ContentView: View {
	@ObservedObject var model: ShortcutActionsModel
	let onShowHyperSwitchPreview: () -> Void
	@State private var tab = SettingsTab.actions

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 10) {
				Image(nsImage: NSApp.applicationIconImage)
					.resizable()
					.frame(width: 36, height: 36)
				Text("随取").font(.system(size: 22, weight: .semibold))
				Spacer()
				Text(AppVersionLabel.text().replacingOccurrences(of: "随取 ", with: ""))
					.font(.caption).foregroundColor(.secondary)
			}
			.padding(.horizontal, 22).padding(.vertical, 14)

			HStack(spacing: 24) {
				ForEach(SettingsTab.allCases, id: \.self) { item in
					Button(action: { tab = item }) {
						VStack(spacing: 8) {
							Text(item.rawValue).fontWeight(tab == item ? .semibold : .regular)
								.foregroundColor(tab == item ? .primary : .secondary)
							Capsule().fill(tab == item ? Color.accentColor : Color.clear)
								.frame(height: 3)
						}
						.fixedSize(horizontal: true, vertical: false)
						.contentShape(Rectangle())
					}
					.buttonStyle(PlainButtonStyle())
					.accessibility(addTraits: tab == item ? .isSelected : [])
				}
			}
			.padding(.horizontal, 24)
			Divider()
			ScrollView {
				VStack(alignment: .leading, spacing: 14) {
					if tab == .actions {
						actionGroup("链接与联系", [.openURL, .composeEmail, .callPhone, .openMap])
						actionGroup("内容转换", [.copyHEX, .copyRGB, .copyJSON, .copyResult])
						actionGroup("日期与查询", [.addCalendar, .copyDate, .trackPackage, .copyIP])
					} else if tab == .shortcuts {
						shortcuts
					} else {
						guide
					}
				}
				.padding(20)
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.background(Color(NSColor.windowBackgroundColor))
		}
		.frame(width: 560, height: 460)
	}

	private func actionGroup(_ title: String, _ actions: [PasteFlowAction]) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(title).font(.caption).fontWeight(.semibold).foregroundColor(.secondary)
			VStack(spacing: 0) {
				ForEach(0..<((actions.count + 1) / 2), id: \.self) { row in
					if row > 0 { Divider() }
					HStack(spacing: 0) {
						ForEach(Array(actions.dropFirst(row * 2).prefix(2)), id: \.self) { action in
							PasteFlowActionToggle(action: action)
								.frame(maxWidth: .infinity)
								.padding(.horizontal, 12).padding(.vertical, 5)
						}
					}
				}
			}
			.background(Color(NSColor.controlBackgroundColor))
			.cornerRadius(9)
		}
	}

	private var shortcuts: some View {
		VStack(alignment: .leading, spacing: 16) {
			HStack {
				Text("窗口切换")
					.frame(width: 80, alignment: .leading)
				SnapFlowKit.Recorder(for: .hyperSwitch)
				Button("预览") {
					onShowHyperSwitchPreview()
				}
				Text("显示当前窗口列表")
					.foregroundColor(.secondary)
			}

			Divider()
			ForEach(Array(model.actions.enumerated()), id: \.element.id) { index, action in
				ShortcutRow(action: action, number: index + 1) {
					model.remove(action)
				}
			}
			Button("＋ 添加快捷键") { model.add() }
			Text("录制快捷键，再选择要打开的 App 或脚本。").foregroundColor(.secondary)
		}
	}

	private var guide: some View {
		VStack(alignment: .leading, spacing: 16) {
			UsageGuideRow(
				title: "快捷键设置",
				detail: "在「快捷键」中点击录制框，再点击「浏览」选择 App 或脚本。"
			)

			UsageGuideRow(
				title: "快速搜索",
				detail: "双击 Command 打开搜索框。输入关键词直接搜索，也可以使用 pub xxx 或 github xxx 快速搜索对应站点。"
			)

			UsageGuideRow(
				title: "剪贴板历史",
				detail: "按 Command + Shift + V 打开最近复制内容，选择后回车会切回原 App，并只复制到剪贴板。"
			)

			UsageGuideRow(
				title: "窗口切换",
				detail: "按住 Command 后按 Tab 打开横向窗口列表，继续按 Tab 选择下一个窗口，松开 Command 切换到当前选中窗口。"
			)

			UsageGuideRow(
				title: "PasteFlow 智能动作",
				detail: "复制 URL、邮箱、颜色、JSON、算式等内容后，会自动弹出可执行动作，例如打开链接、复制格式化结果。"
			)

			UsageGuideRow(
				title: "状态栏入口",
				detail: "右键点击菜单栏图标可切换晾衣绳和传统样式，也可单独开启顶端触发。鼠标在屏幕顶端稍停，左半边打开剪贴板历史，右半边打开窗口切换。"
			)
		}
	}
}

private func selectSoftwareOrScript(onSelect: @escaping (String) -> Void) {
	let openPanel = NSOpenPanel()
	openPanel.allowedFileTypes = ["app", "sh", "command", "scpt", "applescript"]
	openPanel.allowsMultipleSelection = false
	openPanel.canChooseDirectories = false
	openPanel.canChooseFiles = true
	openPanel.message = "选择一个 App 或脚本"

	if openPanel.runModal() == .OK {
		onSelect(openPanel.url?.path ?? "")
	}
}

func runSoftOrScript(path: String) {
	let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
	guard !trimmedPath.isEmpty else { return }

	let url = URL(fileURLWithPath: trimmedPath)

	if url.pathExtension.lowercased() == "app" {
		if #available(macOS 10.15, *) {
			_ = try? NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
		} else {
			NSWorkspace.shared.openFile(url.path)
		}
		return
	}

	let task = ShortcutScript.process(for: url)
	do {
		task.terminationHandler = { process in
			guard process.terminationStatus != 0 else { return }
			DispatchQueue.main.async {
				let alert = NSAlert()
				alert.messageText = "脚本运行失败"
				alert.informativeText = "\(url.lastPathComponent)（退出码 \(process.terminationStatus)）"
				alert.runModal()
			}
		}
		try task.run()
	} catch {
		NSAlert(error: error).runModal()
	}
}
