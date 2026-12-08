import SwiftUI
import UIKit

struct DownloadsView: View {
    @EnvironmentObject private var state: AppState
    @State private var preview: URL?

    private var downloads: DownloadManager { state.downloads }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                if downloads.jobs.isEmpty {
                    VStack {
                        Spacer()
                        EmptyStateView(icon: "tray",
                                       title: "还没有下载",
                                       message: "搜到书以后点「开始下载」，文件会存进本机的「安娜书架/Books」目录，可在「文件」App 里找到。")
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                } else {
                    List {
                        ForEach(downloads.jobs) { job in
                            row(job)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("下载")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            openFolder()
                        } label: { Label("打开 Books 文件夹", systemImage: "folder") }
                        Button(role: .destructive) {
                            Haptic.tap()
                            downloads.clearFinished()
                        } label: { Label("清除已完成", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(Palette.muted)
                    }
                }
            }
            .sheet(item: Binding(
                get: { preview.map(PreviewItem.init) },
                set: { preview = $0?.url }
            )) { item in
                ShareSheet(url: item.url)
            }
        }
    }

    private func row(_ job: DownloadJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: icon(job.state))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint(job.state))
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text(job.title)
                        .font(.system(size: 13.5, weight: .semibold, design: .serif))
                        .foregroundStyle(Palette.paper)
                        .lineLimit(2)
                    Text(subtitle(job))
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)

                if case .running = job.state {
                    Button {
                        Haptic.tap()
                        downloads.cancel(job)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Palette.muted.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }

            if case .running(let p) = job.state {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(Palette.accent)
                            .frame(width: max(3, geo.size.width * p))
                    }
                }
                .frame(height: 4)
            }
        }
        .glass(radius: 14, padding: 11)
        .contentShape(Rectangle())
        .onTapGesture {
            if case .finished(let url) = job.state {
                Haptic.tap()
                preview = url
            }
        }
        .contextMenu {
            if case .finished(let url) = job.state {
                Button { preview = url } label: { Label("预览 / 分享", systemImage: "square.and.arrow.up") }
                Button {
                    UIPasteboard.general.string = url.lastPathComponent
                    Haptic.tap()
                } label: { Label("复制文件名", systemImage: "doc.on.doc") }
            }
            Button(role: .destructive) {
                downloads.remove(job)
            } label: { Label("移除", systemImage: "trash") }
        }
    }

    private func icon(_ s: DownloadState) -> String {
        switch s {
        case .waiting: return "clock"
        case .running: return "arrow.down"
        case .finished: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private func tint(_ s: DownloadState) -> Color {
        switch s {
        case .waiting: return Palette.muted
        case .running: return Palette.accent
        case .finished: return Palette.good
        case .failed: return Palette.bad
        }
    }

    private func subtitle(_ job: DownloadJob) -> String {
        switch job.state {
        case .waiting:
            return "等待中"
        case .running(let p):
            let done = ByteCountFormatter.string(fromByteCount: job.writtenBytes, countStyle: .file)
            let total = job.totalBytes > 0 ? ByteCountFormatter.string(fromByteCount: job.totalBytes, countStyle: .file) : "未知大小"
            return "\(Int(p * 100))% · \(done) / \(total)"
        case .finished:
            return job.fileName
        case .failed(let msg):
            return msg
        }
    }

    @MainActor private func openFolder() {
        Haptic.tap()
        UIApplication.shared.open(downloads.booksDir)
    }
}

private struct PreviewItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
