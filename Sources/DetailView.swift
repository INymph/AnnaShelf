import SwiftUI
import UIKit

@MainActor
final class DetailModel: ObservableObject {
    @Published var detail: BookDetail?
    @Published var downloads: Int?
    @Published var isLoading = false
    @Published var error: String?
    @Published var needsChallenge = false
    @Published var busy = false
    @Published var resolvedFast = false

    func load(_ book: BookResult) async {
        isLoading = true
        error = nil

        // 公开书源没有 MD5 页，直接拿结果里带的链接；档案馆再补一次文件清单
        if book.source != .annas {
            var links: [URL] = []
            if let d = book.direct { links.append(d) }
            if book.source == .archive,
               let extra = try? await PublicSources.archiveFiles(book.md5) {
                links.append(contentsOf: extra.filter { $0 != book.direct })
            }
            if links.isEmpty, let p = book.page { links.append(p) }
            detail = BookDetail(md5: book.md5,
                                title: book.title,
                                author: book.author,
                                publisher: book.publisher,
                                year: book.year,
                                language: book.language,
                                pages: "",
                                isbn: "",
                                description: "",
                                coverURL: book.coverURL,
                                slowLinks: links,
                                fastLink: nil,
                                rawTitle: book.title)
            downloads = book.downloads
            if links.isEmpty { error = "这个条目没有可下载的文件，可试试点右上角打开来源页" }
            isLoading = false
            return
        }

        do {
            detail = try await AnnasClient.shared.detail(md5: book.md5)
        } catch {
            if case AnnasError.challenge = error { needsChallenge = true }
            self.error = error.localizedDescription
        }
        isLoading = false
        downloads = await AnnasClient.shared.downloadsCount(md5: book.md5)
    }
}

struct DetailView: View {
    let book: BookResult
    @EnvironmentObject private var state: AppState
    @StateObject private var model = DetailModel()
    @State private var flash: String?

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    primaryAction
                    if let d = model.detail, !d.description.isEmpty { descriptionBlock(d) }
                    infoBlock
                    if let err = model.error, !model.needsChallenge { errorNote(err) }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        let link = book.page?.absoluteString
                            ?? (AnnasClient.shared.base + "/md5/" + book.md5)
                        UIPasteboard.general.string = link
                        Haptic.toggle(); note("链接已复制")
                    } label: { Label("复制页面链接", systemImage: "doc.on.doc") }

                    if book.source == .annas {
                        Button {
                            UIPasteboard.general.string = book.md5
                            Haptic.toggle(); note("MD5 已复制")
                        } label: { Label("复制 MD5", systemImage: "number") }
                    }

                    if let link = (book.source == .annas ? model.detail?.slowLinks.first : book.page) {
                        Button { UIApplication.shared.open(link) } label: {
                            Label("在浏览器中打开", systemImage: "safari")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let t = flash {
                Text(t)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.paper)
                    .padding(.horizontal, 15).padding(.vertical, 9)
                    .glassCapsule(padding: 0, strong: true)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task { await model.load(book) }
    }

    // MARK: - 头部

    private var hero: some View {
        HStack(alignment: .top, spacing: 15) {
            cover
            VStack(alignment: .leading, spacing: 8) {
                Text(book.title)
                    .font(.system(size: 19, weight: .semibold, design: .serif))
                    .foregroundStyle(Palette.paper)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                if !book.subtitle.isEmpty {
                    Text(book.subtitle)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 4) {
                    if !book.format.isEmpty { TagChip(text: book.format, tint: Palette.accent) }
                    if !book.size.isEmpty { TagChip(text: book.size) }
                    if !book.language.isEmpty { TagChip(text: book.language) }
                    if !book.year.isEmpty { TagChip(text: book.year) }
                }

                if let n = model.downloads {
                    Text("\(n) 次下载")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Palette.muted.opacity(0.85))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private var cover: some View {
        Group {
            if let url = book.coverURL {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        coverPlaceholder
                    }
                }
            } else {
                coverPlaceholder
            }
        }
        .frame(width: 96, height: 138)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.06)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.8
                )
        }
        .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
    }

    private var coverPlaceholder: some View {
        ZStack {
            LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.03)],
                           startPoint: .top, endPoint: .bottom)
            Image(systemName: "book.closed")
                .font(.system(size: 24, weight: .ultraLight))
                .foregroundStyle(Palette.muted)
        }
    }

    // MARK: - 主操作

    private var actionLabel: String {
        if book.source != .annas {
            return book.direct != nil ? "下载 EPUB" : "打开来源页"
        }
        return state.hasKey ? "快速下载" : "下载"
    }

    private var primaryAction: some View {
        VStack(spacing: 9) {
            Button {
                startDownload()
            } label: {
                HStack(spacing: 8) {
                    if model.busy {
                        ProgressView().scaleEffect(0.75).tint(Palette.ink)
                    } else {
                        Image(systemName: state.hasKey ? "bolt.fill" : "arrow.down")
                            .font(.system(size: 13, weight: .bold))
                    }
                    Text(model.busy ? "解析中…" : actionLabel)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
            }
            .buttonStyle(PressableStyle(scale: 0.98, event: .pop))
            .glassStrong(radius: 17, padding: 0, tint: Palette.accent)
            .disabled(model.busy || (!state.hasKey && book.source == .annas && model.detail?.slowLinks.isEmpty == true))

            if book.source != .annas {
                Text(book.source == .gutenberg
                     ? "公共领域作品，可直接下载 EPUB"
                     : (book.source == .zlibrary ? "来自你配置的 Z-Library 个人域名" : "链接来自源站，速度取决于对方服务器"))
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Palette.muted.opacity(0.85))
                    .multilineTextAlignment(.center)
            } else if model.needsChallenge {
                Button {
                    Haptic.pop()
                    state.showChallenge = true
                } label: {
                    Text("需要过人机校验 · 点此打开")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Palette.accent)
                }
                .buttonStyle(PressableStyle(scale: 0.97, event: .select))
            } else if !state.hasKey {
                Text("未配置会员密钥，走免费线路；在设置里填入密钥可走直链")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Palette.muted.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 4)
    }

    private func descriptionBlock(_ d: BookDetail) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionHeader(title: "简介")
            Text(d.description)
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(Palette.paper.opacity(0.84))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .glass(radius: 16, padding: 15)
    }

    private var infoBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "信息")
            if let d = model.detail {
                row(book.source == .annas ? "MD5" : "编号", d.md5)
                if !d.publisher.isEmpty { row("出版社", d.publisher) }
                if !d.year.isEmpty { row("年份", d.year) }
                if !d.language.isEmpty { row("语言", d.language) }
                if !d.pages.isEmpty { row("页数", d.pages) }
                if !d.isbn.isEmpty { row("ISBN", d.isbn) }
            } else {
                row("MD5", book.md5)
            }
        }
        .glass(radius: 16, padding: 15)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(k)
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Palette.muted)
                .frame(width: 52, alignment: .leading)
            Text(v)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Palette.paper.opacity(0.86))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func errorNote(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 11.5, design: .rounded))
            .foregroundStyle(Palette.bad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(radius: 14, padding: 13)
    }

    // MARK: - 动作

    @MainActor private func startDownload() {
        guard !model.busy else { return }

        // 公开书源：直接下结果里给的直链
        if book.source != .annas {
            if let direct = book.direct {
                state.downloads.enqueue(url: direct, title: book.title, md5: book.md5,
                                        suggestedName: suggestedName())
                note("已加入下载队列")
                Haptic.notify(true)
            } else if let first = model.detail?.slowLinks.first {
                state.downloads.enqueue(url: first, title: book.title, md5: book.md5,
                                        suggestedName: suggestedName())
                note("已加入下载队列")
                Haptic.notify(true)
            } else if let page = book.page {
                Haptic.pop()
                UIApplication.shared.open(page)
            } else {
                note("没有可下载的文件")
                Haptic.notify(false)
            }
            return
        }

        if state.hasKey {
            model.busy = true
            Task {
                do {
                    let url = try await AnnasClient.shared.fastDownloadURL(md5: book.md5, key: state.accountKey)
                    state.downloads.enqueue(url: url, title: book.title, md5: book.md5,
                                            suggestedName: suggestedName())
                    note("已加入下载队列")
                    Haptic.notify(true)
                } catch {
                    // 快速失败就退回免费线路
                    if let slow = model.detail?.slowLinks.first {
                        state.downloads.enqueue(url: slow, title: book.title, md5: book.md5,
                                                suggestedName: suggestedName())
                        note("直链不可用，已改用免费线路")
                        HapticEngine.shared.play(.warning)
                    } else {
                        note(error.localizedDescription)
                        Haptic.notify(false)
                    }
                }
                model.busy = false
            }
        } else if let slow = model.detail?.slowLinks.first {
            state.downloads.enqueue(url: slow, title: book.title, md5: book.md5,
                                    suggestedName: suggestedName())
            note("已加入下载队列")
            Haptic.notify(true)
        } else {
            note("还没拿到下载地址")
            Haptic.notify(false)
        }
    }

    private func suggestedName() -> String {
        let base = book.title.replacingOccurrences(of: "/", with: "-")
        let ext = book.format.isEmpty ? "epub" : book.format.lowercased()
        return "\(base).\(ext)"
    }

    @MainActor private func note(_ text: String) {
        withAnimation(Motion.soft) { flash = text }
        let captured = text
        Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            if flash == captured { withAnimation(Motion.soft) { flash = nil } }
        }
    }
}
