import SwiftUI
import WebKit

/// 通用 WKWebView 包装
struct WebView: UIViewRepresentable {
    let url: URL
    var onFinish: ((WKWebView) -> Void)? = nil
    var onProgress: ((Double) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear

        context.coordinator.observe(wv)
        wv.load(URLRequest(url: url))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: WebView
        private var obs: NSKeyValueObservation?

        init(_ parent: WebView) { self.parent = parent }

        func observe(_ wv: WKWebView) {
            obs = wv.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
                let p = web.estimatedProgress
                DispatchQueue.main.async { self?.parent.onProgress?(p) }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onFinish?(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.onFinish?(webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            parent.onFinish?(webView)
        }
    }
}

/// 过盾页：打开站点首页，让 DDoS-Guard 的 JS 跑完，然后把 cookie 交给 URLSession。
struct ChallengeView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var progress: Double = 0
    @State private var harvested: Int = 0
    @State private var note: String = "等页面正常显示出站点内容后，点右上角「完成」。"
    @State private var reloadToken = UUID()

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                VStack(spacing: 0) {
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 2)
                        GeometryReader { geo in
                            Rectangle()
                                .fill(Palette.accent)
                                .frame(width: geo.size.width * progress, height: 2)
                        }
                        .frame(height: 2)
                    }

                    WebView(url: URL(string: AnnasClient.shared.base + "/")!,
                            onFinish: { web in
                                harvest(web)
                            },
                            onProgress: { p in
                                progress = p
                            })
                        .id(reloadToken)
                }

                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: harvested > 0 ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                            .foregroundStyle(harvested > 0 ? Palette.good : Palette.muted)
                        Text(harvested > 0 ? "已获取 \(harvested) 个 cookie" : note)
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 0.6))
                    .padding(.bottom, 18)
                }
            }
            .navigationTitle("人机校验")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        reloadToken = UUID()
                        progress = 0
                        harvested = 0
                        note = "等页面正常显示出站点内容后，点右上角「完成」。"
                    } label: {
                        Image(systemName: "arrow.clockwise").foregroundStyle(Palette.muted)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        Haptic.tap(.medium)
                        CookieJar.harvest(from: .default()) { _ in
                            state.refreshSession()
                            Task { await state.refreshReach() }
                        }
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.accent)
                }
            }
        }
    }

    private func harvest(_ web: WKWebView) {
        CookieJar.harvest(from: .default()) { cookies in
            harvested = cookies.count
            if cookies.contains(where: { $0.name.hasPrefix("aa_") }) {
                note = "已拿到会话，可以关闭了。"
            } else {
                note = "等页面正常显示出站点内容后，点右上角「完成」。"
            }
        }
    }
}
