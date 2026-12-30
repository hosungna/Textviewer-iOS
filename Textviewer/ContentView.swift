import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

struct SideEntry {
    let label: String
    let sub: String
    let offset: Int
    let record: BookRecord?
}

func titleFromName(_ name: String, fallback: String) -> String {
    var n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if n.isEmpty {
        let parts = fallback.components(separatedBy: "/")
        let last = parts.last ?? ""
        let colonParts = last.components(separatedBy: ":")
        n = (colonParts.last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if n.isEmpty { n = "Untitled" }
    if let dot = n.lastIndex(of: "."), dot != n.startIndex {
        n = String(n[n.startIndex..<dot])
    }
    let trimmed = n.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Untitled" : trimmed
}

func fontFor(_ id: String, size: CGFloat) -> Font {
    switch id {
    case "Sans": return .system(size: size)
    case "Monospace": return .system(size: size, design: .monospaced)
    default: return .system(size: size, design: .serif)
    }
}

final class ReaderModel: ObservableObject {
    @Published var themeName: String { didSet { save() } }
    @Published var fontName: String { didSet { save(); schedulePagination() } }
    @Published var fontSize: CGFloat { didSet { save(); schedulePagination() } }
    @Published var spacing: CGFloat { didSet { save(); schedulePagination() } }
    @Published var twoPagesPref: Bool { didSet { save(); schedulePagination() } }
    @Published var animatePref: Bool { didSet { save() } }
    @Published var languagePref: String { didSet { save() } }
    @Published var books: [BookRecord]

    @Published var book: ParsedBook?
    @Published var pages: [BookPage] = []
    @Published var paginating: Bool = false
    @Published var leftIndex: Int = 0
    @Published var turnDirection: Int = 1
    @Published var hostSize: CGSize = .zero { didSet { if oldValue != hostSize { schedulePagination() } } }

    @Published var sideOpen: Bool = false
    @Published var sideTab: Int = 0
    @Published var settingsOpen: Bool = false
    @Published var searchOpen: Bool = false
    @Published var query: String = ""
    @Published var matches: [Int] = []
    @Published var currentMatch: Int = -1
    @Published var barsVisible: Bool = true
    @Published var dialogTitle: String? = nil
    @Published var dialogMessage: String = ""

    private var recordURI: String?
    private var currentData: Data?
    private var bookVersion: Int = 0
    private var anchor: Int = 0
    private var pageCache: [String: [BookPage]] = [:]
    private var lastLayoutKey: String = ""
    private var paginateGen: Int = 0
    private var searchGen: Int = 0
    private var searchWork: DispatchWorkItem?

    init() {
        let s = ReaderStore.load()
        themeName = s.theme
        fontName = s.font
        fontSize = CGFloat(s.fontSize)
        spacing = CGFloat(s.spacing)
        twoPagesPref = s.twoPages
        animatePref = s.animate
        languagePref = s.language
        books = s.books
    }

    // MARK: Derived

    var strings: UiStrings { UiStrings(language: resolveLanguage(languagePref)) }

    var currentRecordIndex: Int? {
        guard let uri = recordURI else { return nil }
        return books.firstIndex { $0.uri == uri }
    }

    var currentRecord: BookRecord? {
        guard let i = currentRecordIndex else { return nil }
        return books[i]
    }

    var geometry: ReaderGeometry {
        let hostW = hostSize.width
        let hostH = hostSize.height
        let usableW = hostW - 56
        let usableH = hostH - 44
        let hasLayout = hostW > 0 && hostH > 0 && usableW >= 100 && usableH >= 100
        let spread = twoPagesPref && usableW >= 760
        let pageH = max(floor(usableH), 1)
        let pageW = max(floor(spread ? min(usableW / 2, pageH * 0.82) : min(usableW, max(pageH * 0.86, 420))), 1)
        let marginX = max(26, min(80, pageW * 0.115)).rounded()
        let marginTop = max(38, min(66, pageH * 0.085)).rounded()
        let textW = max(pageW - 2 * marginX, 1)
        let textH = max(pageH - 2 * marginTop, 1)
        return ReaderGeometry(spread: spread, pageW: pageW, pageH: pageH, marginX: marginX, marginTop: marginTop, textW: textW, textH: textH, hasLayout: hasLayout)
    }

    func layoutSpec(for g: ReaderGeometry) -> LayoutSpec {
        LayoutSpec(pageWidth: g.pageW, pageHeight: g.pageH, marginX: g.marginX, marginTop: g.marginTop,
                   textWidth: g.textW, textHeight: g.textH, fontSize: fontSize, spacing: spacing, fontID: fontName)
    }

    func setHostSize(_ size: CGSize) {
        if hostSize != size { hostSize = size }
    }

    func recentBooks() -> [BookRecord] {
        return books.sorted { $0.lastRead > $1.lastRead }.prefix(30).map { $0 }
    }

    // MARK: Persistence

    func save() {
        var s = ReaderState()
        s.theme = themeName
        s.font = fontName
        s.fontSize = Double(fontSize)
        s.spacing = Double(spacing)
        s.twoPages = twoPagesPref
        s.animate = animatePref
        s.language = languagePref
        s.books = books
        ReaderStore.save(s)
    }

    // MARK: Pagination

    func schedulePagination() {
        guard let b = book else { return }
        let g = geometry
        if !g.hasLayout { return }
        let key = "\(bookVersion):\(Int(g.pageW)):\(Int(g.pageH)):\(Int(g.marginX)):\(Int(g.marginTop)):\(fontSize):\(spacing):\(fontName):\(g.spread ? 2 : 1)"
        if key == lastLayoutKey { return }
        lastLayoutKey = key
        if let cached = pageCache[key] {
            applyPages(cached, spread: g.spread)
            return
        }
        paginating = true
        pages = []
        let spec = layoutSpec(for: g)
        let ink = themeFor(themeName).ink.uiColor
        paginateGen += 1
        let gen = paginateGen
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Paginator.paginate(text: b.text, headingOffsets: b.headingOffsets, spec: spec, color: ink)
            DispatchQueue.main.async {
                guard let self = self, self.paginateGen == gen else { return }
                if self.pageCache.count > 10 { self.pageCache.removeAll() }
                self.pageCache[key] = result
                self.applyPages(result, spread: g.spread)
            }
        }
    }

    private func applyPages(_ result: [BookPage], spread: Bool) {
        pages = result
        paginating = false
        guard !result.isEmpty else {
            leftIndex = 0
            return
        }
        var idx = alignIndex(Paginator.pageIndex(for: anchor, in: result), spread: spread)
        if idx >= result.count { idx = max(result.count - 1, 0) }
        if spread && idx % 2 != 0 { idx -= 1 }
        leftIndex = idx
        anchor = result[leftIndex].start
        if let i = currentRecordIndex {
            books[i].position = anchor
            let step = spread ? 2 : 1
            books[i].progress = Double(min(result.count, leftIndex + step)) / Double(result.count)
        }
        save()
    }

    // MARK: Navigation

    func setPage(_ index: Int) {
        guard index >= 0, index < pages.count else { return }
        leftIndex = index
        anchor = pages[index].start
        if let i = currentRecordIndex {
            books[i].position = anchor
            let step = geometry.spread ? 2 : 1
            books[i].progress = Double(min(pages.count, index + step)) / Double(max(pages.count, 1))
        }
        save()
    }

    func goToPage(_ page: Int) {
        guard !pages.isEmpty else { return }
        let target = alignIndex(min(max(page, 0), pages.count - 1), spread: geometry.spread)
        if target != leftIndex { setPage(target) }
    }

    func goToOffset(_ offset: Int) {
        guard !pages.isEmpty else { return }
        let target = alignIndex(Paginator.pageIndex(for: offset, in: pages), spread: geometry.spread)
        if target != leftIndex { setPage(target) }
    }

    func turn(_ direction: Int) {
        guard !pages.isEmpty else { return }
        let step = geometry.spread ? 2 : 1
        let target = leftIndex + direction * step
        if target < 0 || target >= pages.count { return }
        turnDirection = direction
        setPage(target)
    }

    // MARK: Bookmarks

    func bookmarkedHere() -> Bool {
        guard let book = book, let rec = currentRecord, leftIndex < pages.count else { return false }
        let step = geometry.spread ? 2 : 1
        let start = pages[leftIndex].start
        let textLen = (book.text as NSString).length
        let end = (leftIndex + step < pages.count) ? pages[leftIndex + step].start : textLen
        return rec.bookmarks.contains { $0.offset >= start && $0.offset < end }
    }

    func toggleBookmark() {
        guard let book = book, leftIndex < pages.count, let i = currentRecordIndex else { return }
        let step = geometry.spread ? 2 : 1
        let start = pages[leftIndex].start
        let textLen = (book.text as NSString).length
        let end = (leftIndex + step < pages.count) ? pages[leftIndex + step].start : textLen
        let here = books[i].bookmarks.filter { $0.offset >= start && $0.offset < end }
        if !here.isEmpty {
            let offsets = Set(here.map { $0.offset })
            books[i].bookmarks.removeAll { offsets.contains($0.offset) }
        } else {
            let ns = book.text as NSString
            let cap = min(start + 90, ns.length)
            let raw = cap > start ? ns.substring(with: NSRange(location: start, length: cap - start)) : ""
            let label = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            books[i].bookmarks.append(BookmarkEntry(offset: start, label: label))
            books[i].bookmarks.sort { $0.offset < $1.offset }
        }
        save()
    }

    // MARK: Settings actions

    func setTheme(_ id: String) { themeName = id }
    func setFont(_ id: String) { fontName = id }
    func setLanguage(_ id: String) { languagePref = id }

    func changeSize(by delta: CGFloat) {
        fontSize = min(max(fontSize + delta, 10), 40)
    }

    func changeSpacing(by delta: CGFloat) {
        spacing = min(max(((spacing + delta) * 100).rounded() / 100, 1.1), 2.5)
    }

    func cycleJoin() {
        guard let i = currentRecordIndex else { return }
        let m = books[i].joinMode
        books[i].joinMode = (m == 0) ? 1 : (m == 1 ? 2 : 0)
        save()
        reloadBook()
    }

    func setEncoding(_ cp: Int) {
        guard let i = currentRecordIndex else { return }
        if books[i].codePage == cp { return }
        books[i].codePage = cp
        save()
        reloadBook()
    }

    func reloadBook() {
        guard let rec = currentRecord, let data = currentData else { return }
        let currentAnchor = anchor
        let parsed = BookParser.parse(data: data, title: rec.title, codePage: rec.codePage, joinMode: rec.joinMode)
        book = parsed
        bookVersion += 1
        pageCache.removeAll()
        lastLayoutKey = ""
        let textLen = (parsed.text as NSString).length
        anchor = min(max(0, currentAnchor), max(textLen - 1, 0))
        if let i = currentRecordIndex { books[i].position = anchor }
        schedulePagination()
        save()
    }

    // MARK: Opening books

    func openURL(_ url: URL) {
        let t = strings
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        let uriKey = url.absoluteString
        let title = titleFromName(url.lastPathComponent, fallback: uriKey)
        let cache = ReaderStore.cacheURL(for: uriKey)
        do {
            let data = try Data(contentsOf: url)
            try? data.write(to: cache, options: .atomic)
            openWithData(uriKey: uriKey, title: title, data: data)
        } catch {
            if let existing = books.first(where: { $0.uri == uriKey }), let cached = try? Data(contentsOf: cache) {
                openWithData(uriKey: uriKey, title: existing.title.isEmpty ? title : existing.title, data: cached)
            } else {
                showDialog(t.msgCantOpenTitle, t.msgCantOpen(detail: error.localizedDescription))
            }
        }
    }

    func openRecord(_ rec: BookRecord) {
        let t = strings
        let cache = ReaderStore.cacheURL(for: rec.uri)
        if let data = try? Data(contentsOf: cache) {
            openWithData(uriKey: rec.uri, title: rec.title.isEmpty ? "Untitled" : rec.title, data: data)
        } else {
            showDialog(t.msgCantOpenTitle, t.msgCantOpen(detail: rec.title))
        }
    }

    func openWithData(uriKey: String, title: String, data: Data) {
        let t = strings
        let existing = books.first { $0.uri == uriKey }
        let codePage = existing?.codePage ?? 0
        let joinMode = existing?.joinMode ?? 0
        let parsed = BookParser.parse(data: data, title: title, codePage: codePage, joinMode: joinMode)
        if BookParser.isEmpty(parsed.text) {
            showDialog(t.msgEmptyTitle, t.msgEmpty)
            return
        }
        var rec: BookRecord
        if let idx = books.firstIndex(where: { $0.uri == uriKey }) {
            rec = books[idx]
        } else {
            rec = BookRecord(uri: uriKey, title: title, position: 0, progress: 0, codePage: 0, joinMode: 0, lastRead: 0, bookmarks: [])
        }
        rec.title = title
        rec.lastRead = Date().timeIntervalSince1970
        if let idx = books.firstIndex(where: { $0.uri == uriKey }) { books[idx] = rec } else { books.append(rec) }

        recordURI = uriKey
        currentData = data
        book = parsed
        bookVersion += 1
        let textLen = (parsed.text as NSString).length
        anchor = min(max(0, rec.position), max(textLen - 1, 0))
        searchGen += 1
        searchWork?.cancel()
        query = ""
        matches = []
        currentMatch = -1
        searchOpen = false
        sideOpen = false
        settingsOpen = false
        barsVisible = true
        pageCache.removeAll()
        lastLayoutKey = ""
        pages = []
        schedulePagination()
        save()
    }

    // MARK: Search

    func toggleSearch() {
        if searchOpen {
            closeSearch()
            return
        }
        guard book != nil else { return }
        sideOpen = false
        settingsOpen = false
        query = ""
        matches = []
        currentMatch = -1
        searchOpen = true
    }

    func closeSearch() {
        searchOpen = false
        query = ""
        matches = []
        currentMatch = -1
        searchGen += 1
        searchWork?.cancel()
    }

    func setQuery(_ q: String) {
        query = q
        searchWork?.cancel()
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        searchGen += 1
        if trimmed.isEmpty || book == nil {
            matches = []
            currentMatch = -1
            return
        }
        let gen = searchGen
        let text = book?.text ?? ""
        let item = DispatchWorkItem { [weak self] in
            let found = Paginator.findMatches(text: text, query: q)
            DispatchQueue.main.async {
                guard let self = self, self.searchGen == gen else { return }
                self.matches = found
                if found.isEmpty {
                    self.currentMatch = -1
                } else {
                    let from = self.anchor
                    let idx = found.firstIndex { $0 >= from } ?? 0
                    self.currentMatch = idx
                    self.goToOffset(found[idx])
                }
            }
        }
        searchWork = item
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    func stepMatch(_ dir: Int) {
        guard !matches.isEmpty else { return }
        currentMatch = (currentMatch + dir + matches.count) % matches.count
        goToOffset(matches[currentMatch])
    }

    // MARK: Panels

    func toggleSide() {
        if sideOpen {
            sideOpen = false
            return
        }
        settingsOpen = false
        if book == nil { sideTab = 2 }
        sideOpen = true
    }

    func toggleSettings() {
        if settingsOpen {
            settingsOpen = false
            return
        }
        sideOpen = false
        settingsOpen = true
    }

    func sideEntries(tab: Int, t: UiStrings) -> (entries: [SideEntry], emptyText: String, selectedOffset: Int) {
        var entries: [SideEntry] = []
        var emptyText = t.emptyNoBook
        var selectedOffset = -2
        let step = geometry.spread ? 2 : 1
        if tab == 2 {
            entries = recentBooks().map { b in
                SideEntry(label: b.title.isEmpty ? "Untitled" : b.title,
                          sub: t.recentProgress(pct: Int(floor(b.progress * 100.0))),
                          offset: -1, record: b)
            }
            emptyText = t.emptyRecent
        } else if tab == 1 {
            if book == nil || currentRecord == nil {
                emptyText = t.emptyNoBook
            } else {
                entries = (currentRecord?.bookmarks ?? []).map { bm in
                    var sub = ""
                    if !pages.isEmpty { sub = t.pageOnly(page: Paginator.pageIndex(for: bm.offset, in: pages) + 1) }
                    return SideEntry(label: bm.label, sub: sub, offset: bm.offset, record: nil)
                }
                emptyText = t.emptyBookmarks
            }
        } else {
            if let b = book {
                entries = b.headings.map { h in
                    var sub = ""
                    if !pages.isEmpty { sub = t.pageOnly(page: Paginator.pageIndex(for: h.offset, in: pages) + 1) }
                    return SideEntry(label: h.title, sub: sub, offset: h.offset, record: nil)
                }
                emptyText = t.emptyContents
                if !pages.isEmpty && leftIndex < pages.count {
                    let textLen = (b.text as NSString).length
                    let end = (leftIndex + step < pages.count) ? pages[leftIndex + step].start - 1 : textLen
                    selectedOffset = entries.lastIndex { $0.offset <= end } ?? -2
                }
            } else {
                emptyText = t.emptyNoBook
            }
        }
        return (entries, emptyText, selectedOffset)
    }

    func showDialog(_ title: String, _ message: String) {
        dialogTitle = title
        dialogMessage = message
    }
}

// MARK: - Root view

struct ContentView: View {
    @StateObject private var model = ReaderModel()
    @StateObject private var ads = AdsManager()
    @State private var showImporter = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let theme = themeFor(model.themeName)
        let t = model.strings
        ZStack {
            theme.desk.color.ignoresSafeArea()
            VStack(spacing: 0) {
                if model.book == nil {
                    welcomeView(theme: theme, t: t)
                } else {
                    readerView(theme: theme, t: t)
                }
                if ads.isReady {
                    BannerAdContainer(adUnitID: AdsManager.bannerUnitID, background: theme.bar.color)
                }
            }
            if model.sideOpen {
                Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.sideOpen = false }
                VStack {
                    Spacer()
                    SideSheetView(model: model, theme: theme, t: t)
                }
            }
            if model.settingsOpen {
                Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.settingsOpen = false }
                VStack {
                    Spacer()
                    SettingsSheetView(model: model, theme: theme, t: t)
                }
            }
        }
        .preferredColorScheme(theme.dark ? .dark : .light)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [UTType.item], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { model.openURL(url) }
            case .failure(let error):
                model.showDialog(t.msgCantOpenTitle, t.msgCantOpen(detail: error.localizedDescription))
            }
        }
        .alert(model.dialogTitle ?? "", isPresented: Binding(get: { model.dialogTitle != nil }, set: { newValue in if !newValue { model.dialogTitle = nil } })) {
            Button(t.ok, role: .cancel) { model.dialogTitle = nil }
        } message: {
            Text(model.dialogMessage)
        }
        .onAppear { ads.start() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { model.save() }
        }
    }

    // MARK: Welcome

    private func welcomeView(theme: ReaderTheme, t: UiStrings) -> some View {
        let recent = model.recentBooks()
        return ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.welcomeTitle)
                        .font(.system(size: 24, weight: .regular, design: .serif))
                        .foregroundColor(theme.ink.color)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(t.welcomeSubtitle)
                        .font(.system(size: 14))
                        .foregroundColor(theme.ink.color.opacity(0.8))
                        .padding(.top, 10)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: { showImporter = true }) {
                        Text(t.welcomeOpen)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(theme.paper.color)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(theme.accent.color)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 20)
                    if !recent.isEmpty {
                        Text(t.continueReading)
                            .font(.system(size: 12))
                            .foregroundColor(theme.ink.color.opacity(0.75))
                            .padding(.top, 26)
                            .padding(.bottom, 4)
                        let recentList = Array(recent.prefix(4))
                        ForEach(0..<recentList.count, id: \.self) { idx in
                            let rec = recentList[idx]
                            Button(action: { model.openRecord(rec) }) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rec.title.isEmpty ? "Untitled" : rec.title)
                                        .font(.system(size: 14))
                                        .foregroundColor(theme.ink.color)
                                        .lineLimit(1)
                                    Text(t.recentProgress(pct: Int(floor(rec.progress * 100.0))))
                                        .font(.system(size: 11.5))
                                        .foregroundColor(theme.ink.color.opacity(0.7))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 32)
                .frame(maxWidth: 520, alignment: .leading)
                .background(theme.paper.color)
                .cornerRadius(4)
                .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 5)
                .padding(16)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Reader

    private func readerView(theme: ReaderTheme, t: UiStrings) -> some View {
        VStack(spacing: 0) {
            if model.barsVisible {
                TopBar(model: model, theme: theme, t: t, onOpen: { showImporter = true })
            }
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    theme.desk.color
                    readArea(theme: theme, t: t, size: geo.size)
                    if model.searchOpen {
                        SearchPanelView(model: model, theme: theme, t: t)
                            .padding(.horizontal, 8)
                            .padding(.top, 8)
                    }
                }
                .onAppear { model.setHostSize(geo.size) }
                .onChange(of: geo.size) { s in model.setHostSize(s) }
            }
            if model.barsVisible {
                BottomBar(model: model, theme: theme, t: t)
            }
        }
    }

    private func readArea(theme: ReaderTheme, t: UiStrings, size: CGSize) -> some View {
        let g = model.geometry
        return Group {
            if model.paginating || model.pages.isEmpty {
                ZStack {
                    Text(t.layingOutPages)
                        .font(.system(size: 15))
                        .foregroundColor(Color(red: 0.933, green: 0.902, blue: 0.847))
                }
                .frame(width: size.width, height: size.height)
            } else if model.animatePref {
                ZStack {
                    SpreadView(model: model, index: model.leftIndex, spread: g.spread)
                        .id(model.leftIndex)
                        .transition(.asymmetric(
                            insertion: .move(edge: model.turnDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: model.turnDirection >= 0 ? .leading : .trailing).combined(with: .opacity)))
                }
                .frame(width: size.width, height: size.height)
                .animation(.easeInOut(duration: 0.23), value: model.leftIndex)
            } else {
                ZStack {
                    SpreadView(model: model, index: model.leftIndex, spread: g.spread)
                }
                .frame(width: size.width, height: size.height)
            }
        }
        .overlay(tapOverlay(size: size))
    }

    private func tapOverlay(size: CGSize) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .frame(width: size.width * 0.30)
                .onTapGesture { model.turn(-1) }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.barsVisible.toggle() }
            Color.clear
                .contentShape(Rectangle())
                .frame(width: size.width * 0.30)
                .onTapGesture { model.turn(1) }
        }
        .frame(width: size.width, height: size.height)
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let dx = value.translation.width
                    if dx <= -64 {
                        model.turn(1)
                    } else if dx >= 64 {
                        model.turn(-1)
                    }
                }
        )
    }
}

// MARK: - Bars

struct BarButton<Content: View>: View {
    let label: String
    var enabled: Bool = true
    let action: () -> Void
    let content: () -> Content

    init(label: String, enabled: Bool = true, action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.label = label
        self.enabled = enabled
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            content().frame(width: 40, height: 40)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .buttonStyle(.plain)
    }
}

struct TopBar: View {
    @ObservedObject var model: ReaderModel
    let theme: ReaderTheme
    let t: UiStrings
    let onOpen: () -> Void

    var body: some View {
        let marked = model.bookmarkedHere()
        HStack(spacing: 0) {
            Button(action: onOpen) {
                Text(t.actionOpen)
                    .font(.system(size: 14))
                    .foregroundColor(theme.barText.color)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            BarButton(label: t.cdContents, action: { model.toggleSide() }) {
                Image(systemName: "list.bullet").foregroundColor(theme.barText.color)
            }
            Text(model.book?.title ?? "")
                .font(.system(size: 15, design: .serif))
                .foregroundColor(theme.barText.color)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 4)
            BarButton(label: t.cdSearch, action: { model.toggleSearch() }) {
                Image(systemName: "magnifyingglass").foregroundColor(theme.barText.color)
            }
            BarButton(label: marked ? t.cdBookmarkRemove : t.cdBookmarkAdd, action: { model.toggleBookmark() }) {
                Image(systemName: marked ? "bookmark.fill" : "bookmark").foregroundColor(theme.barText.color)
            }
            BarButton(label: t.cdSettings, action: { model.toggleSettings() }) {
                Text("Aa").font(.system(size: 17, design: .serif)).foregroundColor(theme.barText.color)
            }
        }
        .frame(height: 48)
        .padding(.horizontal, 4)
        .background(theme.bar.color)
    }
}

struct BottomBar: View {
    @ObservedObject var model: ReaderModel
    let theme: ReaderTheme
    let t: UiStrings

    var body: some View {
        let pageCount = model.pages.count
        let step = model.geometry.spread ? 2 : 1
        let leftIndex = model.leftIndex
        let lastShown = min(pageCount, leftIndex + step)
        let which = lastShown > leftIndex + 1 ? "\(leftIndex + 1)–\(lastShown)" : "\(leftIndex + 1)"
        let pct = pageCount > 0 ? Int(floor(Double(lastShown) / Double(pageCount) * 100.0)) : 0
        let label = (pageCount > 0 && !model.paginating) ? t.pageOf(which: which, count: pageCount, pct: pct) : ""
        let sliderMax = Double(max(pageCount - 1, 1))
        let sliderValue = Double(min(max(leftIndex, 0), max(pageCount - 1, 0)))

        HStack(spacing: 0) {
            BarButton(label: t.cdPrevPage, enabled: leftIndex > 0, action: { model.turn(-1) }) {
                Image(systemName: "chevron.left").foregroundColor(theme.barText.color)
            }
            Slider(value: Binding(get: { sliderValue }, set: { v in model.goToPage(Int(v.rounded())) }), in: 0...sliderMax)
                .tint(theme.accent.color)
                .disabled(pageCount <= 1)
                .padding(.horizontal, 4)
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(theme.barText.color)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 4)
            BarButton(label: t.cdNextPage, enabled: leftIndex + step < pageCount, action: { model.turn(1) }) {
                Image(systemName: "chevron.right").foregroundColor(theme.barText.color)
            }
        }
        .frame(height: 48)
        .padding(.horizontal, 4)
        .background(theme.bar.color)
    }
}

// MARK: - Search panel

struct SearchPanelView: View {
    @ObservedObject var model: ReaderModel
    let theme: ReaderTheme
    let t: UiStrings

    var body: some View {
        let countText: String = {
            if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
            if model.matches.isEmpty { return t.searchNoMatches }
            return t.searchCount(current: model.currentMatch + 1, total: model.matches.count)
        }()
        HStack(spacing: 0) {
            TextField("", text: Binding(get: { model.query }, set: { q in model.setQuery(q) }))
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundColor(theme.barText.color)
                .accentColor(theme.accent.color)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .padding(.horizontal, 8)
                .frame(height: 34)
                .background(theme.paper.color)
                .cornerRadius(4)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(theme.muted.color, lineWidth: 1))
                .overlay(alignment: .leading) {
                    if model.query.isEmpty {
                        Text(t.searchHint)
                            .font(.system(size: 14))
                            .foregroundColor(theme.muted.color)
                            .padding(.horizontal, 8)
                            .allowsHitTesting(false)
                    }
                }
            Text(countText)
                .font(.system(size: 13))
                .foregroundColor(theme.barText.color)
                .lineLimit(1)
                .frame(minWidth: 56)
                .padding(.horizontal, 6)
            BarButton(label: t.cdSearchPrev, action: { model.stepMatch(-1) }) {
                Image(systemName: "chevron.up").foregroundColor(theme.barText.color)
            }
            BarButton(label: t.cdSearchNext, action: { model.stepMatch(1) }) {
                Image(systemName: "chevron.down").foregroundColor(theme.barText.color)
            }
            BarButton(label: t.cdSearchClose, action: { model.closeSearch() }) {
                Image(systemName: "xmark").foregroundColor(theme.barText.color)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(theme.bar.color)
        .cornerRadius(6)
        .shadow(color: Color.black.opacity(0.3), radius: 6, x: 0, y: 3)
    }
}

// MARK: - Sheets

struct SheetHandle: View {
    let theme: ReaderTheme

    var body: some View {
        HStack {
            Spacer()
            RoundedRectangle(cornerRadius: 2)
                .fill(theme.muted.color.opacity(0.5))
                .frame(width: 36, height: 4)
            Spacer()
        }
        .padding(.vertical, 10)
    }
}

struct SideSheetView: View {
    @ObservedObject var model: ReaderModel
    let theme: ReaderTheme
    let t: UiStrings

    var body: some View {
        let tab = model.book == nil ? 2 : model.sideTab
        let data = model.sideEntries(tab: tab, t: t)
        let titles = [t.tabContents, t.tabBookmarks, t.tabRecent]
        VStack(spacing: 0) {
            SheetHandle(theme: theme)
            VStack(spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { i in
                            let selectedTab = (i == tab)
                            let tabBg: Color = selectedTab ? theme.barText.color.opacity(0.14) : Color.clear
                            Button(action: { model.sideTab = i }) {
                                Text(titles[i])
                                    .font(.system(size: 14, weight: selectedTab ? .bold : .regular))
                                    .foregroundColor(theme.barText.color)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(tabBg)
                                    .cornerRadius(5)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                if data.entries.isEmpty {
                    Text(data.emptyText)
                        .font(.system(size: 14))
                        .foregroundColor(theme.barText.color.opacity(0.75))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .padding(.bottom, 24)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(0..<data.entries.count, id: \.self) { idx in
                                let e = data.entries[idx]
                                let selected = tab == 0 && e.offset >= 0 && idx == data.selectedOffset
                                Button(action: {
                                    model.sideOpen = false
                                    if let rec = e.record {
                                        model.openRecord(rec)
                                    } else if e.offset >= 0 {
                                        model.goToOffset(e.offset)
                                    }
                                }) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(e.label.isEmpty ? " " : e.label)
                                            .font(.system(size: 14))
                                            .foregroundColor(theme.barText.color)
                                            .lineLimit(1)
                                        if !e.sub.isEmpty {
                                            Text(e.sub)
                                                .font(.system(size: 11.5))
                                                .foregroundColor(theme.barText.color.opacity(0.7))
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(selected ? theme.barText.color.opacity(0.14) : Color.clear)
                                    .cornerRadius(5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 440)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .background(theme.bar.color)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct BarTextButton: View {
    let text: String
    let label: String?
    let theme: ReaderTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 14))
                .foregroundColor(theme.barText.color)
                .lineLimit(1)
                .frame(minWidth: 40, minHeight: 34)
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? text)
    }
}

struct OptionRow: View {
    let text: String
    let theme: ReaderTheme
    let hint: String?
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundColor(theme.barText.color)
                if let hint = hint {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundColor(theme.barText.color.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.barText.color.opacity(0.18), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .padding(.vertical, 2)
    }
}

struct SettingsSheetView: View {
    @ObservedObject var model: ReaderModel
    let theme: ReaderTheme
    let t: UiStrings
    @State private var encExpanded = false

    var body: some View {
        let rec = model.currentRecord
        let hasBook = model.book != nil
        let encName: String = {
            if let b = model.book, let r = rec {
                return r.codePage == 0 ? b.encodingName : t.encodingLabel(r.codePage)
            }
            return ""
        }()
        let joinMode = rec?.joinMode ?? 0
        let joinLabel: String = joinMode == 1 ? t.joinOn : (joinMode == 2 ? t.joinOff : t.joinAuto)
        let choices = t.encodingChoices

        VStack(spacing: 0) {
            SheetHandle(theme: theme)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.settingsTitle)
                        .font(.system(size: 16, design: .serif))
                        .foregroundColor(theme.barText.color)
                        .padding(.bottom, 2)

                    caption(t.pageColor)
                    HStack(spacing: 6) {
                        ForEach(READER_THEMES, id: \.id) { th in
                            let isSelected = (th.id == model.themeName)
                            let border: Color = isSelected ? theme.accent.color : theme.bar.color.mixed(with: theme.barText, 0.2).color
                            Button(action: { model.setTheme(th.id) }) {
                                Text(t.themeName(th.id))
                                    .font(.system(size: 12))
                                    .foregroundColor(th.ink.color)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(th.paper.color)
                                    .cornerRadius(5)
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(border, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 0) {
                        Text(t.textSize).font(.system(size: 14)).foregroundColor(theme.barText.color)
                        Spacer()
                        BarTextButton(text: "A−", label: t.cdSizeDown, theme: theme, action: { model.changeSize(by: -1) })
                        Text("\(Int(model.fontSize.rounded()))")
                            .font(.system(size: 14))
                            .foregroundColor(theme.barText.color)
                            .frame(width: 44)
                            .multilineTextAlignment(.center)
                        BarTextButton(text: "A+", label: t.cdSizeUp, theme: theme, action: { model.changeSize(by: 1) })
                    }
                    .padding(.top, 12)

                    HStack(spacing: 0) {
                        Text(t.lineSpacing).font(.system(size: 14)).foregroundColor(theme.barText.color)
                        Spacer()
                        BarTextButton(text: "−", label: nil, theme: theme, action: { model.changeSpacing(by: -0.1) })
                        Text(formatSpacing(model.spacing))
                            .font(.system(size: 14))
                            .foregroundColor(theme.barText.color)
                            .frame(width: 44)
                            .multilineTextAlignment(.center)
                        BarTextButton(text: "+", label: nil, theme: theme, action: { model.changeSpacing(by: 0.1) })
                    }

                    caption(t.font)
                    HStack(spacing: 6) {
                        ForEach(["Serif", "Sans", "Monospace"], id: \.self) { fid in
                            let isSelected = (fid == model.fontName)
                            let bg: Color = isSelected ? theme.barText.color.opacity(0.14) : Color.clear
                            let border: Color = isSelected ? theme.accent.color : theme.barText.color.opacity(0.2)
                            Button(action: { model.setFont(fid) }) {
                                Text(t.fontName(fid))
                                    .font(fontFor(fid, size: 14))
                                    .foregroundColor(theme.barText.color)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(bg)
                                    .cornerRadius(5)
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    caption(t.options)
                    OptionRow(text: model.twoPagesPref ? t.twoPagesOn : t.twoPagesOff, theme: theme, hint: nil, enabled: true) { model.twoPagesPref.toggle() }
                    OptionRow(text: model.animatePref ? t.animateOn : t.animateOff, theme: theme, hint: nil, enabled: true) { model.animatePref.toggle() }
                    OptionRow(text: joinLabel, theme: theme, hint: t.cdJoinHint, enabled: hasBook) { model.cycleJoin() }
                    OptionRow(text: t.encodingValue(name: encName), theme: theme, hint: t.cdEncodingHint, enabled: hasBook) {
                        withAnimation(.easeInOut(duration: 0.15)) { encExpanded.toggle() }
                    }
                    if encExpanded {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(0..<choices.count, id: \.self) { idx in
                                let choice = choices[idx]
                                Button(action: {
                                    model.setEncoding(choice.0)
                                    withAnimation(.easeInOut(duration: 0.15)) { encExpanded = false }
                                }) {
                                    Text((choice.0 == (rec?.codePage ?? 0) ? "✓ " : "") + choice.1)
                                        .font(.system(size: 14))
                                        .foregroundColor(theme.barText.color)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                        .background(theme.barText.color.opacity(0.08))
                        .cornerRadius(5)
                    }

                    caption(t.language)
                    HStack(spacing: 6) {
                        ForEach(["system", "en", "ko"], id: \.self) { lid in
                            let isSelected = (lid == model.languagePref)
                            let bg: Color = isSelected ? theme.barText.color.opacity(0.14) : Color.clear
                            let border: Color = isSelected ? theme.accent.color : theme.barText.color.opacity(0.2)
                            Button(action: { model.languagePref = lid }) {
                                Text(t.languageLabel(lid))
                                    .font(.system(size: 14))
                                    .foregroundColor(theme.barText.color)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(bg)
                                    .cornerRadius(5)
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .frame(maxHeight: 560)
        }
        .background(theme.bar.color)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(theme.barText.color.opacity(0.75))
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}
