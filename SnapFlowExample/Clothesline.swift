import AppKit

struct ClotheslinePreference {
	let defaults: UserDefaults
	private let key = "useClotheslineStyle"

	var isEnabled: Bool {
		get { defaults.object(forKey: key) as? Bool ?? true }
		nonmutating set { defaults.set(newValue, forKey: key) }
	}
}

struct TopEdgeTrigger {
	enum Panel { case clipboard, windows }

	private var screen: CGRect?
	private var panel: Panel?
	private var enteredAt: TimeInterval = 0
	private var fired = false

	mutating func update(point: CGPoint, frame: CGRect, time: TimeInterval) -> Panel? {
		let distance = frame.maxY - point.y
		if screen != frame || distance > 10 {
			self = Self()
		}
		guard !fired, distance >= 0, distance <= 2 else {
			panel = nil
			return nil
		}
		let candidate: Panel = point.x < frame.midX ? .clipboard : .windows
		if panel != candidate {
			screen = frame
			panel = candidate
			enteredAt = time
		}
		guard time - enteredAt >= 0.3 else { return nil }
		fired = true
		return candidate
	}
}

final class ClotheslineView: NSView {
	let collection = PanelCollectionView()
	private let strand = StrandView()
	private var breeze: Timer?
	var dismiss: (() -> Void)?
	private var animated: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
	private let scroll = NSScrollView()
	private static let slot = NSSize(width: 260, height: 256)

	init(window: NSWindow, count: Int, hint: String) {
		let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
		let area = screen?.visibleFrame ?? window.frame
		// Leave room for the rotating lower corners, hover scale and rope displacement.
		let padding = NSEdgeInsets(top: 20, left: 72, bottom: 56, right: 72)
		let trayHeight = Self.slot.height + padding.top + padding.bottom
		let height = trayHeight + 32
		let size = NSSize(width: area.width, height: height)
		super.init(frame: NSRect(origin: .zero, size: size))
		window.setFrame(NSRect(origin: NSPoint(x: area.minX, y: area.maxY - height), size: size), display: false)
		strand.frame = bounds
		strand.wantsLayer = true
		strand.installRope(topInset: padding.top + 7)
		addSubview(strand)
		window.contentView = self
		window.hasShadow = false
		window.isMovableByWindowBackground = false

		let width = min(area.width, CGFloat(max(count, 1)) * Self.slot.width + padding.left + padding.right)
		scroll.frame = NSRect(x: (area.width - width) / 2, y: 32, width: width, height: trayHeight)
		scroll.drawsBackground = false
		scroll.hasHorizontalScroller = true
		scroll.scrollerStyle = .overlay
		scroll.autohidesScrollers = true
		scroll.isHidden = count == 0
		strand.addSubview(scroll)

		let layout = NSCollectionViewFlowLayout()
		layout.scrollDirection = .horizontal
		layout.itemSize = Self.slot
		layout.sectionInset = padding
		collection.swingMargin = padding.left
		layout.minimumInteritemSpacing = 0
		layout.minimumLineSpacing = 0
		collection.collectionViewLayout = layout
		collection.backgroundColors = [.clear]
		collection.isSelectable = true
		collection.allowsMultipleSelection = false
		scroll.documentView = collection

		let caption = NSTextField(labelWithString: hint)
		caption.font = .systemFont(ofSize: 12, weight: .medium)
		caption.textColor = .white
		caption.sizeToFit()
		let pill = NSView(frame: NSRect(x: floor((area.width - caption.frame.width) / 2) - 14,
			y: count == 0 ? height - 82 : 4, width: caption.frame.width + 28, height: 28))
		pill.wantsLayer = true
		pill.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.87).cgColor
		pill.layer?.cornerRadius = 14
		caption.setFrameOrigin(NSPoint(x: 14, y: floor((28 - caption.frame.height) / 2)))
		pill.addSubview(caption)
		strand.addSubview(pill)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override func mouseDown(with event: NSEvent) {
		dismiss?()
	}

	func keepsOpen(at point: CGPoint) -> Bool {
		guard let window, let screen = window.screen else { return false }
		let frame = window.frame
		return point.x >= frame.minX && point.x < frame.maxX &&
			point.y >= frame.minY - 12 && point.y <= screen.frame.maxY
	}

	func reveal() {
		window?.alphaValue = 1
		guard animated, let layer = strand.layer else { return }
		let drop = CASpringAnimation(keyPath: "transform.translation.y")
		drop.fromValue = bounds.height + 12
		drop.toValue = 0
		drop.stiffness = 224
		drop.damping = 24.5
		drop.duration = drop.settlingDuration
		layer.add(drop, forKey: "slide")
		swingCards(degrees: 13)
		scheduleBreeze(until: ProcessInfo.processInfo.systemUptime + 60)
	}

	private func swingCards(degrees: CGFloat) {
		let items = collection.visibleItems().sorted { $0.view.frame.minX < $1.view.frame.minX }
		for (index, item) in items.enumerated() {
			(item.view as? ClotheslineCard)?.swing(degrees: degrees, delay: Double(index) * 0.035)
		}
	}

	private var ripples = [ClotheslineRipple]()

	fileprivate func pluck(_ source: ClotheslineCard, event: NSEvent) {
		guard animated, window?.ignoresMouseEvents == false else { return }
		let now = CACurrentMediaTime()
		let x = source.convert(CGPoint(x: source.bounds.midX, y: 0), to: nil).x
		ripples.removeAll { now - $0.start >= ClotheslineRipple.duration }
		let rightward = ripples.last.map { x > $0.x } ?? (event.locationInWindow.x <= x)
		ripples = Array(ripples.suffix(5))
		ripples.append(ClotheslineRipple(x: x, start: now, direction: rightward ? 1 : -1))
		strand.animateRope(ripples, now: now)
		for item in collection.visibleItems() {
			(item.view as? ClotheslineCard)?.follow(ripples, now: now)
		}
	}

	private func scheduleBreeze(until deadline: TimeInterval) {
		breeze = Timer.scheduledTimer(withTimeInterval: .random(in: 7...16), repeats: false) { [weak self] _ in
			guard let self, self.window?.isVisible == true, self.animated,
			      ProcessInfo.processInfo.systemUptime < deadline else { return }
			if let last = self.ripples.last, CACurrentMediaTime() - last.start < ClotheslineRipple.duration {
				self.scheduleBreeze(until: deadline)
				return
			}
			self.swingCards(degrees: Bool.random() ? 4 : -4)
			self.scheduleBreeze(until: deadline)
		}
	}

	func retract() {
		breeze?.invalidate()
		guard let window else { return }
		window.ignoresMouseEvents = true
		guard animated, let layer = strand.layer else {
			window.close()
			return
		}
		let lift = CABasicAnimation(keyPath: "transform.translation.y")
		lift.fromValue = layer.presentation()?.transform.m42 ?? 0
		lift.toValue = bounds.height + 12
		lift.duration = 0.22
		lift.timingFunction = CAMediaTimingFunction(name: .easeIn)
		lift.fillMode = .forwards
		lift.isRemovedOnCompletion = false
		CATransaction.begin()
		CATransaction.setCompletionBlock { window.close() }
		layer.add(lift, forKey: "slide")
		CATransaction.commit()
	}
}

struct ClotheslineRipple {
	static let duration = 1.8
	let x: CGFloat
	let start: TimeInterval
	let direction: CGFloat

	static func pin(x: CGFloat, width: CGFloat) -> CGFloat {
		max(0, min(1, min(x, width - x) / 90))
	}

	static func sample(_ waves: [Self], x: CGFloat, time: TimeInterval) -> (drop: CGFloat, angle: CGFloat) {
		var drop = 0.0
		var angle = 0.0
		for wave in waves {
			let distance = abs(x - wave.x)
			let age = time - wave.start - distance / 3000
			guard age > 0, time - wave.start < duration else { continue }
			let strength = exp(-distance / 415 - 3.1 * age)
			drop += strength * sin(17 * age)
			angle += wave.direction * strength * sin(10 * age)
		}
		return (10 * tanh(drop), -0.21 * tanh(angle))
	}
}

private final class StrandView: NSView {
	private let rope = CAShapeLayer()

	private var topInset: CGFloat = 0

	func installRope(topInset: CGFloat) {
		self.topInset = topInset
		rope.frame = bounds
		rope.fillColor = nil
		rope.lineWidth = 3
		rope.strokeColor = NSColor(calibratedRed: 0.93, green: 0.79, blue: 0.57, alpha: 1).cgColor
		rope.shadowColor = NSColor.black.cgColor
		rope.shadowOpacity = 0.8
		rope.shadowRadius = 1
		rope.shadowOffset = CGSize(width: 0, height: -1)
		rope.path = path([], time: 0)
		layer?.addSublayer(rope)
	}

	private func path(_ waves: [ClotheslineRipple], time: TimeInterval) -> CGPath {
		let path = CGMutablePath()
		let segments = max(1, Int(bounds.width / 14))
		for index in 0...segments {
			let t = CGFloat(index) / CGFloat(segments)
			let x = t * bounds.width
			let pin = ClotheslineRipple.pin(x: x, width: bounds.width)
			let drop = ClotheslineRipple.sample(waves, x: x, time: time).drop * pin
			let point = CGPoint(x: x, y: bounds.maxY - topInset - 39 * t * (1 - t) - drop)
			if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
		}
		return path
	}

	func animateRope(_ waves: [ClotheslineRipple], now: TimeInterval) {
		let animation = CAKeyframeAnimation(keyPath: "path")
		animation.duration = ClotheslineRipple.duration
		animation.values = (0...54).map { path(waves, time: now + Double($0) / 30) }
		rope.add(animation, forKey: "ripple")
	}
}

final class PanelCollectionView: NSCollectionView {
	var swingMargin: CGFloat = 0
	var onItemClick: ((Int) -> Void)?

	func selectCard(at index: Int) {
		let path = IndexPath(item: index, section: 0)
		deselectAll(nil)
		selectItems(at: [path], scrollPosition: [])
		layoutSubtreeIfNeeded()
		if let frame = collectionViewLayout?.layoutAttributesForItem(at: path)?.frame {
			scrollToVisible(frame.insetBy(dx: -swingMargin, dy: 0))
		}
	}

	override func mouseDown(with event: NSEvent) {
		let point = convert(event.locationInWindow, from: nil)
		if let index = indexPathForItem(at: point)?.item {
			onItemClick?(index)
		}
	}

	override func scrollWheel(with event: NSEvent) {
		guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX), let clip = enclosingScrollView?.contentView else {
			super.scrollWheel(with: event)
			return
		}
		let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 32
		scroll(NSPoint(x: clip.bounds.minX - step, y: 0))
	}
}

final class ClotheslineCard: NSView {
	private var hoverArea: NSTrackingArea?
	private var hovered = false
	private let tilt = CGFloat.random(in: -1.4...1.4)

	var selected = false {
		didSet {
			needsDisplay = true
			if oldValue != selected { updateLift() }
		}
	}

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		if let hoverArea { removeTrackingArea(hoverArea) }
		let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
		addTrackingArea(area)
		hoverArea = area
	}

	override func mouseEntered(with event: NSEvent) {
		guard !hovered else { return }
		hovered = true
		(window?.contentView as? ClotheslineView)?.pluck(self, event: event)
	}

	override func mouseExited(with event: NSEvent) {
		hovered = false
		updateLift()
	}

	private var waves = [ClotheslineRipple]()

	fileprivate func follow(_ ripples: [ClotheslineRipple], now: TimeInterval) {
		wantsLayer = true
		guard let layer else { return }
		waves = ripples
		let x = convert(CGPoint(x: bounds.midX, y: 0), to: nil).x
		let pin = ClotheslineRipple.pin(x: x, width: window?.frame.width ?? 0)
		let current = layer.presentation()?.transform ?? layer.transform
		let currentScale = hypot(current.m11, current.m12)
		let initial = ClotheslineRipple.sample(waves, x: x, time: now)
		let rest = tilt * .pi / 180
		let residual = atan2(current.m12, current.m11) - initial.angle - rest
		let target = hovered || selected ? 1.035 : 1.0
		let motion = CAKeyframeAnimation(keyPath: "transform")
		motion.duration = ClotheslineRipple.duration
		motion.values = (0...54).map { frame -> NSValue in
			let t = Double(frame) / 30
			let wave = ClotheslineRipple.sample(ripples, x: x, time: now + t)
			let angle = min(0.26, max(-0.26, rest + wave.angle + residual * exp(-6 * t)))
			let scale = target + (currentScale - target) * exp(-18 * t)
			var matrix = ClotheslineMotion.transform(angle: angle, scale: scale, width: bounds.width)
			matrix.m42 += wave.drop * pin
			return NSValue(caTransform3D: matrix)
		}
		motion.fillMode = .forwards
		motion.isRemovedOnCompletion = false
		layer.add(motion, forKey: "motion")
	}

	private func updateLift() {
		guard let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
		let now = CACurrentMediaTime()
		if let last = waves.last, now - last.start < ClotheslineRipple.duration {
			follow(waves, now: now)
			return
		}
		let scale = hovered || selected ? 1.035 : 1.0
		let lift = CABasicAnimation(keyPath: "transform")
		lift.fromValue = layer.presentation()?.transform ?? layer.transform
		lift.toValue = ClotheslineMotion.transform(angle: tilt * .pi / 180, scale: scale, width: bounds.width)
		lift.duration = 0.18
		lift.timingFunction = CAMediaTimingFunction(name: .easeOut)
		lift.fillMode = .forwards
		lift.isRemovedOnCompletion = false
		layer.add(lift, forKey: "motion")
	}

	func swing(degrees: CGFloat, delay: TimeInterval) {
		wantsLayer = true
		guard let layer, !hovered else { return }
		let rotation = CAKeyframeAnimation(keyPath: "transform")
		let scale = selected ? 1.035 : 1.0
		rotation.values = (0...120).map { frame -> NSValue in
			let angle = ClotheslineMotion.angle(at: Double(frame) / 30, degrees: degrees, tilt: tilt)
			return NSValue(caTransform3D: ClotheslineMotion.transform(angle: angle, scale: scale, width: bounds.width))
		}
		rotation.duration = 4
		rotation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
		rotation.fillMode = .both
		rotation.isRemovedOnCompletion = false
		layer.add(rotation, forKey: "motion")
	}

	override func draw(_ dirtyRect: NSRect) {
		var sheet = bounds.insetBy(dx: 10, dy: 10)
		sheet.size.height -= selected ? 18 : 23
		let paper = NSBezierPath(roundedRect: sheet, xRadius: 9, yRadius: 9)
		NSGraphicsContext.saveGraphicsState()
		let shadow = NSShadow()
		shadow.shadowOffset = NSSize(width: 0, height: -3)
		shadow.shadowBlurRadius = 7
		shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
		shadow.set()
		NSColor.controlBackgroundColor.setFill()
		paper.fill()
		NSGraphicsContext.restoreGraphicsState()
		(selected ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
		paper.lineWidth = selected ? 3 : 1
		paper.stroke()

		let peg = NSRect(x: bounds.midX - 6, y: bounds.maxY - 47, width: 12, height: 44)
		let shape = NSBezierPath(roundedRect: peg, xRadius: 3, yRadius: 3)
		let wood = NSColor(calibratedRed: 0.87, green: 0.59, blue: 0.31, alpha: 1)
		let tint = selected ? NSColor.controlAccentColor : wood
		NSGradient(starting: tint.highlight(withLevel: 0.45) ?? tint, ending: tint)?.draw(in: shape, angle: 0)
		NSColor.black.withAlphaComponent(0.35).setStroke()
		shape.stroke()
		let spring = NSBezierPath(ovalIn: NSRect(x: peg.midX - 3, y: peg.midY - 3, width: 6, height: 6))
		NSColor.darkGray.setFill()
		spring.fill()
		NSColor.white.setStroke()
		spring.stroke()
	}
}

enum ClotheslineMotion {
	static func angle(at time: Double, degrees: CGFloat, tilt: CGFloat) -> CGFloat {
		let phase = time * 6.6
		let wave = abs(degrees) > 5 ? cos(phase) : sin(phase)
		return (tilt + degrees * wave * exp(-1.6 * time)) * .pi / 180
	}

	static func transform(angle: CGFloat, scale: CGFloat, width: CGFloat) -> CATransform3D {
		// The collection is flipped. Keep the clip fixed 16 points below the top.
		let pivot = CGPoint(x: width / 2, y: 16)
		var matrix = CATransform3DMakeTranslation(pivot.x, pivot.y, 0)
		matrix = CATransform3DRotate(matrix, angle, 0, 0, 1)
		matrix = CATransform3DScale(matrix, scale, scale, 1)
		return CATransform3DTranslate(matrix, -pivot.x, -pivot.y, 0)
	}
}
