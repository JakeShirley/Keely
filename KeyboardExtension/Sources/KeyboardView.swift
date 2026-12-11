import KeyboardCore
import TextEngine
import UIKit

enum KeyboardViewEvent {
    case action(KeyAction, TouchOffset?)
    case text(String)
    case backspaceRepeat(wordMode: Bool)
    case deletionPreview(words: Int)
    case deletionCommit(words: Int)
    case cursor(offset: Int)
    case cursorBegan
    case cursorEnded
    case globe(UIView, UIEvent)
    case feedback(KeyFeedback.Kind)
}

protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didProduce event: KeyboardViewEvent)
}

/// One key drawn with plain CALayers (no UIView/SwiftUI per key) to keep
/// touch-to-paint latency and memory low.
final class KeyLayer: CALayer {
    let label = CATextLayer()
    let icon = CALayer()
    let hint = CATextLayer()
    private(set) var spec: KeySpec?
    private var fill: UIColor = .clear
    private var pressedFill: UIColor = .clear

    override init() {
        super.init()
        for l in [label, hint] as [CATextLayer] {
            l.alignmentMode = .center
            l.contentsScale = UIScreen.main.scale
            l.isWrapped = false
            l.truncationMode = .none
        }
        hint.alignmentMode = .right
        icon.contentsGravity = .center
        icon.contentsScale = UIScreen.main.scale
        addSublayer(label)
        addSublayer(icon)
        addSublayer(hint)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    func apply(spec: KeySpec, frame: CGRect, theme: ResolvedTheme, metrics: LayoutMetrics, shift: ShiftState, page: KeyboardPage, returnIsAction: Bool) {
        self.spec = spec
        self.frame = frame
        cornerRadius = metrics.cornerRadius
        let isAccent = spec.style == .returnKey && returnIsAction
        switch spec.style {
        case .character, .space:
            fill = theme.keyFill; pressedFill = theme.keyFillPressed
        case .function, .returnKey:
            fill = isAccent ? theme.accent : theme.functionKeyFill
            pressedFill = isAccent ? theme.accent.withAlphaComponent(0.8) : theme.functionKeyFillPressed
        }
        backgroundColor = fill.cgColor
        shadowColor = theme.keyShadow.cgColor
        shadowOpacity = theme.keyShadow == .clear ? 0 : 1
        shadowOffset = CGSize(width: 0, height: 1)
        shadowRadius = 0
        shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: metrics.cornerRadius).cgPath

        let textColor = isAccent ? theme.accentText : theme.keyText
        var text = spec.label
        if case .character = spec.action, page == .letters, spec.style == .character {
            text = shift.isUppercase ? text.uppercased() : text.lowercased()
        }
        var symbol = spec.symbol
        if spec.action == .shift {
            symbol = shift == .locked ? "capslock.fill" : (shift == .on ? "shift.fill" : "shift")
        }

        if let symbol {
            label.string = nil
            icon.isHidden = false
            let img = SymbolCache.shared.image(symbol, pointSize: metrics.functionFontSize + 4, weight: .regular, color: textColor)
            icon.contents = img?.cgImage
            icon.frame = bounds
        } else {
            icon.isHidden = true
            icon.contents = nil
            let isLetterLike = spec.style == .character && text.count <= 2
            let size = isLetterLike ? metrics.letterFontSize : metrics.functionFontSize
            let font = UIFont.systemFont(ofSize: size, weight: isLetterLike ? .regular : .medium)
            label.font = font
            label.fontSize = size
            label.foregroundColor = textColor.cgColor
            label.string = text
            let h = ceil(font.lineHeight)
            // Lowercase letters sit slightly high visually; nudge like the reference.
            let nudge: CGFloat = (isLetterLike && text == text.lowercased()) ? -1 : 0
            label.frame = CGRect(x: 0, y: (bounds.height - h) / 2 + nudge, width: bounds.width, height: h)
        }

        if let h = spec.hint {
            let f = UIFont.systemFont(ofSize: 10, weight: .regular)
            hint.font = f
            hint.fontSize = 10
            hint.foregroundColor = theme.secondaryText.cgColor
            hint.string = h
            hint.frame = CGRect(x: 0, y: 2, width: bounds.width - 4, height: ceil(f.lineHeight))
            hint.isHidden = false
        } else {
            hint.isHidden = true
        }
    }

    var isPressed = false {
        didSet {
            guard oldValue != isPressed else { return }
            backgroundColor = (isPressed ? pressedFill : fill).cgColor
        }
    }

    func setContentDimmed(_ dimmed: Bool) {
        let alpha: Float = dimmed ? 0.0 : 1
        label.opacity = alpha; icon.opacity = alpha; hint.opacity = alpha
    }
}

/// Character preview bubble and long-press alternates picker.
final class KeyPopupLayer: CALayer {
    private let bubble = CAShapeLayer()
    private var cells: [CATextLayer] = []
    private var highlight = CALayer()
    private(set) var cellFrames: [CGRect] = []

    override init() {
        super.init()
        addSublayer(bubble)
        addSublayer(highlight)
        isHidden = true
        bubble.shadowColor = UIColor.black.cgColor
        bubble.shadowOpacity = 0.25
        bubble.shadowRadius = 4
        bubble.shadowOffset = CGSize(width: 0, height: 2)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    /// Shows `texts` in cells above `keyFrame` (host coordinates), clamped to `bounds`.
    func show(texts: [String], above keyFrame: CGRect, cellWidth: CGFloat, height: CGFloat, fontSize: CGFloat,
              theme: ResolvedTheme, in hostBounds: CGRect, selected: Int?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = false
        frame = hostBounds
        let width = cellWidth * CGFloat(texts.count)
        var x = texts.count == 1 ? keyFrame.midX - width / 2 : keyFrame.minX - (cellWidth - keyFrame.width) / 2
        x = max(hostBounds.minX + 2, min(x, hostBounds.maxX - width - 2))
        // Never draw above the top edge: the platform clips it (popups use toolbar headroom).
        let y = max(hostBounds.minY, keyFrame.minY - height - 4)
        let rect = CGRect(x: x, y: y, width: width, height: height)
        bubble.path = UIBezierPath(roundedRect: rect, cornerRadius: 8).cgPath
        bubble.fillColor = theme.popupFill.cgColor

        while cells.count < texts.count {
            let c = CATextLayer()
            c.alignmentMode = .center
            c.contentsScale = UIScreen.main.scale
            addSublayer(c)
            cells.append(c)
        }
        cellFrames = []
        let font = UIFont.systemFont(ofSize: fontSize)
        for (i, cell) in cells.enumerated() {
            guard i < texts.count else { cell.isHidden = true; continue }
            cell.isHidden = false
            cell.string = texts[i]
            cell.font = font
            cell.fontSize = fontSize
            cell.foregroundColor = (selected == i ? theme.accentText : theme.keyText).cgColor
            let cellRect = CGRect(x: rect.minX + CGFloat(i) * cellWidth, y: rect.minY, width: cellWidth, height: height)
            cellFrames.append(cellRect)
            let lh = ceil(font.lineHeight)
            cell.frame = CGRect(x: cellRect.minX, y: cellRect.midY - lh / 2, width: cellWidth, height: lh)
        }
        if let selected, cellFrames.indices.contains(selected) {
            highlight.isHidden = false
            highlight.backgroundColor = theme.accent.cgColor
            highlight.cornerRadius = 6
            highlight.frame = cellFrames[selected].insetBy(dx: 2, dy: 3)
        } else {
            highlight.isHidden = true
        }
        CATransaction.commit()
    }

    func hide() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = true
        CATransaction.commit()
    }
}

/// VoiceOver element for a CALayer key. Activation types the key.
final class KeyAccessibilityElement: UIAccessibilityElement {
    var onActivate: (() -> Void)?
    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }
}

final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?
    private var axElements: [KeyAccessibilityElement] = []
    /// Layer in the root view (above the toolbar) where popups are drawn.
    weak var popupHost: CALayer? {
        didSet { popupHost?.addSublayer(popup) }
    }

    private(set) var layout = ComputedLayout.empty
    private var metrics = LayoutMetrics.standard(width: 390, device: .phone, landscape: false)
    private var theme = ResolvedTheme(.defaultDark)
    private var keyLayers: [KeyLayer] = []
    private let popup = KeyPopupLayer()

    var showsPreview = true
    var longPressDelay: TimeInterval = 0.3
    var spacebarCursor = true
    var swipeToDelete = true
    private var shift: ShiftState = .off
    private var page: KeyboardPage = .letters
    private var returnIsAction = false

    private enum Mode: Equatable {
        case tap
        case alternates(choices: [String], selected: Int)
        case cursor(anchorX: CGFloat)
        case backspaceSwipe(words: Int)
        case backspaceRepeat
    }

    private final class Tracker {
        var key: PlacedKey
        let start: CGPoint
        var location: CGPoint
        var mode: Mode = .tap
        var committed = false
        var longPress: DispatchWorkItem?
        var repeatTimer: Timer?
        var repeats = 0
        init(key: PlacedKey, start: CGPoint) { self.key = key; self.start = start; location = start }
        func cancelTimers() {
            longPress?.cancel(); longPress = nil
            repeatTimer?.invalidate(); repeatTimer = nil
        }
    }

    private var trackers: [ObjectIdentifier: Tracker] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Configuration

    func configure(layout: ComputedLayout, metrics: LayoutMetrics, theme: ResolvedTheme, shift: ShiftState, page: KeyboardPage, returnIsAction: Bool) {
        let structureChanged = layout != self.layout
        self.layout = layout
        self.metrics = metrics
        self.theme = theme
        self.shift = shift
        self.page = page
        self.returnIsAction = returnIsAction
        if structureChanged { cancelAllTouches() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while keyLayers.count < layout.keys.count {
            let l = KeyLayer()
            layer.addSublayer(l)
            keyLayers.append(l)
        }
        for (i, kl) in keyLayers.enumerated() {
            if i < layout.keys.count {
                kl.isHidden = false
                let placed = layout.keys[i]
                kl.apply(spec: placed.key, frame: placed.frame, theme: theme, metrics: metrics, shift: shift, page: page, returnIsAction: returnIsAction)
            } else {
                kl.isHidden = true
            }
        }
        CATransaction.commit()
        rebuildAccessibility()
    }

    override var accessibilityElements: [Any]? {
        get { axElements }
        set {}
    }

    private func rebuildAccessibility() {
        axElements = layout.keys.map { placed in
            let el = KeyAccessibilityElement(accessibilityContainer: self)
            let spec = placed.key
            el.accessibilityFrameInContainerSpace = placed.frame
            el.accessibilityTraits = .keyboardKey
            el.accessibilityLabel = accessibilityLabel(for: spec)
            el.accessibilityIdentifier = spec.id
            if spec.action == .shift {
                el.accessibilityValue = shift == .locked ? "caps lock" : (shift == .on ? "on" : "off")
                if shift != .off { el.accessibilityTraits.insert(.selected) }
            }
            el.onActivate = { [weak self] in self?.emit(.action(spec.action, nil)) }
            return el
        }
    }

    private func accessibilityLabel(for spec: KeySpec) -> String {
        switch spec.action {
        case .character(let c):
            return (page == .letters && shift.isUppercase) ? c.uppercased() : c
        case .shift: return "shift"
        case .backspace: return "delete"
        case .space: return "space"
        case .returnKey: return spec.label
        case .page(let p):
            switch p {
            case .letters: return "letters"
            case .numbers: return "numbers"
            case .symbols: return "more symbols"
            }
        case .globe: return "next keyboard"
        case .emoji: return "emoji"
        }
    }

    private func keyLayer(for placed: PlacedKey) -> KeyLayer? {
        guard let i = layout.keys.firstIndex(where: { $0.key.id == placed.key.id && $0.frame == placed.frame }) else { return nil }
        return keyLayers[i]
    }

    private func setPressed(_ placed: PlacedKey, _ pressed: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        keyLayer(for: placed)?.isPressed = pressed
        CATransaction.commit()
    }

    private func setDimmed(_ dimmed: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for kl in keyLayers where kl.spec?.action != .space { kl.setContentDimmed(dimmed) }
        CATransaction.commit()
    }

    func cancelAllTouches() {
        for t in trackers.values {
            t.cancelTimers()
            setPressed(t.key, false)
            if case .cursor = t.mode { setDimmed(false); emit(.cursorEnded) }
            if case .backspaceSwipe = t.mode { emit(.deletionPreview(words: 0)) }
        }
        trackers.removeAll()
        popup.hide()
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let p = touch.location(in: self)
            guard let placed = layout.key(at: p) else { continue }
            // Rollover: a new finger commits any pending character tap immediately.
            for (id, t) in trackers where t.mode == .tap && !t.committed && Self.isCharacter(t.key.key) {
                commit(t)
                t.committed = true
                finish(id)
            }
            let tracker = Tracker(key: placed, start: p)
            trackers[ObjectIdentifier(touch)] = tracker
            begin(tracker, event: event)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let t = trackers[ObjectIdentifier(touch)] else { continue }
            let p = touch.location(in: self)
            t.location = p
            move(t, to: p, event: event)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let t = trackers[id] else { continue }
            t.location = touch.location(in: self)
            end(t, event: event)
            finish(id)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let t = trackers[id] else { continue }
            if case .cursor = t.mode { setDimmed(false); emit(.cursorEnded) }
            if case .backspaceSwipe = t.mode { emit(.deletionPreview(words: 0)) }
            finish(id)
        }
    }

    private func finish(_ id: ObjectIdentifier) {
        guard let t = trackers.removeValue(forKey: id) else { return }
        t.cancelTimers()
        setPressed(t.key, false)
        if trackers.isEmpty || !trackers.values.contains(where: { $0.mode != .tap || Self.isCharacter($0.key.key) }) {
            popup.hide()
        }
    }

    private static func isCharacter(_ spec: KeySpec) -> Bool {
        if case .character = spec.action { return true }
        return false
    }

    private func begin(_ t: Tracker, event: UIEvent?) {
        let spec = t.key.key
        setPressed(t.key, true)
        switch spec.action {
        case .character:
            emit(.feedback(.character))
            showPreview(for: t)
            scheduleLongPress(t)
        case .backspace:
            emit(.feedback(.delete))
            if swipeToDelete {
                // Commit on touch up so a swipe-left deletes exactly whole words.
                t.committed = false
            } else {
                emit(.backspaceRepeat(wordMode: false))
                t.committed = true
            }
            startRepeat(t)
        case .shift:
            emit(.feedback(.modifier))
            emit(.action(.shift, nil))
            t.committed = true
        case .globe:
            emit(.feedback(.modifier))
            if let event { emit(.globe(self, event)) }
            t.committed = true
        case .space:
            emit(.feedback(.character))
        default:
            emit(.feedback(.modifier))
        }
    }

    private func move(_ t: Tracker, to p: CGPoint, event: UIEvent?) {
        let spec = t.key.key
        switch t.mode {
        case .tap:
            if spec.action == .space, spacebarCursor, abs(p.x - t.start.x) > 12 {
                t.mode = .cursor(anchorX: p.x)
                t.committed = true
                setDimmed(true)
                emit(.cursorBegan)
            } else if spec.action == .backspace, swipeToDelete, t.start.x - p.x > 12, t.repeats == 0 {
                t.cancelTimers()
                t.mode = .backspaceSwipe(words: 0)
                updateSwipe(t, p)
            } else if spec.action == .globe, let event {
                emit(.globe(self, event))
            } else if Self.isCharacter(spec), !t.committed, let next = layout.key(at: p), next.key.id != spec.id, Self.isCharacter(next.key) {
                // Sliding onto a neighbor retargets the tap, like the system keyboard.
                setPressed(t.key, false)
                t.key = next
                setPressed(next, true)
                t.cancelTimers()
                showPreview(for: t)
                scheduleLongPress(t)
            }
        case .cursor(let anchor):
            let step = max(7, layout.pitch * 0.33)
            let delta = Int((p.x - anchor) / step)
            if delta != 0 {
                emit(.cursor(offset: delta))
                t.mode = .cursor(anchorX: anchor + CGFloat(delta) * step)
            }
        case .backspaceSwipe:
            updateSwipe(t, p)
        case .alternates(let choices, let selected):
            guard let host = popupHost else { return }
            let hp = layer.convert(p, to: host)
            var best = selected
            if let first = popup.cellFrames.first, let last = popup.cellFrames.last {
                if hp.x < first.minX { best = 0 } else if hp.x > last.maxX { best = choices.count - 1 }
                else if let i = popup.cellFrames.firstIndex(where: { hp.x >= $0.minX && hp.x <= $0.maxX }) { best = i }
            }
            if best != selected {
                t.mode = .alternates(choices: choices, selected: best)
                showAlternates(t, choices: choices, selected: best)
            }
        case .backspaceRepeat:
            break
        }
    }

    private func updateSwipe(_ t: Tracker, _ p: CGPoint) {
        let distance = t.start.x - p.x
        let words = distance > 12 ? 1 + Int((distance - 12) / max(22, layout.pitch * 0.8)) : 0
        if case .backspaceSwipe(let old) = t.mode, old == words { return }
        t.mode = .backspaceSwipe(words: words)
        emit(.deletionPreview(words: words))
    }

    private func end(_ t: Tracker, event: UIEvent?) {
        switch t.mode {
        case .tap:
            if t.key.key.action == .globe, let event { emit(.globe(self, event)) }
            if !t.committed { commit(t) }
        case .alternates(let choices, let selected):
            if choices.indices.contains(selected) { emit(.text(choices[selected])) }
        case .cursor:
            setDimmed(false)
            emit(.cursorEnded)
        case .backspaceSwipe(let words):
            emit(words > 0 ? .deletionCommit(words: words) : .deletionPreview(words: 0))
        case .backspaceRepeat:
            break
        }
    }

    private func commit(_ t: Tracker) {
        let spec = t.key.key
        if Self.isCharacter(spec) {
            let o = layout.touchOffset(t.location, in: t.key)
            emit(.action(spec.action, TouchOffset(dx: o.dx, dy: o.dy)))
        } else {
            emit(.action(spec.action, nil))
        }
    }

    // MARK: Long press, repeat, popups

    private func scheduleLongPress(_ t: Tracker) {
        let spec = t.key.key
        guard !spec.alternates.isEmpty else { return }
        let work = DispatchWorkItem { [weak self, weak t] in
            guard let self, let t, t.mode == .tap, !t.committed else { return }
            var choices = spec.alternates
            if self.page == .letters, self.shift.isUppercase, spec.style == .character {
                choices = choices.map { $0.count == 1 ? $0.uppercased() : $0 }
            }
            t.mode = .alternates(choices: choices, selected: 0)
            t.committed = true
            self.showAlternates(t, choices: choices, selected: 0)
        }
        t.longPress = work
        DispatchQueue.main.asyncAfter(deadline: .now() + longPressDelay, execute: work)
    }

    private func startRepeat(_ t: Tracker) {
        t.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self, weak t] _ in
            guard let self, let t, t.mode == .tap else { return }
            t.mode = .backspaceRepeat
            if !t.committed {
                t.committed = true
                self.emit(.backspaceRepeat(wordMode: false))
            }
            t.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self, weak t] timer in
                guard let self, let t else { timer.invalidate(); return }
                t.repeats += 1
                // After ~1.5 s of holding, accelerate to whole words.
                if t.repeats > 20 {
                    if t.repeats % 3 == 0 { self.emit(.backspaceRepeat(wordMode: true)) }
                } else {
                    self.emit(.backspaceRepeat(wordMode: false))
                }
            }
        }
    }

    private func hostFrame(_ placed: PlacedKey) -> CGRect? {
        guard let host = popupHost else { return nil }
        return layer.convert(placed.frame, to: host)
    }

    private func showPreview(for t: Tracker) {
        guard showsPreview, t.key.key.showsPreview, let host = popupHost, let kf = hostFrame(t.key) else {
            popup.hide()
            return
        }
        var text = t.key.key.label
        if page == .letters { text = shift.isUppercase ? text.uppercased() : text.lowercased() }
        popup.show(texts: [text], above: kf, cellWidth: max(kf.width + 10, 44), height: metrics.keyHeight * 1.1,
                   fontSize: metrics.letterFontSize * 1.3, theme: theme, in: host.bounds, selected: nil)
    }

    private func showAlternates(_ t: Tracker, choices: [String], selected: Int) {
        guard let host = popupHost, let kf = hostFrame(t.key) else { return }
        popup.show(texts: choices, above: kf, cellWidth: max(layout.pitch, 34), height: metrics.keyHeight,
                   fontSize: metrics.letterFontSize, theme: theme, in: host.bounds, selected: selected)
    }

    private func emit(_ e: KeyboardViewEvent) {
        delegate?.keyboardView(self, didProduce: e)
    }
}
