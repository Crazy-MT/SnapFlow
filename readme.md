# 随取（SnapFlow）

[Mac App Store](https://apps.apple.com/cn/app/id6818201856) · [下载 GitHub 最新版](https://github.com/Crazy-MT/SnapFlow/releases/latest) · [English](#english)

随取常驻 macOS 菜单栏。双击 ⌘ 搜索应用，按 ⌘⇧V 找回刚才复制的内容，或用 ⌘Tab 在不同桌面的窗口之间切换。

![随取 v0.9.0 晾衣绳动效示意，夹着文字、图片和链接的卡片依次摆动，绳子随之起伏](docs/images/clothesline.gif)

*GitHub 版 v0.9.0 · 使用示例剪贴板内容演示展开、拨动与收起。*

## 中文

### 选择版本

两个版本都支持 macOS 10.15 及以上系统，提供应用快捷启动、网页搜索、剪贴板历史和 PasteFlow。

| | [Mac App Store 版](https://apps.apple.com/cn/app/id6818201856) | [GitHub 版 v0.9.0](https://github.com/Crazy-MT/SnapFlow/releases/tag/v0.9.0) |
| --- | --- | --- |
| 启动快捷键 | 可绑定 3 个应用 | 可增删快捷键，绑定应用或脚本 |
| 打开搜索 | ⌘⇧空格 | 双击 ⌘ |
| 剪贴板历史 | ⌘⇧V | ⌘⇧V，可切换晾衣绳和传统样式 |
| 跨桌面窗口切换、屏幕顶端触发 | 暂不支持 | 支持 |
| 权限与更新 | 无需辅助功能或录屏权限，由 App Store 更新 | 右键菜单栏图标，选择「权限引导」或「检查更新」 |

**想体验晾衣绳？** [下载 SnapFlow-v0.9.0.pkg](https://github.com/Crazy-MT/SnapFlow/releases/download/v0.9.0/SnapFlow-v0.9.0.pkg)，双击安装后从「应用程序」打开 SnapFlow。该安装包已签名并通过 Apple 公证。使用窗口切换时，请按引导允许「辅助功能」和「录屏与系统录音」，用于切换窗口和显示预览。

### 晾衣绳与窗口切换

剪贴板记录和窗口预览都能挂在屏幕上方。面板展开时，卡片绕着夹子轻摆。鼠标划过卡片，绳子会起伏，旁边的卡片也会跟着晃动。滚动鼠标滚轮或使用触控板可以横向浏览。

右键点击菜单栏图标，两个开关可以分别设置。

- **使用晾衣绳样式**默认开启。关闭后，剪贴板历史恢复为居中横排，窗口切换恢复为网格。
- **鼠标停留在屏幕顶端显示面板**默认关闭。开启后，在屏幕顶端停留约 0.3 秒，左半边打开剪贴板历史，右半边打开窗口切换。用鼠标唤出的晾衣绳会在移开后收起。

按住 **⌘** 再按 **Tab** 逐个选择窗口，**⇧Tab** 反向选择，松开 **⌘** 切换，**Esc** 取消。列表支持其他桌面和全屏窗口。左键点击菜单栏图标，在「快捷键」里可以修改组合键或点击「预览」。

### 找回复制过的内容

按 **⌘⇧V** 查看最近 **50 条**文字、图片和文件记录。卡片上会显示来源应用。用左右方向键选择后按回车，或直接点击卡片，随取会把内容放回剪贴板并切回原应用。**按 ⌘V 才会粘贴。**

历史保存在本次运行的内存中，跳过标记为隐藏或临时的剪贴板内容。可在右键菜单取消勾选「启用剪贴板历史/PasteFlow」，同时暂停记录和智能动作。

### 快速搜索与启动

- 双击 **⌘**，输入应用名或关键词，用上下方向键选中结果后回车。网页搜索可选 Bing 或 Google。
- 输入 `github SnapFlow` 搜索 GitHub 仓库，输入 `pub dio` 搜索 pub.dev。输入 `12+3*4` 可计算并复制结果。
- 左键点击菜单栏图标，进入「快捷键」→「＋ 添加快捷键」，录制组合键并点击「浏览」选择应用或脚本。
- 右键菜单中的「显示菜单栏网速」可控制上传和下载速度的显示。

### PasteFlow 智能动作

复制可识别的内容后，鼠标附近会出现操作面板。按 **⏎** 执行，按 **Esc** 关闭。在「智能动作」中可逐项开关。

| 复制的内容 | 可用操作 |
| --- | --- |
| 链接、邮箱、电话、地址 | 打开网页、写邮件、拨号、查看地图 |
| JSON、颜色、算式 | 格式化 JSON、转换 HEX / RGB、复制计算结果 |
| 日期、时间戳 | 添加日历事件、复制换算后的日期 |
| 快递单号、IPv4 地址 | 查询物流、复制 IP |

PasteFlow 的设计参考了 [PurePaste](https://github.com/xiaoyunchengzhu/PurePaste)，晾衣绳交互参考了 [Tendedero](https://github.com/alejandrobujan/tendedero)。

## English

SnapFlow lives in the macOS menu bar. Both editions support macOS 10.15 or later and include app shortcuts, web search, clipboard history and PasteFlow.

- [Mac App Store](https://apps.apple.com/cn/app/id6818201856) — Bind up to three apps and press **⌘⇧Space** to search. This sandboxed edition updates through the App Store and requires no Accessibility or Screen Recording permission.
- [GitHub release](https://github.com/Crazy-MT/SnapFlow/releases/latest) — Download the signed, notarized `.pkg` for the clothesline, screen-edge controls, window switching and script shortcuts. Right-click the menu bar icon for permission setup and updates.

### Try the clothesline

The [v0.9.0 release](https://github.com/Crazy-MT/SnapFlow/releases/tag/v0.9.0) adds a hanging row of cards for clipboard history and window previews. Sweep across the cards to send a ripple down the line. Scroll to browse.

Right-click the menu bar icon for two independent settings. The clothesline is **on by default**. Turn it off to restore the centered clipboard strip and window grid. Top-edge activation is **off by default**. Enable it and hold the pointer at the top edge for about 0.3 seconds. The left half opens clipboard history and the right half opens the window switcher. Move away to retract the mouse-triggered clothesline.

### Everyday shortcuts in the GitHub edition

| Action | How to use it |
| --- | --- |
| Restore a clipboard entry | Press **⌘⇧V** to browse the last 50 text, image and file entries. Click one or press Return to copy it and return to the previous app. Press **⌘V** to paste. |
| Switch windows across Spaces | Hold **⌘** and press **Tab** or **⇧Tab** to cycle through windows, including full-screen windows. Release **⌘** to switch or press **Esc** to cancel. |
| Search and calculate | Double-tap **⌘** to find apps or search Bing or Google. Try `github SnapFlow`, `pub dio` or `12+3*4`. |
| Launch apps and scripts | Click the menu bar icon, open Shortcuts, add a shortcut and choose a file. |
| Use PasteFlow | Copy a link, email, phone number, address, color, JSON, date, timestamp, expression, tracking number or IPv4 address. Press Return to run the suggested action or Esc to dismiss it. |

Clipboard history stays in memory for the current session. Right-click the menu bar icon to pause clipboard history and PasteFlow together or toggle the network speed display.

## 开发 / Development

用 Xcode 打开 `SnapFlow.xcodeproj`，选择 `SnapFlowExample` 运行应用。`swift build` 仅编译内部快捷键模块。

```sh
swift build
xcodebuild -project SnapFlow.xcodeproj -scheme SnapFlowExample build
xcodebuild -project SnapFlow.xcodeproj -scheme SnapFlowTests test
swiftlint
```

| 路径 / Path | 用途 / Purpose |
| --- | --- |
| [SnapFlowExample](SnapFlowExample) | 菜单栏、设置、搜索、剪贴板和 PasteFlow |
| [Clothesline.swift](SnapFlowExample/Clothesline.swift) | 顶端触发、卡片布局和晾衣绳动画 |
| [HyperSwitchWindowController.swift](SnapFlowExample/HyperSwitchWindowController.swift) | 窗口预览、跨桌面切换和传统网格 |
| [Sources/SnapFlowKit](Sources/SnapFlowKit) | 内部全局快捷键注册、录制和事件分发 |
| [SnapFlowTests](SnapFlowTests) | 快捷键、剪贴板、动效、窗口选择、搜索、PasteFlow 和更新测试 |

## License

[MIT](license)
