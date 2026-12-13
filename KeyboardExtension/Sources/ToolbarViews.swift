import KeyboardCore
import UIKit

/// Tappable cell used in the toolbar, tab bar and chips.
final class StripButton: UIControl {
    let label = UILabel()
    let imageView = UIImageView()
    private let badge = UIImageView()
    var highlightColor: UIColor = .clear
    var onLongPress: (() -> Void)?
    /// VoiceOver label for icon-only buttons; text buttons use their text.
    var axLabel: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.lineBreakMode = .byTruncatingMiddle
        imageView.contentMode = .center
        badge.contentMode = .center
        for v in [label, imageView, badge] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        lp.minimumPressDuration = 0.5
        addGestureRecognizer(lp)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    override var accessibilityLabel: String? {
        get { axLabel ?? label.text }
        set { axLabel = newValue }
    }

    required init?(coder: NSCoder) { fatalError() }

    func setBadge(_ image: UIImage?) { badge.image = image }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 6, dy: 0)
        imageView.frame = bounds
        if let size = badge.image?.size {
            let content = imageView.image?.size ?? label.intrinsicContentSize
            let c = CGPoint(x: bounds.midX + content.width / 2 + 2, y: bounds.midY - content.height / 2)
            badge.frame = CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
        }
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? highlightColor : .clear }
    }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        if g.state == .began { onLongPress?() }
    }
}

protocol ToolbarViewDelegate: AnyObject {
    func toolbarDidTapSuggestion(_ index: Int)
    func toolbarDidLongPressSuggestion(_ index: Int)
    func toolbarDidTapEmojiSearch()
    func toolbarDidTapGifSearch()
}

/// The strip above the keys. Idle: one prediction plus emoji-search and
/// GIF-search shortcuts (in place of the reference keyboard's translate and
/// sticker search; its "G" button has no equivalent). While typing: three
/// suggestions with the best guess in the middle.
final class ToolbarView: UIView {

    enum State: Equatable {
        case idle(prediction: SuggestionItem?)
        case suggestions(SuggestionStrip)
        case deletion(String)
    }

    weak var delegate: ToolbarViewDelegate?
    private(set) var state: State = .idle(prediction: nil)
    private var theme = ResolvedTheme(.defaultDark)
    private var fontSize: CGFloat = 18

    private var cells: [StripButton] = (0 ..< 3).map { _ in StripButton() }
    private var dividers: [UIView] = (0 ..< 3).map { _ in UIView() }
    private let messageLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (i, c) in cells.enumerated() {
            c.tag = i
            c.addTarget(self, action: #selector(cellTapped(_:)), for: .touchUpInside)
            c.onLongPress = { [weak self] in self?.cellLongPressed(i) }
            addSubview(c)
        }
        dividers.forEach { addSubview($0) }
        messageLabel.textAlignment = .center
        messageLabel.adjustsFontSizeToFitWidth = true
        messageLabel.minimumScaleFactor = 0.6
        addSubview(messageLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(theme: ResolvedTheme, fontSize: CGFloat) {
        self.theme = theme
        self.fontSize = fontSize
        backgroundColor = theme.toolbarBackground
        dividers.forEach { $0.backgroundColor = theme.isDark ? theme.keyFill.withAlphaComponent(0.6) : theme.divider }
        render()
    }

    func setState(_ s: State) {
        guard s != state else { return }
        state = s
        render()
    }

    private func render() {
        messageLabel.isHidden = true
        for c in cells {
            c.isHidden = true
            c.axLabel = nil
            c.label.text = nil
            c.imageView.image = nil
            c.setBadge(nil)
            c.highlightColor = theme.functionKeyFill.withAlphaComponent(0.6)
        }
        dividers.forEach { $0.isHidden = true }

        switch state {
        case .idle(let prediction):
            show(cell: 0, text: prediction?.displayText, bold: false)
            // Shortcut icons are muted like the reference toolbar.
            show(cell: 1, symbol: "face.smiling", badge: "magnifyingglass", tint: theme.secondaryText)
            show(cell: 2, text: "GIF", bold: true, badge: "magnifyingglass", tint: theme.secondaryText)
            cells[1].axLabel = "Search emoji"
            cells[2].axLabel = "Search GIFs"
            cells[2].label.font = .systemFont(ofSize: 15, weight: .heavy)
            dividers[0].isHidden = false
            dividers[1].isHidden = false
        case .suggestions(let strip):
            for i in 0 ..< 3 {
                let item = strip.slots[i]
                show(cell: i, text: item?.displayText, bold: item?.kind == .autocorrection)
            }
            dividers[0].isHidden = false
            dividers[1].isHidden = false
        case .deletion(let text):
            messageLabel.isHidden = false
            let attr = NSMutableAttributedString(string: "Delete ", attributes: [.foregroundColor: theme.secondaryText, .font: UIFont.systemFont(ofSize: fontSize - 2)])
            attr.append(NSAttributedString(string: "\u{201C}\(text)\u{201D}", attributes: [
                .foregroundColor: UIColor.systemRed, .font: UIFont.systemFont(ofSize: fontSize, weight: .medium), .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            ]))
            messageLabel.attributedText = attr
        }
        setNeedsLayout()
    }

    private func show(cell i: Int, text: String? = nil, bold: Bool = false, symbol: String? = nil, badge: String? = nil, tint: UIColor? = nil) {
        let c = cells[i]
        let color = tint ?? theme.keyText
        c.isHidden = false
        c.label.text = text
        c.label.textColor = color
        c.label.font = .systemFont(ofSize: fontSize, weight: bold ? .semibold : .regular)
        if let symbol { c.imageView.image = SymbolCache.shared.image(symbol, pointSize: 20, color: color) }
        if let badge { c.setBadge(SymbolCache.shared.image(badge, pointSize: 10, weight: .bold, color: color)) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        let x0: CGFloat = 4
        let w = (bounds.width - 2 * x0) / CGFloat(cells.count)
        for i in 0 ..< cells.count {
            cells[i].frame = CGRect(x: x0 + CGFloat(i) * w, y: 0, width: w, height: h)
        }
        for (i, d) in dividers.enumerated() {
            d.frame = CGRect(x: x0 + CGFloat(i + 1) * w, y: h * 0.3, width: 1, height: h * 0.4)
        }
        messageLabel.frame = CGRect(x: 12, y: 0, width: bounds.width - 24, height: h)
    }

    @objc private func cellTapped(_ sender: StripButton) {
        let i = sender.tag
        switch state {
        case .idle:
            switch i {
            case 0: delegate?.toolbarDidTapSuggestion(1)
            case 1: delegate?.toolbarDidTapEmojiSearch()
            default: delegate?.toolbarDidTapGifSearch()
            }
        case .suggestions: delegate?.toolbarDidTapSuggestion(i)
        case .deletion: break
        }
    }

    private func cellLongPressed(_ i: Int) {
        switch state {
        case .suggestions: delegate?.toolbarDidLongPressSuggestion(i)
        case .idle: if i == 0 { delegate?.toolbarDidLongPressSuggestion(1) }
        default: break
        }
    }
}

/// Rounded search field used at the top of the emoji/GIF panels and in search mode.
final class SearchFieldView: UIControl {
    let textLabel = UILabel()
    let attributionLabel = UILabel()
    private let icon = UIImageView()
    private let caret = UIView()
    var placeholder = "" { didSet { refresh() } }
    var text = "" { didSet { refresh() } }
    var isEditing = false { didSet { refresh() } }
    var showsIcon = true { didSet { icon.isHidden = !showsIcon; setNeedsLayout() } }
    /// Shows an ⓧ while there's text; tapping it calls `onClear`.
    var showsClear = false { didSet { refresh() } }
    var onClear: (() -> Void)?
    private let clearButton = StripButton()
    private var theme = ResolvedTheme(.defaultDark)

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 8
        icon.contentMode = .center
        for v in [icon, textLabel, attributionLabel, caret] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }
        attributionLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        attributionLabel.textAlignment = .right
        clearButton.axLabel = "Clear search"
        clearButton.isHidden = true
        clearButton.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)
        addSubview(clearButton)
    }

    @objc private func clearTapped() { onClear?() }

    required init?(coder: NSCoder) { fatalError() }

    func apply(theme: ResolvedTheme) {
        self.theme = theme
        backgroundColor = theme.searchFieldFill
        icon.image = SymbolCache.shared.image("magnifyingglass", pointSize: 16, weight: .medium, color: theme.placeholderText)
        caret.backgroundColor = theme.accent
        attributionLabel.textColor = theme.placeholderText
        clearButton.imageView.image = SymbolCache.shared.image("xmark.circle.fill", pointSize: 17, weight: .regular, color: theme.secondaryText)
        refresh()
    }

    private func refresh() {
        if text.isEmpty {
            textLabel.text = placeholder
            textLabel.textColor = theme.placeholderText
        } else {
            textLabel.text = text
            textLabel.textColor = theme.keyText
        }
        textLabel.font = .systemFont(ofSize: 17)
        caret.isHidden = !isEditing
        clearButton.isHidden = !showsClear || text.isEmpty
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = CGRect(x: 8, y: 0, width: 24, height: bounds.height)
        let clearWidth: CGFloat = clearButton.isHidden ? 0 : 40
        clearButton.frame = CGRect(x: bounds.width - 40, y: 0, width: 40, height: bounds.height)
        let attrWidth: CGFloat = attributionLabel.text?.isEmpty == false ? 110 : 0
        let textX: CGFloat = showsIcon ? 38 : 8
        textLabel.frame = CGRect(x: textX, y: 0, width: bounds.width - textX - 8 - attrWidth - clearWidth, height: bounds.height)
        attributionLabel.frame = CGRect(x: bounds.width - attrWidth - 10 - clearWidth, y: 0, width: attrWidth, height: bounds.height)
        let textWidth = text.isEmpty ? 0 : min(textLabel.intrinsicContentSize.width, textLabel.bounds.width)
        caret.frame = CGRect(x: textLabel.frame.minX + textWidth + 1, y: bounds.height * 0.22, width: 2, height: bounds.height * 0.56)
    }
}

protocol PanelTabBarDelegate: AnyObject {
    func tabBarDidSelect(_ tab: PanelTabBar.Tab)
    func tabBarBackspace()
}

/// Bottom bar of the emoji/GIF/emoticon panels: ABC · 😊 · GIF · :-) · ⌫.
/// (The reference's sticker tab is out of scope for v1.)
final class PanelTabBar: UIView {
    enum Tab: CaseIterable { case abc, emoji, gif, emoticons }

    weak var delegate: PanelTabBarDelegate?
    var selected: Tab = .emoji { didSet { render() } }
    private var theme = ResolvedTheme(.defaultDark)
    private let abc = StripButton()
    private let emoji = StripButton()
    private let gif = StripButton()
    private let emoticons = StripButton()
    private let backspace = StripButton()
    private let underline = UIView()
    private var repeatTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        for b in [abc, emoji, gif, emoticons, backspace] { addSubview(b) }
        addSubview(underline)
        abc.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
        emoji.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
        gif.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
        emoticons.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
        abc.axLabel = "Letters"; emoji.axLabel = "Emoji tab"; gif.axLabel = "GIFs tab"; emoticons.axLabel = "Emoticons tab"; backspace.axLabel = "Delete"
        backspace.addTarget(self, action: #selector(backspaceDown), for: .touchDown)
        backspace.addTarget(self, action: #selector(backspaceUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(theme: ResolvedTheme) {
        self.theme = theme
        render()
    }

    private func render() {
        let normal = theme.keyText
        abc.label.text = "ABC"
        abc.label.font = .systemFont(ofSize: 18, weight: .medium)
        abc.label.textColor = normal
        emoji.imageView.image = SymbolCache.shared.image("face.smiling", pointSize: 22, color: selected == .emoji ? theme.accent : normal)
        gif.label.text = "GIF"
        gif.label.font = .systemFont(ofSize: 16, weight: .heavy)
        gif.label.textColor = selected == .gif ? theme.accent : normal
        emoticons.label.text = ":-)"
        emoticons.label.font = .systemFont(ofSize: 19, weight: .bold)
        emoticons.label.textColor = selected == .emoticons ? theme.accent : normal
        backspace.imageView.image = SymbolCache.shared.image("delete.left", pointSize: 20, color: normal)
        underline.backgroundColor = theme.accent
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        let w = bounds.width
        let slot = min(64, w / 8)
        abc.frame = CGRect(x: 8, y: 0, width: 72, height: h)
        backspace.frame = CGRect(x: w - 72, y: 0, width: 64, height: h)
        let centerStart = w / 2 - slot * 1.5
        emoji.frame = CGRect(x: centerStart, y: 0, width: slot, height: h)
        gif.frame = CGRect(x: centerStart + slot, y: 0, width: slot, height: h)
        emoticons.frame = CGRect(x: centerStart + 2 * slot, y: 0, width: slot, height: h)
        let sel: UIView = selected == .gif ? gif : (selected == .emoticons ? emoticons : emoji)
        underline.isHidden = selected == .abc
        underline.frame = CGRect(x: sel.frame.midX - 16, y: h - 6, width: 32, height: 3)
    }

    @objc private func tap(_ sender: StripButton) {
        let tab: Tab = sender === abc ? .abc : sender === gif ? .gif : sender === emoticons ? .emoticons : .emoji
        delegate?.tabBarDidSelect(tab)
    }

    @objc private func backspaceDown() {
        delegate?.tabBarBackspace()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.delegate?.tabBarBackspace()
            }
        }
    }

    @objc private func backspaceUp() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}
