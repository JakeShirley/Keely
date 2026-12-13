import EmojiKit
import GifKit
import ImageIO
import UIKit

// MARK: - Shared pieces

final class TextCell: UICollectionViewCell {
    static let id = "TextCell"
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        contentView.addSubview(label)
        contentView.layer.cornerRadius = 6
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 4, dy: 0)
    }
}

/// Horizontal row of selectable category buttons (icons or short text).
final class CategoryBar: UIView {
    var onSelect: ((Int) -> Void)?
    private let scroll = UIScrollView()
    private var buttons: [StripButton] = []
    private let selection = UIView()
    private var theme = ResolvedTheme(.defaultDark)
    private(set) var selectedIndex = 0
    private var items: [(symbol: String?, text: String?)] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        addSubview(scroll)
        scroll.addSubview(selection)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(items: [(symbol: String?, text: String?)], theme: ResolvedTheme) {
        self.items = items
        self.theme = theme
        buttons.forEach { $0.removeFromSuperview() }
        buttons = items.enumerated().map { i, item in
            let b = StripButton()
            b.tag = i
            if let s = item.symbol { b.imageView.image = SymbolCache.shared.image(s, pointSize: 17, weight: .medium, color: theme.keyText) }
            b.label.text = item.text
            b.label.font = .systemFont(ofSize: 13)
            b.label.textColor = theme.keyText
            b.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            scroll.addSubview(b)
            return b
        }
        selection.backgroundColor = theme.searchFieldFill
        setNeedsLayout()
    }

    /// -1 clears the selection (e.g. while showing search results).
    func select(_ i: Int) {
        guard i != selectedIndex, i == -1 || buttons.indices.contains(i) else { return }
        selectedIndex = i
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        let h = bounds.height
        let iconWidth: CGFloat = min(44, bounds.width / CGFloat(max(1, items.count)))
        var x: CGFloat = 0
        for (i, b) in buttons.enumerated() {
            let w = items[i].text != nil ? max(64, (b.label.text! as NSString).size(withAttributes: [.font: b.label.font!]).width + 24) : iconWidth
            b.frame = CGRect(x: x, y: 0, width: w, height: h)
            x += w
        }
        // Center when the content is narrower than the bar (emoji categories).
        let inset = max(0, (bounds.width - x) / 2)
        for b in buttons { b.frame.origin.x += inset }
        scroll.contentSize = CGSize(width: x + inset, height: h)
        selection.isHidden = !buttons.indices.contains(selectedIndex)
        if buttons.indices.contains(selectedIndex) {
            let f = buttons[selectedIndex].frame
            let d = min(f.width - 4, h - 4)
            let isText = items[selectedIndex].text != nil
            selection.frame = isText ? f.insetBy(dx: 2, dy: 3) : CGRect(x: f.midX - d / 2, y: (h - d) / 2, width: d, height: d)
            selection.layer.cornerRadius = isText ? (h - 6) / 2 : d / 2
        }
    }

    @objc private func tapped(_ b: StripButton) {
        select(b.tag)
        onSelect?(b.tag)
    }
}

// MARK: - Emoji panel

protocol EmojiPanelDelegate: AnyObject {
    func emojiPanel(didPick emoji: String)
    func emojiPanelBeginSearch()
    func emojiPanelClearSearch()
}

final class EmojiPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    weak var delegate: EmojiPanelDelegate?
    let searchField = SearchFieldView()
    private let flow = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: flow)
    private let categoryBar = CategoryBar()
    private let tonePicker = UIStackView()
    private let noResults = UILabel()
    /// All categories; the category bar always indexes into these.
    private var browseSections: [(category: EmojiCategory, items: [Emoji])] = []
    /// What the grid shows: `browseSections`, or one section of matches
    /// while there's a query (like the reference after a search).
    private var sections: [(category: EmojiCategory, items: [Emoji])] = []
    private(set) var query = ""
    private let store: EmojiStore
    private let recents: EmojiRecents
    private var theme = ResolvedTheme(.defaultDark)
    private var tonePickerBase: Emoji?

    init(store: EmojiStore, recents: EmojiRecents) {
        self.store = store
        self.recents = recents
        super.init(frame: .zero)
        searchField.placeholder = "Search emoji"
        searchField.showsClear = true
        searchField.onClear = { [weak self] in self?.delegate?.emojiPanelClearSearch() }
        searchField.addTarget(self, action: #selector(searchTapped), for: .touchUpInside)
        addSubview(searchField)
        flow.scrollDirection = .horizontal
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.register(TextCell.self, forCellWithReuseIdentifier: TextCell.id)
        collection.accessibilityIdentifier = "emojiGrid"
        collection.dataSource = self
        collection.delegate = self
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        lp.minimumPressDuration = 0.35
        collection.addGestureRecognizer(lp)
        addSubview(collection)
        noResults.text = "No emoji found"
        noResults.textAlignment = .center
        noResults.font = .systemFont(ofSize: 15)
        noResults.isHidden = true
        addSubview(noResults)
        addSubview(categoryBar)
        categoryBar.onSelect = { [weak self] i in self?.categorySelected(i) }
        tonePicker.axis = .horizontal
        tonePicker.distribution = .fillEqually
        tonePicker.isHidden = true
        tonePicker.layer.cornerRadius = 10
        addSubview(tonePicker)
        reload()
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(theme: ResolvedTheme) {
        self.theme = theme
        searchField.apply(theme: theme)
        tonePicker.backgroundColor = theme.popupFill
        noResults.textColor = theme.secondaryText
        categoryBar.configure(items: browseSections.map { ($0.category.symbolName, nil) }, theme: theme)
        collection.reloadData()
    }

    func reload() {
        browseSections = []
        let recent = recents.recents.compactMap { value in store.emoji(for: value) ?? Emoji(value: value, name: "", keywords: [], supportsSkinTones: false, category: .recents) }
        if !recent.isEmpty { browseSections.append((.recents, recent)) }
        for c in EmojiCategory.allCases where c != .recents {
            browseSections.append((c, store.emojis(in: c)))
        }
        categoryBar.configure(items: browseSections.map { ($0.category.symbolName, nil) }, theme: theme)
        applyQuery(resetScroll: false)
    }

    /// Shows matches for `query`, or every category when it's empty.
    func setQuery(_ query: String) {
        guard query != self.query else { return }
        self.query = query
        applyQuery(resetScroll: true)
    }

    private func applyQuery(resetScroll: Bool) {
        hideTonePicker()
        searchField.text = query
        if query.isEmpty {
            sections = browseSections
            noResults.isHidden = true
        } else {
            let matches = store.search(query)
            sections = matches.isEmpty ? [] : [(.smileys, matches)]
            noResults.isHidden = !matches.isEmpty
        }
        collection.reloadData()
        if resetScroll {
            collection.setContentOffset(.zero, animated: false)
            categoryBar.select(query.isEmpty ? 0 : -1)
        }
    }

    private func categorySelected(_ index: Int) {
        // Like the reference: picking a category leaves the search results.
        if !query.isEmpty { delegate?.emojiPanelClearSearch() }
        scrollTo(section: index)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        searchField.frame = CGRect(x: 10, y: 6, width: w - 20, height: 40)
        let barH: CGFloat = 34
        categoryBar.frame = CGRect(x: 0, y: h - barH, width: w, height: barH)
        let gridTop = searchField.frame.maxY + 4
        collection.frame = CGRect(x: 0, y: gridTop, width: w, height: max(40, categoryBar.frame.minY - gridTop))
        noResults.frame = collection.frame
        let rows = max(2, floor(collection.bounds.height / 46))
        let side = floor(collection.bounds.height / rows)
        flow.itemSize = CGSize(width: min(side, w / 8), height: side)
        flow.sectionInset = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 16)
        flow.invalidateLayout()
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { sections[s].items.count }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: TextCell.id, for: ip) as! TextCell
        let e = sections[ip.section].items[ip.item]
        cell.label.text = displayValue(e)
        cell.label.font = .systemFont(ofSize: flow.itemSize.height * 0.62)
        return cell
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        let e = sections[ip.section].items[ip.item]
        pick(displayValue(e), base: e.value)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        hideTonePicker()
        guard query.isEmpty else { return }
        let probe = CGPoint(x: scrollView.contentOffset.x + 40, y: 10)
        if let ip = collection.indexPathForItem(at: probe) { categoryBar.select(ip.section) }
    }

    private func displayValue(_ e: Emoji) -> String {
        e.supportsSkinTones ? recents.tone(for: e.value).apply(to: e.value) : e.value
    }

    private func pick(_ value: String, base: String) {
        recents.record(value)
        delegate?.emojiPanel(didPick: value)
    }

    private func scrollTo(section: Int) {
        guard sections.indices.contains(section), !sections[section].items.isEmpty else { return }
        collection.scrollToItem(at: IndexPath(item: 0, section: section), at: .left, animated: false)
    }

    @objc private func searchTapped() { delegate?.emojiPanelBeginSearch() }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let ip = collection.indexPathForItem(at: g.location(in: collection)) else { return }
        let e = sections[ip.section].items[ip.item]
        guard e.supportsSkinTones, let cell = collection.cellForItem(at: ip) else { return }
        showTonePicker(for: e, above: cell.convert(cell.bounds, to: self))
    }

    private func showTonePicker(for e: Emoji, above rect: CGRect) {
        tonePickerBase = e
        tonePicker.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for tone in SkinTone.allCases {
            let b = StripButton()
            b.tag = tone.rawValue
            b.label.text = tone.apply(to: e.value)
            b.label.font = .systemFont(ofSize: 28)
            b.highlightColor = theme.accent
            b.addTarget(self, action: #selector(toneTapped(_:)), for: .touchUpInside)
            tonePicker.addArrangedSubview(b)
        }
        let width = min(bounds.width - 16, 6 * 48)
        let x = max(8, min(rect.midX - width / 2, bounds.width - width - 8))
        tonePicker.frame = CGRect(x: x, y: max(0, rect.minY - 52), width: width, height: 50)
        tonePicker.isHidden = false
    }

    private func hideTonePicker() {
        tonePicker.isHidden = true
        tonePickerBase = nil
    }

    @objc private func toneTapped(_ b: StripButton) {
        guard let e = tonePickerBase, let tone = SkinTone(rawValue: b.tag) else { return }
        recents.setTone(tone, for: e.value)
        hideTonePicker()
        pick(tone.apply(to: e.value), base: e.value)
        collection.reloadData()
    }
}

// MARK: - Emoticon panel

protocol EmoticonPanelDelegate: AnyObject {
    func emoticonPanel(didPick text: String)
}

final class EmoticonPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    weak var delegate: EmoticonPanelDelegate?
    private let flow = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: flow)
    private let categoryBar = CategoryBar()
    private var theme = ResolvedTheme(.defaultDark)
    private var category = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        flow.scrollDirection = .horizontal
        flow.minimumLineSpacing = 10
        flow.minimumInteritemSpacing = 10
        flow.sectionInset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.register(TextCell.self, forCellWithReuseIdentifier: TextCell.id)
        collection.accessibilityIdentifier = "emoticonGrid"
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)
        addSubview(categoryBar)
        categoryBar.onSelect = { [weak self] i in
            self?.category = i
            self?.collection.reloadData()
            self?.collection.setContentOffset(.zero, animated: false)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(theme: ResolvedTheme) {
        self.theme = theme
        categoryBar.configure(items: Emoticons.categories.map { (nil, $0.label) }, theme: theme)
        collection.reloadData()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let barH: CGFloat = 38
        categoryBar.frame = CGRect(x: 0, y: bounds.height - barH, width: bounds.width, height: barH)
        collection.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - barH)
        flow.invalidateLayout()
    }

    private var rowHeight: CGFloat {
        let rows = max(2, floor((collection.bounds.height - 16 + 10) / 46))
        return floor((collection.bounds.height - 16 - (rows - 1) * 10) / rows)
    }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { Emoticons.categories[category].items.count }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: TextCell.id, for: ip) as! TextCell
        cell.label.text = Emoticons.categories[category].items[ip.item]
        cell.label.font = .systemFont(ofSize: 20)
        cell.label.textColor = theme.keyText
        cell.contentView.backgroundColor = theme.keyFill
        return cell
    }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let text = Emoticons.categories[category].items[ip.item] as NSString
        let w = text.size(withAttributes: [.font: UIFont.systemFont(ofSize: 20)]).width + 32
        return CGSize(width: max(rowHeight * 2.2, ceil(w)), height: rowHeight)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        delegate?.emoticonPanel(didPick: Emoticons.categories[category].items[ip.item])
    }
}

// MARK: - GIF panel

/// Plays an animated GIF incrementally (ImageIO decodes frame by frame), so a
/// grid of GIFs never holds every decoded frame in memory.
final class AnimatedGifView: UIImageView {
    private var generation = 0

    func play(_ data: Data) {
        generation += 1
        let gen = generation
        CGAnimateImageDataWithBlock(data as CFData, nil) { [weak self] _, cgImage, stop in
            guard let self, self.generation == gen, self.window != nil else { stop.pointee = true; return }
            self.image = UIImage(cgImage: cgImage)
        }
    }

    func stop() {
        generation += 1
        image = nil
    }
}

final class GifCell: UICollectionViewCell {
    static let id = "GifCell"
    let gifView = AnimatedGifView()
    var task: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        gifView.contentMode = .scaleAspectFill
        gifView.clipsToBounds = true
        contentView.addSubview(gifView)
        contentView.layer.cornerRadius = 6
        contentView.clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        gifView.frame = contentView.bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        task = nil
        gifView.stop()
    }
}

protocol GifPanelDelegate: AnyObject {
    func gifPanel(didPick item: GifItem)
    func gifPanelBeginSearch()
}

final class GifPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    enum Feed: Equatable { case recents, trending, tag(String), search(String) }

    weak var delegate: GifPanelDelegate?
    let searchField = SearchFieldView()
    private let flow = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: flow)
    private let chips = CategoryBar()
    private let message = UILabel()
    private let provider: GifProvider
    private let cache: GifDataCache
    private let recents: GifRecents
    private let hasFullAccess: Bool
    private var theme = ResolvedTheme(.defaultDark)
    private var items: [GifItem] = []
    private var nextCursor: String?
    private var loadTask: Task<Void, Never>?
    private var chipTerms: [String] = GifChips.defaults
    private(set) var feed: Feed = .trending
    private var appliedQuery = ""

    init(provider: GifProvider, cache: GifDataCache, recents: GifRecents, hasFullAccess: Bool) {
        self.provider = provider
        self.cache = cache
        self.recents = recents
        self.hasFullAccess = hasFullAccess
        super.init(frame: .zero)
        searchField.placeholder = "Search GIFs"
        searchField.attributionLabel.text = provider.attribution
        searchField.addTarget(self, action: #selector(searchTapped), for: .touchUpInside)
        addSubview(searchField)
        flow.scrollDirection = .horizontal
        flow.minimumLineSpacing = 6
        flow.minimumInteritemSpacing = 6
        flow.sectionInset = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.register(GifCell.self, forCellWithReuseIdentifier: GifCell.id)
        collection.accessibilityIdentifier = "gifGrid"
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)
        message.numberOfLines = 0
        message.textAlignment = .center
        message.font = .systemFont(ofSize: 15)
        addSubview(message)
        addSubview(chips)
        chips.onSelect = { [weak self] i in self?.chipSelected(i) }
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { loadTask?.cancel() }

    func apply(theme: ResolvedTheme) {
        self.theme = theme
        searchField.apply(theme: theme)
        message.textColor = theme.secondaryText
        configureChips()
    }

    private func configureChips() {
        let titles = ["RECENTLY USED", "TRENDING"] + chipTerms.map { "#" + $0.uppercased() }
        chips.configure(items: titles.map { (nil, $0) }, theme: theme)
        switch feed {
        case .recents: chips.select(0)
        case .trending: chips.select(1)
        case .tag(let t): chips.select((chipTerms.firstIndex(of: t) ?? -1) + 2)
        case .search: break
        }
    }

    /// Initial load: the search if there's a query, else recents if any,
    /// otherwise trending.
    func start(query: String = "") {
        appliedQuery = query
        searchField.text = query
        guard gate() else { return }
        load(query.isEmpty ? defaultFeed : .search(query))
        Task { [weak self] in
            guard let self, let terms = try? await self.provider.trendingTerms(), !terms.isEmpty else { return }
            self.chipTerms = Array(terms.prefix(12))
            self.configureChips()
        }
    }

    /// Syncs with the search text shared across panels. Only reloads when the
    /// query changed, so browsing a chip survives a round trip to another tab.
    func setQuery(_ query: String, force: Bool = false) {
        guard force || query != appliedQuery else { return }
        appliedQuery = query
        searchField.text = query
        guard gate() else { return }
        load(query.isEmpty ? defaultFeed : .search(query))
    }

    private var defaultFeed: Feed { recents.items.isEmpty ? .trending : .recents }

    /// Explains why GIFs are unavailable instead of showing a dead panel.
    private func gate() -> Bool {
        if !hasFullAccess {
            show(message: "To search and share GIFs, turn on Allow Full Access:\nSettings › General › Keyboard › Keyboards › \(AppInfo.displayName).\nTyping works without it.")
            return false
        }
        if !provider.isConfigured {
            show(message: "GIF search isn't set up in this build.")
            return false
        }
        return true
    }

    private func show(message text: String?) {
        message.text = text
        message.isHidden = text == nil
        collection.isHidden = text != nil
    }

    private func chipSelected(_ i: Int) {
        switch i {
        case 0: load(.recents)
        case 1: load(.trending)
        default: load(.tag(chipTerms[i - 2]))
        }
    }

    private func load(_ f: Feed, append: Bool = false) {
        feed = f
        loadTask?.cancel()
        if !append { items = []; nextCursor = nil; collection.reloadData(); collection.setContentOffset(.zero, animated: false) }
        if f == .recents {
            items = recents.items
            show(message: items.isEmpty ? "GIFs you share will show up here." : nil)
            collection.reloadData()
            return
        }
        show(message: nil)
        let cursor = append ? nextCursor : nil
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page: GifPage
                switch f {
                case .trending: page = try await self.provider.trending(cursor: cursor, limit: 24)
                case .tag(let t), .search(let t): page = try await self.provider.search(t, cursor: cursor, limit: 24)
                case .recents: return
                }
                guard !Task.isCancelled, self.feed == f else { return }
                self.items += page.items
                self.nextCursor = page.next
                self.show(message: self.items.isEmpty ? "No GIFs found." : nil)
                self.collection.reloadData()
            } catch {
                guard !Task.isCancelled else { return }
                self.show(message: "Couldn't load GIFs. Check your connection and try again.")
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        searchField.frame = CGRect(x: 10, y: 6, width: w - 20, height: 40)
        let chipH: CGFloat = 36
        chips.frame = CGRect(x: 6, y: h - chipH - 2, width: w - 12, height: chipH)
        let top = searchField.frame.maxY + 6
        collection.frame = CGRect(x: 0, y: top, width: w, height: max(40, chips.frame.minY - top - 6))
        message.frame = collection.frame.insetBy(dx: 20, dy: 0)
        flow.invalidateLayout()
    }

    private var rows: Int { collection.bounds.height > 220 ? 2 : 1 }

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let h = floor((collection.bounds.height - CGFloat(rows - 1) * 6) / CGFloat(rows))
        let ratio = min(2.2, max(0.6, items[ip.item].preview.aspectRatio))
        return CGSize(width: floor(h * ratio), height: h)
    }

    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: GifCell.id, for: ip) as! GifCell
        cell.contentView.backgroundColor = theme.keyFill
        let url = items[ip.item].preview.url
        if let data = cache.cached(url) {
            cell.gifView.play(data)
        } else {
            cell.task = Task { [weak cell, cache] in
                guard let data = try? await cache.data(for: url), !Task.isCancelled else { return }
                cell?.gifView.play(data)
            }
        }
        if ip.item == items.count - 6, nextCursor != nil, feed != .recents { load(feed, append: true) }
        return cell
    }

    func collectionView(_ cv: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt ip: IndexPath) {
        (cell as? GifCell)?.gifView.stop()
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        let item = items[ip.item]
        recents.record(item)
        delegate?.gifPanel(didPick: item)
    }

    @objc private func searchTapped() { delegate?.gifPanelBeginSearch() }
}

enum AppInfo {
    static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "KeyboardProductName") as? String ?? "Keyboard"
    }
}
