import EmojiKit
import GifKit
import KeyboardCore
import os
import TextEngine
import Theming
import UIKit
import UniformTypeIdentifiers

/// Passes touches through; hosts key popups above the toolbar and keys.
final class OverlayView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

/// Search mode header, laid out like the reference keyboard's emoji search
/// (top to bottom): a rounded card holding a horizontally
/// scrolling 3-row results grid, a divider and the search row (← · query · ⓧ),
/// then the keys. GIF search shows only the card's search row. Results are
/// never empty (recents/popular before typing), so there's no blank band.
final class SearchHeaderView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    enum Style: Equatable {
        case emoji(rows: Int)
        case gif
    }

    static let rowHeight: CGFloat = 40
    static let searchRowHeight: CGFloat = 40
    static let cardInset: CGFloat = 8
    static let keysGap: CGFloat = 6
    static let topGap: CGFloat = 6

    static func height(for style: Style) -> CGFloat {
        switch style {
        case .emoji(let rows):
            return topGap + CGFloat(rows) * rowHeight + 1 + searchRowHeight + keysGap
        case .gif:
            return topGap + searchRowHeight + keysGap
        }
    }

    let field = SearchFieldView()
    let back = StripButton()
    let clear = StripButton()
    var onPick: ((String) -> Void)?
    var onClear: (() -> Void)?
    var style: Style = .emoji(rows: 3) { didSet { setNeedsLayout() } }

    private let card = UIView()
    private let divider = UIView()
    private let flow = UICollectionViewFlowLayout()
    private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: flow)
    private var results: [String] = []
    private var theme = ResolvedTheme(.defaultDark)

    override init(frame: CGRect) {
        super.init(frame: frame)
        card.layer.cornerRadius = 8
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.18
        card.layer.shadowRadius = 2
        card.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(card)
        flow.scrollDirection = .horizontal
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        flow.itemSize = CGSize(width: 33, height: Self.rowHeight)
        flow.sectionInset = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.accessibilityIdentifier = "emojiSearchResults"
        // iOS 26 scroll views fade content near their edges; inside this small
        // card that washes out the first results.
        for effect in [grid.topEdgeEffect, grid.leftEdgeEffect, grid.bottomEdgeEffect, grid.rightEdgeEffect] { effect.isHidden = true }
        grid.register(TextCell.self, forCellWithReuseIdentifier: TextCell.id)
        grid.dataSource = self
        grid.delegate = self
        card.addSubview(grid)
        card.addSubview(divider)
        back.axLabel = "Back"
        clear.axLabel = "Clear search"
        clear.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)
        for v in [back, field, clear] as [UIView] { card.addSubview(v) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(theme: ResolvedTheme) {
        self.theme = theme
        field.apply(theme: theme)
        field.backgroundColor = .clear
        field.showsIcon = false
        card.backgroundColor = theme.searchFieldFill
        divider.backgroundColor = theme.isDark ? theme.functionKeyFill : theme.divider
        back.imageView.image = SymbolCache.shared.image("arrow.left", pointSize: 18, weight: .regular, color: theme.secondaryText)
        clear.imageView.image = SymbolCache.shared.image("xmark.circle.fill", pointSize: 17, weight: .regular, color: theme.secondaryText)
        grid.reloadData()
    }

    func setResults(_ values: [String]) {
        results = values
        grid.reloadData()
        grid.setContentOffset(.zero, animated: false)
    }

    func setQuery(_ text: String) {
        field.text = text
        clear.isHidden = text.isEmpty
    }

    @objc private func clearTapped() { onClear?() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let inset = Self.cardInset
        let top = Self.topGap
        let rows: Int
        switch style {
        case .emoji(let r): rows = r
        case .gif: rows = 0
        }
        let gridH = CGFloat(rows) * Self.rowHeight
        let cardH = gridH + (rows > 0 ? 1 : 0) + Self.searchRowHeight
        card.frame = CGRect(x: inset, y: top, width: w - 2 * inset, height: cardH)
        card.layer.shadowPath = UIBezierPath(roundedRect: card.bounds, cornerRadius: 8).cgPath
        grid.isHidden = rows == 0
        divider.isHidden = rows == 0
        grid.frame = CGRect(x: 0, y: 0, width: card.bounds.width, height: gridH)
        divider.frame = CGRect(x: 0, y: gridH, width: card.bounds.width, height: 1)
        let rowY = cardH - Self.searchRowHeight
        back.frame = CGRect(x: 0, y: rowY, width: 40, height: Self.searchRowHeight)
        clear.frame = CGRect(x: card.bounds.width - 40, y: rowY, width: 40, height: Self.searchRowHeight)
        field.frame = CGRect(x: 30, y: rowY, width: card.bounds.width - 70, height: Self.searchRowHeight)
    }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { results.count }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: TextCell.id, for: ip) as! TextCell
        cell.label.text = results[ip.item]
        cell.label.font = .systemFont(ofSize: 25)
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = results[ip.item]
        cell.accessibilityTraits = .button
        return cell
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        onPick?(results[ip.item])
    }
}

final class KeyboardViewController: UIInputViewController {
    enum Mode: Equatable { case keyboard, emoji, gif, emoticons, emojiSearch, gifSearch }

    private let log = Logger(subsystem: "keyboard", category: "lifecycle")

    // Views
    /// Background for painted (color/photo) themes: a rounded card that
    /// nests inside iOS 26+'s rounded Liquid Glass keyboard panel instead of
    /// a hard rectangle. Hidden for system-matching themes.
    private let backgroundCard = UIView()
    private let backgroundImageView = UIImageView()
    private let backgroundDim = UIView()
    static let cardCornerRadius: CGFloat = 20
    private let toolbar = ToolbarView()
    private let keyboardView = KeyboardView()
    private let searchHeader = SearchHeaderView()
    private let tabBar = PanelTabBar()
    private let overlay = OverlayView()
    private let toast = UILabel()
    private var emojiPanel: EmojiPanelView?
    private var gifPanel: GifPanelView?
    private var emoticonPanel: EmoticonPanelView?
    private var heightConstraint: NSLayoutConstraint?
    /// Whether the dictionary has finished loading (exposed for tests).
    var isEngineReady: Bool { controller?.engine != nil }
    /// Height requested from the system (exposed for tests).
    var requestedHeight: CGFloat { heightConstraint?.constant ?? 0 }
    private let content = UIView()

    // State
    private var controller: InputController!
    private let language = LanguageRegistry.pack(for: "en_US")
    private var settingsStore: SettingsStore?
    private var themeStore: ThemeStore?
    private var settings = KeyboardSettings()
    private var theme = ResolvedTheme(.defaultDark)
    private var metrics = LayoutMetrics.standard(width: 390, device: .phone, landscape: false)
    private var computed = ComputedLayout.empty
    private var lastRenderSignature: RenderSignature?
    private var mode: Mode = .keyboard
    /// Shared by emoji and GIF search so switching tabs keeps the text.
    private var searchQuery = ""
    private var panelQuery: String { searchQuery.trimmingCharacters(in: .whitespaces) }
    private let feedback = KeyFeedback()
    private var emojiStore: EmojiStore?
    private let localDefaults = UserDefaults.standard
    private lazy var emojiRecents = EmojiRecents(defaults: localDefaults)
    private lazy var gifProvider: GifProvider = GifProviderFactory.make()
    private lazy var gifCache = GifDataCache()
    private lazy var gifRecents = GifRecents(defaults: localDefaults)

    private struct RenderSignature: Equatable {
        var context: LayoutContext
        var width: CGFloat
        var themeID: String
        var dark: Bool
        var mode: Mode
    }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        let appGroup = AppIdentity.appGroup
        settingsStore = SettingsStore(appGroup: appGroup)
        if let defaults = settingsStore?.defaults {
            themeStore = ThemeStore(defaults: defaults, sharedContainer: AppIdentity.sharedContainerURL)
        }
        settings = settingsStore?.load() ?? KeyboardSettings()

        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let personal = PersonalDictionary(fileURL: support?.appendingPathComponent("personal-dictionary.json"))
        applyDictionaryClearRequest(personal)
        controller = InputController(document: ProxyDocument(controller: self), settings: settings, personal: personal)
        controller.onChange = { [weak self] in self?.render() }
        controller.emojiForWord = { [weak self] word in self?.emojiStore?.suggestion(for: word) }

        buildViews()
        applyFeedbackSettings()
        loadEngineInBackground()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Settings and themes may have changed in the app while we were hidden.
        reloadSettingsAndTheme()
        controller.needsGlobe = needsInputModeSwitchKey
        controller.textDidChange()
        feedback.prepare()
        log.debug("appear footprint=\(MemoryProbe.formatted(MemoryProbe.physicalFootprint()), privacy: .public)")
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        controller.personal.save()
        keyboardView.cancelAllTouches()
        setMode(.keyboard)
        releasePanels()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        gifCache.removeAll()
        SymbolCache.shared.removeAll()
        if mode == .keyboard { releasePanels() }
    }

    deinit {
        controller?.personal.save()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        controller.needsGlobe = needsInputModeSwitchKey
        render()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        log.debug("layout bounds=\(NSCoder.string(for: self.view.bounds), privacy: .public) target=\(self.heightConstraint?.constant ?? 0, privacy: .public) safe=\(NSCoder.string(for: self.view.safeAreaInsets), privacy: .public)")
    }

    override func textWillChange(_ textInput: UITextInput?) {}

    override func textDidChange(_ textInput: UITextInput?) {
        reloadThemeIfAppearanceChanged()
        controller.textDidChange()
    }

    // MARK: Setup

    private func buildViews() {
        guard let host = view else { return }
        host.backgroundColor = .clear
        // All content lives in an Auto Layout container pinned to the input
        // view; its height constraint is what the system uses to size the keyboard.
        let root = content
        root.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            root.topAnchor.constraint(equalTo: host.topAnchor),
            root.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        backgroundImageView.contentMode = .scaleAspectFill
        backgroundCard.clipsToBounds = true
        backgroundCard.layer.cornerRadius = Self.cardCornerRadius
        backgroundCard.layer.cornerCurve = .continuous
        backgroundCard.isUserInteractionEnabled = false
        backgroundCard.addSubview(backgroundImageView)
        backgroundCard.addSubview(backgroundDim)
        root.addSubview(backgroundCard)
        root.addSubview(toolbar)
        root.addSubview(keyboardView)
        root.addSubview(searchHeader)
        root.addSubview(tabBar)
        root.addSubview(overlay)
        root.addSubview(toast)
        toolbar.delegate = self
        keyboardView.delegate = self
        keyboardView.popupHost = overlay.layer
        tabBar.delegate = self
        searchHeader.isHidden = true
        tabBar.isHidden = true
        searchHeader.back.addTarget(self, action: #selector(exitSearch), for: .touchUpInside)
        searchHeader.onPick = { [weak self] emoji in self?.insertEmoji(emoji) }
        searchHeader.onClear = { [weak self] in
            guard let self else { return }
            self.searchQuery = ""
            self.searchHeader.setQuery("")
            self.updateSearchResults()
        }
        toast.textAlignment = .center
        toast.font = .systemFont(ofSize: 14, weight: .medium)
        toast.layer.cornerRadius = 14
        toast.clipsToBounds = true
        toast.alpha = 0
        toast.numberOfLines = 2

        reloadSettingsAndTheme()
        installHeightConstraint()
    }

    private func installHeightConstraint() {
        guard heightConstraint == nil else { return }
        let h = content.heightAnchor.constraint(equalToConstant: 275)
        h.priority = UILayoutPriority(999)
        h.isActive = true
        heightConstraint = h
        lastRenderSignature = nil
        render()
    }

    private func loadEngineInBackground() {
        guard let resources = language.lexiconResources else { return }
        let store = LexiconStore(localeIdentifier: language.identifier, resources: resources)
        let geometry = language.layout.geometry
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let lexicon = try? store.load()
            let blocklist = store.loadBlocklist()
            let emoji = EmojiStore.bundled()
            DispatchQueue.main.async {
                guard let self else { return }
                self.emojiStore = emoji
                if let lexicon {
                    let engine = SuggestionEngine(lexicon: lexicon, personal: self.controller.personal, blocklist: blocklist, geometry: geometry)
                    engine.nearbyPlaces = self.nearbyPlaces()
                    self.controller.engine = engine
                }
                self.log.debug("engine ready footprint=\(MemoryProbe.formatted(MemoryProbe.physicalFootprint()), privacy: .public)")
            }
        }
    }

    private func applyDictionaryClearRequest(_ personal: PersonalDictionary) {
        guard let store = settingsStore else { return }
        let key = "appliedClearDictionaryGeneration"
        let requested = store.clearDictionaryGeneration
        if localDefaults.integer(forKey: key) != requested {
            personal.clear()
            emojiRecents.clear()
            gifRecents.clear()
            localDefaults.set(requested, forKey: key)
        }
    }

    private func applyFeedbackSettings() {
        feedback.soundEnabled = settings.keySound
        feedback.hapticsEnabled = settings.haptics
        keyboardView.showsPreview = settings.characterPreview
        keyboardView.longPressDelay = settings.longPressDelay
        keyboardView.spacebarCursor = settings.spacebarCursor
        keyboardView.swipeToDelete = settings.swipeToDelete
    }

    private var isDarkAppearance: Bool {
        switch textDocumentProxy.keyboardAppearance ?? .default {
        case .dark: return true
        case .light: return false
        default: return traitCollection.userInterfaceStyle == .dark
        }
    }

    private var resolvedForDark: Bool?

    private func reloadSettingsAndTheme() {
        settings = settingsStore?.load() ?? KeyboardSettings()
        controller.settings = settings
        controller.engine?.nearbyPlaces = nearbyPlaces()
        applyFeedbackSettings()
        applyTheme()
    }

    private func nearbyPlaces() -> NearbyPlaces {
        guard settings.nearbyPlaceNames else { return .empty }
        return settingsStore?.nearbyPlaces ?? .empty
    }

    private func reloadThemeIfAppearanceChanged() {
        if resolvedForDark != isDarkAppearance { applyTheme() }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        reloadThemeIfAppearanceChanged()
    }

    private func applyTheme() {
        let dark = isDarkAppearance
        resolvedForDark = dark
        let t = themeStore?.resolve(isDarkAppearance: dark) ?? (dark ? .defaultDark : .defaultLight)
        var image: UIImage?
        if let url = themeStore?.imageURL(for: t) { image = UIImage(contentsOfFile: url.path) }
        theme = ResolvedTheme(t, image: image)

        // Themes that match the system panel draw no background at all, so
        // the keys sit directly on Apple's rounded panel and every corner,
        // margin and the globe/dictation row below match it exactly.
        let systemBackground = t.prefersSystemBackground(isDarkAppearance: dark) && image == nil
        view.backgroundColor = .clear
        // iOS doesn't deliver touches on fully transparent pixels of a keyboard
        // extension; they fall through to the app behind it. An invisible 1%
        // fill keeps taps in the gaps between keys (and every other spot)
        // inside the keyboard.
        content.backgroundColor = UIColor.black.withAlphaComponent(0.01)
        backgroundCard.isHidden = systemBackground
        backgroundCard.backgroundColor = theme.background
        backgroundImageView.image = image
        backgroundImageView.isHidden = image == nil
        backgroundDim.backgroundColor = UIColor.black.withAlphaComponent(image == nil ? 0 : t.imageDim)
        toolbar.apply(theme: theme, fontSize: 18)
        tabBar.apply(theme: theme)
        searchHeader.apply(theme: theme)
        toast.backgroundColor = theme.popupFill
        toast.textColor = theme.keyText
        emojiPanel?.apply(theme: theme)
        gifPanel?.apply(theme: theme)
        emoticonPanel?.apply(theme: theme)
        lastRenderSignature = nil
        render()
    }

    // MARK: Rendering

    private var isSearchMode: Bool { mode == .emojiSearch || mode == .gifSearch }
    private var isPanelMode: Bool { mode == .emoji || mode == .gif || mode == .emoticons }

    private func currentMetrics(width: CGFloat) -> LayoutMetrics {
        let isPad = traitCollection.userInterfaceIdiom == .pad
        let screen = view.window?.windowScene?.screen.bounds ?? UIScreen.main.bounds
        let landscape = screen.width > screen.height
        return LayoutMetrics.standard(width: width, device: isPad ? .pad : .phone, landscape: landscape)
    }

    private func render() {
        guard let controller, view.bounds.width > 0 else { return }
        let width = view.bounds.width
        metrics = currentMetrics(width: width)

        var ctx = controller.layoutContext
        ctx.needsGlobe = needsInputModeSwitchKey
        if isSearchMode { ctx.returnKey = .search; ctx.inputType = .default; ctx.shift = .off }
        let signature = RenderSignature(context: ctx, width: width, themeID: theme.theme.id, dark: theme.isDark, mode: mode)
        if signature != lastRenderSignature {
            lastRenderSignature = signature
            let rows = language.layout.rows(for: ctx)
            computed = LayoutEngine.layout(rows: rows, width: width, metrics: metrics)
            keyboardView.configure(layout: computed, metrics: metrics, theme: theme, shift: ctx.shift, page: ctx.page,
                                   returnIsAction: ctx.returnKey.isAction)
            layoutForMode(rowCount: rows.count)
        }
        updateToolbar()
    }

    private func layoutForMode(rowCount: Int) {
        let width = view.bounds.width
        let keysHeight = computed.size.height
        let baseRows = settings.numberRow ? 5 : 4
        let panelHeight = metrics.totalHeight(rows: baseRows)
        let tabH: CGFloat = 44
        var total: CGFloat
        switch mode {
        case .keyboard:
            total = metrics.toolbarHeight + keysHeight
            toolbar.frame = CGRect(x: 0, y: 0, width: width, height: metrics.toolbarHeight)
            keyboardView.frame = CGRect(x: 0, y: metrics.toolbarHeight, width: width, height: keysHeight)
        case .emojiSearch, .gifSearch:
            // Phones in landscape have little height: one results row.
            let compact = traitCollection.verticalSizeClass == .compact
            let style: SearchHeaderView.Style = mode == .gifSearch ? .gif : .emoji(rows: compact ? 1 : 3)
            let headerH = SearchHeaderView.height(for: style)
            total = headerH + keysHeight
            searchHeader.style = style
            searchHeader.frame = CGRect(x: 0, y: 0, width: width, height: headerH)
            keyboardView.frame = CGRect(x: 0, y: headerH, width: width, height: keysHeight)
        case .emoji, .gif, .emoticons:
            total = panelHeight
            let panelFrame = CGRect(x: 0, y: 0, width: width, height: total - tabH)
            emojiPanel?.frame = panelFrame
            gifPanel?.frame = panelFrame
            emoticonPanel?.frame = panelFrame
            tabBar.frame = CGRect(x: 0, y: total - tabH, width: width, height: tabH)
        }
        toolbar.isHidden = mode != .keyboard
        keyboardView.isHidden = isPanelMode
        searchHeader.isHidden = !isSearchMode
        tabBar.isHidden = !isPanelMode
        emojiPanel?.isHidden = mode != .emoji
        gifPanel?.isHidden = mode != .gif
        emoticonPanel?.isHidden = mode != .emoticons
        heightConstraint?.constant = ceil(total)
        let bounds = CGRect(x: 0, y: 0, width: width, height: ceil(total))
        backgroundCard.frame = bounds
        backgroundImageView.frame = backgroundCard.bounds
        backgroundDim.frame = backgroundCard.bounds
        overlay.frame = bounds
        toast.frame = CGRect(x: 24, y: 8, width: width - 48, height: 44)
    }

    private func updateToolbar() {
        guard mode == .keyboard else { return }
        let strip = controller.strip
        if let preview = controller.deletionPreview {
            toolbar.setState(.deletion(preview))
        } else if strip.isEmpty || strip.isPrediction {
            toolbar.setState(.idle(prediction: strip.slots[1]))
        } else {
            toolbar.setState(.suggestions(strip))
        }
    }

    // MARK: Modes & panels

    private func setMode(_ m: Mode) {
        guard m != mode else { return }
        if m == .emoji || m == .emojiSearch, emojiStore == nil { emojiStore = EmojiStore.bundled() }
        let from = mode
        mode = m
        switch m {
        case .emoji:
            if emojiPanel == nil, let store = emojiStore {
                let p = EmojiPanelView(store: store, recents: emojiRecents)
                p.delegate = self
                p.apply(theme: theme)
                content.insertSubview(p, belowSubview: tabBar)
                emojiPanel = p
            } else {
                emojiPanel?.reload()
            }
            emojiPanel?.setQuery(panelQuery)
            tabBar.selected = .emoji
        case .gif:
            if let p = gifPanel {
                // Re-run a query just typed in GIF search even if unchanged.
                p.setQuery(panelQuery, force: from == .gifSearch && !panelQuery.isEmpty)
            } else {
                let p = GifPanelView(provider: gifProvider, cache: gifCache, recents: gifRecents, hasFullAccess: hasFullAccess)
                p.delegate = self
                p.apply(theme: theme)
                content.insertSubview(p, belowSubview: tabBar)
                gifPanel = p
                p.start(query: panelQuery)
            }
            tabBar.selected = .gif
        case .emoticons:
            if emoticonPanel == nil {
                let p = EmoticonPanelView()
                p.delegate = self
                p.apply(theme: theme)
                content.insertSubview(p, belowSubview: tabBar)
                emoticonPanel = p
            }
            tabBar.selected = .emoticons
        case .emojiSearch, .gifSearch:
            searchHeader.field.placeholder = m == .emojiSearch ? "Search emoji" : "Search GIFs"
            searchHeader.setQuery(searchQuery)
            searchHeader.field.isEditing = true
            updateSearchResults()
            controller.setPage(.letters)
        case .keyboard:
            // The query is shared across the emoji and GIF tabs, but leaving
            // the panels starts the next search fresh.
            searchQuery = ""
        }
        lastRenderSignature = nil
        render()
    }

    private func releasePanels() {
        emojiPanel?.removeFromSuperview(); emojiPanel = nil
        gifPanel?.removeFromSuperview(); gifPanel = nil
        emoticonPanel?.removeFromSuperview(); emoticonPanel = nil
    }

    @objc private func exitSearch() {
        setMode(mode == .gifSearch ? .gif : .emoji)
    }

    private func insertEmoji(_ emoji: String) {
        emojiRecents.record(emoji)
        controller.insertText(emoji)
        feedback.play(.character)
    }

    private func showToast(_ text: String) {
        toast.text = text
        content.bringSubviewToFront(toast)
        UIView.animate(withDuration: 0.15) { self.toast.alpha = 1 }
        UIView.animate(withDuration: 0.3, delay: 2.0, options: []) { self.toast.alpha = 0 }
    }

    // MARK: Search mode typing

    private func handleSearch(_ action: KeyAction) {
        switch action {
        case .character(let s): searchQuery += s
        case .space: searchQuery += " "
        case .backspace: if !searchQuery.isEmpty { searchQuery.removeLast() }
        case .returnKey:
            setMode(mode == .gifSearch ? .gif : .emoji)
            return
        case .page(let p): controller.setPage(p); return
        case .shift, .globe: return
        case .emoji: setMode(.emoji); return
        }
        searchHeader.setQuery(searchQuery)
        updateSearchResults()
    }

    /// Emoji search results. Before typing: recents, topped up with popular
    /// smileys. While typing: matches, each tone-capable emoji followed by its
    /// other skin tones (like the reference keyboard).
    private func updateSearchResults() {
        guard mode == .emojiSearch, let store = emojiStore else { return }
        let query = panelQuery
        var out: [String] = []
        if query.isEmpty {
            out = emojiRecents.recents
            for e in store.emojis(in: .smileys) where out.count < 36 && !out.contains(e.value) { out.append(e.value) }
        } else {
            for e in store.search(query, limit: 40) {
                guard e.supportsSkinTones else { out.append(e.value); continue }
                let preferred = emojiRecents.tone(for: e.value)
                out.append(preferred.apply(to: e.value))
                for tone in SkinTone.allCases where tone != preferred { out.append(tone.apply(to: e.value)) }
                if out.count >= 120 { break }
            }
        }
        searchHeader.setResults(out)
    }
}

// MARK: - Key events

extension KeyboardViewController: KeyboardViewDelegate {
    func keyboardView(_ view: KeyboardView, didProduce event: KeyboardViewEvent) {
        switch event {
        case .action(let action, let touch):
            if isSearchMode {
                handleSearch(action)
            } else if action == .emoji {
                setMode(.emoji)
            } else if action == .globe {
                advanceToNextInputMode() // VoiceOver activation path; touches use handleInputModeList
            } else {
                controller.handle(action, touch: touch)
            }
        case .text(let s):
            if isSearchMode { handleSearch(.character(s)) } else { controller.insertCharacter(s) }
        case .backspaceRepeat(let wordMode):
            if isSearchMode { handleSearch(.backspace) }
            else if wordMode { controller.deleteWordBackward() } else { controller.backspace() }
        case .deletionPreview(let words):
            if words > 0 { controller.previewDeletion(words: words) } else { controller.cancelDeletionPreview() }
        case .deletionCommit(let words):
            controller.deleteWords(words)
        case .cursorBegan:
            break
        case .cursor(let offset):
            controller.moveCursor(by: offset)
            feedback.play(.modifier)
        case .cursorEnded:
            controller.cursorMoveEnded()
        case .globe(let v, let e):
            handleInputModeList(from: v, with: e)
        case .feedback(let kind):
            feedback.play(kind)
        }
    }
}

extension KeyboardViewController: ToolbarViewDelegate {
    func toolbarDidTapSuggestion(_ index: Int) {
        feedback.play(.modifier)
        controller.selectSuggestion(at: index)
    }

    func toolbarDidLongPressSuggestion(_ index: Int) {
        guard let item = controller.strip.slots[index] else { return }
        controller.forgetSuggestion(at: index)
        showToast("Removed \u{201C}\(item.text)\u{201D} from suggestions")
    }

    func toolbarDidTapEmojiSearch() { setMode(.emojiSearch) }
    func toolbarDidTapGifSearch() { setMode(hasFullAccess ? .gifSearch : .gif) }
}

extension KeyboardViewController: PanelTabBarDelegate {
    func tabBarDidSelect(_ tab: PanelTabBar.Tab) {
        switch tab {
        case .abc: setMode(.keyboard)
        case .emoji: setMode(.emoji)
        case .gif: setMode(.gif)
        case .emoticons: setMode(.emoticons)
        }
    }

    func tabBarBackspace() {
        controller.backspace()
        feedback.play(.delete)
    }
}

extension KeyboardViewController: EmojiPanelDelegate, EmoticonPanelDelegate, GifPanelDelegate {
    func emojiPanel(didPick emoji: String) {
        controller.insertText(emoji)
        feedback.play(.character)
    }

    func emojiPanelBeginSearch() { setMode(.emojiSearch) }

    func emojiPanelClearSearch() {
        searchQuery = ""
        emojiPanel?.setQuery("")
    }

    func emoticonPanel(didPick text: String) {
        controller.insertText(text)
        feedback.play(.character)
    }

    func gifPanelBeginSearch() { setMode(.gifSearch) }

    /// iOS keyboards cannot insert images directly: copy to the pasteboard
    /// (needs Full Access, gated by the panel) and ask the user to paste.
    func gifPanel(didPick item: GifItem) {
        let provider = gifProvider
        Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await self.gifCache.data(for: item.share.url)
                UIPasteboard.general.setData(data, forPasteboardType: UTType.gif.identifier)
                self.showToast("GIF copied. Paste it into your message.")
                await provider.registerShare(item)
            } catch {
                self.showToast("Couldn't copy that GIF. Try again.")
            }
        }
    }
}
