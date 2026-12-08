import SwiftUI

@MainActor
final class SearchModel: ObservableObject {
    @Published var query: String = ""
    @Published var results: [BookResult] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var error: String?
    @Published var needsChallenge = false
    @Published var page = 1
    @Published var didSearch = false
    @Published var filters = SearchFilters()
    @Published var source: BookSource = .annas

    private var lastQuery: String = ""

    var canLoadMore: Bool { !results.isEmpty && !isLoadingMore }
    var hasResults: Bool { !results.isEmpty }

    /// 统一入口：安娜走 HTML 抓取，其余走公开接口 / Z-Library
    func fetch(_ q: String, page: Int, app: AppState) async throws -> [BookResult] {
        switch source {
        case .annas:
            return try await AnnasClient.shared.search(query: q, page: page, filters: filters)
        case .gutenberg:
            return try await PublicSources.gutenberg(q, page: page, language: filters.language)
        case .openlibrary:
            return try await PublicSources.openLibrary(q, page: page, language: filters.language)
        case .archive:
            return try await PublicSources.archive(q, page: page, language: filters.language)
        case .zlibrary:
            let (hits, blocked) = try await PublicSources.zlibrary(q, page: page, config: app.zl)
            if blocked { throw AnnasError.challenge }
            return hits
        }
    }

    func search(_ text: String? = nil, app: AppState) async {
        let q = (text ?? query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        lastQuery = q
        page = 1
        isLoading = true
        error = nil
        needsChallenge = false
        do {
            let r = try await fetch(q, page: 1, app: app)
            withAnimation(Motion.soft) { results = r }
            didSearch = true
            if r.isEmpty { error = "没有结果，换个关键词或换一个书源" }
        } catch {
            withAnimation(Motion.quick) { results = [] }
            didSearch = true
            handle(error)
        }
        isLoading = false
    }

    func loadMoreIfNeeded(current item: BookResult, app: AppState) async {
        guard canLoadMore, item.id == results.last?.id else { return }
        isLoadingMore = true
        page += 1
        do {
            let r = try await fetch(lastQuery, page: page, app: app)
            let known = Set(results.map(\.id))
            let fresh = r.filter { !known.contains($0.id) }
            if fresh.isEmpty { page -= 1 } else { results.append(contentsOf: fresh) }
        } catch {
            page -= 1
            handle(error)
        }
        isLoadingMore = false
    }

    func switchSource(_ next: BookSource, app: AppState) {
        guard next != source else { return }
        source = next
        results = []
        error = nil
        didSearch = false
        page = 1
        if !lastQuery.isEmpty {
            Task { await search(lastQuery, app: app) }
        }
    }

    private func handle(_ error: Error) {
        if case AnnasError.challenge = error { needsChallenge = true }
        self.error = error.localizedDescription
    }
}

struct SearchView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var model = SearchModel()
    @FocusState private var focused: Bool
    @State private var showFilters = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        title
                        sourceStrip
                            .padding(.top, 14)
                        searchField
                            .padding(.top, 12)
                        content
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 110)
                }
                .scrollDismissesKeyboard(.immediately)
            }
            .navigationBarHidden(true)
            .navigationDestination(for: BookResult.self) { book in
                DetailView(book: book)
            }
            .sheet(isPresented: $showFilters) {
                FilterSheet(filters: $model.filters) {
                    Task { await model.search(app: state) }
                }
                .presentationDetents([.height(360)])
                .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - 标题

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("安娜书架")
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .foregroundStyle(Palette.paper)
                    .kerning(0.5)
                Spacer()
                Button {
                    Task { await state.refreshReach() }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(dotColor).frame(width: 5, height: 5)
                        Text(reachLabel)
                            .font(.system(size: 10, design: .rounded))
                            .foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                }
                .buttonStyle(PressableStyle(scale: 0.94, event: .select))
                .glassCapsule(padding: 0)
            }

            Text(sourceSubtitle)
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Palette.muted.opacity(0.85))
                .kerning(0.4)
        }
        .padding(.top, 12)
    }

    private var sourceSubtitle: String {
        switch model.source {
        case .annas: return "Anna's Archive · 5,000 万册全文检索"
        case .gutenberg: return "Project Gutenberg · 7.5 万本公共领域经典"
        case .openlibrary: return "Open Library · 可借可下，链到档案馆"
        case .archive: return "Internet Archive · 千万级扫描本"
        case .zlibrary: return state.zl.normalizedDomain.isEmpty
            ? "Z-Library · 需在设置里填个人域名"
            : "Z-Library · \(state.zl.normalizedDomain)"
        }
    }

    // MARK: - 书源

    private var emptyHint: String {
        switch model.source {
        case .annas: return "输入书名、作者或 ISBN。结果来自 Anna's Archive，文件下载到本机。"
        case .gutenberg: return "古登堡只收公共领域：莎士比亚、简·奥斯汀、凡尔纳这类经典最全。"
        case .openlibrary: return "Open Library 覆盖广，可“公开下载”的条目会直接给链接，其余跳到档案馆借阅。"
        case .archive: return "档案馆按扫描本检索，外文书命中率高于中文书。"
        case .zlibrary: return state.zl.normalizedDomain.isEmpty
            ? "先在「设置」里填 Z-Library 的个人域名和登录 cookie。"
            : "书名或 ISBN 都行；中文书用简体书名命中更高。"
        }
    }

    private var sourceStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BookSource.allCases) { s in
                    Button {
                        Haptic.select()
                        model.switchSource(s, app: state)
                    } label: {
                        Text(s.short)
                            .font(.system(size: 12, weight: model.source == s ? .semibold : .regular))
                            .foregroundStyle(model.source == s ? Palette.ink : Palette.muted)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background {
                                if model.source == s {
                                    Capsule().fill(Palette.accent)
                                }
                            }
                            .overlay {
                                if model.source != s {
                                    Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                                }
                            }
                    }
                    .buttonStyle(PressableStyle(scale: 0.93, event: .select))
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.horizontal, -18)
    }

    private var dotColor: Color {
        switch state.reach {
        case .ok: return Palette.good
        case .blocked: return Palette.bad
        case .offline: return Palette.muted
        case .unknown: return Palette.accent
        }
    }

    private var reachLabel: String {
        switch state.reach {
        case .ok: return "在线"
        case .blocked: return "需校验"
        case .offline: return "离线"
        case .unknown: return "检测中"
        }
    }

    // MARK: - 搜索框

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(focused ? Palette.accent : Palette.muted)

            TextField("书名、作者或 ISBN", text: $model.query)
                .focused($focused)
                .font(.system(size: 15, design: .rounded))
                .foregroundStyle(Palette.paper)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { fire() }

            if model.isLoading {
                ProgressView().scaleEffect(0.7).tint(Palette.accent)
            } else if !model.query.isEmpty {
                Button {
                    Haptic.select()
                    model.query = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.muted)
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }

            Divider().frame(height: 18).overlay(Palette.hairline)

            Button {
                showFilters = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(model.filters.isEmpty ? Palette.muted : Palette.accent)
            }
            .buttonStyle(PressableStyle(scale: 0.9, event: .select))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .glass(radius: 18, padding: 0, tint: focused ? Palette.accent : nil)
        .animation(Motion.quick, value: focused)
        .animation(Motion.quick, value: model.query.isEmpty)
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        if model.needsChallenge {
            challengeBlock
        } else if let err = model.error, !model.hasResults, !model.isLoading {
            errorBlock(err)
        } else if !model.hasResults {
            if model.isLoading {
                loadingBlock
            } else {
                EmptyStateView(icon: "book.closed",
                               title: model.didSearch ? "没有找到" : "搜一本书",
                               message: model.didSearch
                               ? "换个关键词试试；中文书用简体书名，外文书加作者姓氏更准。"
                               : emptyHint)
                    .padding(.top, 40)
            }
        } else {
            list
        }
    }

    private var loadingBlock: some View {
        HStack(spacing: 9) {
            ProgressView().scaleEffect(0.75).tint(Palette.accent)
            Text("检索中…")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 52)
    }

    private var list: some View {
        LazyVStack(spacing: 9) {
            HStack {
                Text("\(model.results.count) 个结果")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Palette.muted.opacity(0.8))
                Spacer()
                if !model.filters.isEmpty {
                    Text("已筛选")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 2)

            ForEach(model.results) { book in
                NavigationLink(value: book) {
                    BookRow(book: book)
                }
                .buttonStyle(PressableStyle(scale: 0.985, event: .tap))
                .task { await model.loadMoreIfNeeded(current: book, app: state) }
            }

            if model.isLoadingMore {
                ProgressView().tint(Palette.accent).padding(.vertical, 16)
            }
        }
    }

    private var challengeBlock: some View {
        VStack(spacing: 16) {
            EmptyStateView(icon: "hand.raised.slash",
                           title: "需要过一次人机校验",
                           message: "站点用 DDoS-Guard 拦匿名请求。打开内置浏览器把校验跑完，之后就能正常搜索。会员密钥也可以直接登录。")
            Button {
                Haptic.pop()
                state.showChallenge = true
            } label: {
                Text("打开内置浏览器")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(PressableStyle(scale: 0.98, event: .pop))
            .glassStrong(radius: 16, padding: 0, tint: Palette.accent)
            .padding(.horizontal, 10)
        }
        .padding(.top, 26)
    }

    private func errorBlock(_ message: String) -> some View {
        VStack(spacing: 14) {
            EmptyStateView(icon: "exclamationmark.triangle",
                           title: "出错了",
                           message: message,
                           action: ("重试", { fire() }))
            if state.reach == .blocked {
                Button {
                    Haptic.pop()
                    state.showChallenge = true
                } label: {
                    Text("过盾")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.accent)
                }
                .buttonStyle(PressableStyle(scale: 0.96, event: .select))
            }
        }
        .padding(.top, 24)
    }

    @MainActor private func fire() {
        focused = false
        Haptic.pop()
        Task { await model.search(app: state) }
    }
}

// MARK: - 行

struct BookRow: View {
    let book: BookResult

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            cover

            VStack(alignment: .leading, spacing: 5) {
                Text(book.title)
                    .font(.system(size: 14.5, weight: .semibold, design: .serif))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if !book.subtitle.isEmpty {
                    Text(book.subtitle)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }

                HStack(spacing: 4) {
                    if !book.format.isEmpty { TagChip(text: book.format, tint: Palette.accent) }
                    if !book.size.isEmpty { TagChip(text: book.size) }
                    if !book.language.isEmpty { TagChip(text: book.language) }
                    if !book.year.isEmpty { TagChip(text: book.year) }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .glass(radius: 16, padding: 11)
    }

    private var cover: some View {
        Group {
            if let url = book.coverURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img): img.resizable().aspectRatio(contentMode: .fill)
                    case .failure: placeholder
                    default:
                        ZStack { Palette.ink; ProgressView().scaleEffect(0.55).tint(Palette.muted) }
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 44, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color.white.opacity(0.11), Color.white.opacity(0.03)],
                           startPoint: .top, endPoint: .bottom)
            Image(systemName: "book.closed")
                .font(.system(size: 14, weight: .ultraLight))
                .foregroundStyle(Palette.muted)
        }
    }
}

// MARK: - 筛选面板

struct FilterSheet: View {
    @Binding var filters: SearchFilters
    var onApply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("筛选")
                    .font(.system(size: 17, weight: .semibold, design: .serif))
                    .foregroundStyle(Palette.paper)
                Spacer()
                Button("完成") {
                    Haptic.pop()
                    dismiss()
                    onApply()
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.accent)
            }
            .padding(.top, 18)

            group("格式", options: FilterOptions.formats, selection: $filters.ext)
            group("语言", options: FilterOptions.languages, selection: $filters.language)
            group("排序", options: FilterOptions.sorts, selection: $filters.sort)

            Spacer(minLength: 0)

            Button {
                Haptic.toggle()
                filters = SearchFilters()
            } label: {
                Text("清空筛选")
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundStyle(Palette.muted)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 20)
    }

    private func group(_ title: String, options: [(String, String)], selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.muted)
                .kerning(1.1)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(options, id: \.0) { opt in
                        let active = selection.wrappedValue == opt.0
                        Button {
                            Haptic.select()
                            withAnimation(Motion.quick) { selection.wrappedValue = opt.0 }
                        } label: {
                            Text(opt.1)
                                .font(.system(size: 12, weight: active ? .semibold : .regular, design: .rounded))
                                .foregroundStyle(active ? Palette.ink : Palette.paper.opacity(0.8))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background {
                                    Capsule().fill(active ? Palette.accent : Color.white.opacity(0.06))
                                }
                        }
                        .buttonStyle(PressableStyle(scale: 0.94, event: .select))
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }
}
