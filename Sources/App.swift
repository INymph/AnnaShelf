import SwiftUI
import UIKit

@main
struct AnnaShelfApp: App {
    @StateObject private var state = AppState()

    init() {
        UITextField.appearance().tintColor = UIColor(Palette.accent)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
                .task { await state.bootstrap() }
        }
    }
}

@MainActor
final class AppState: ObservableObject {

    enum Reach: Equatable { case unknown, ok, blocked, offline }

    @Published var mirror: Mirror {
        didSet {
            UserDefaults.standard.set(mirror.rawValue, forKey: "mirror")
            AnnasClient.shared.setMirror(mirror)
            CookieJar.shared.setMirror(mirror)
            reach = .unknown
        }
    }
    @Published var accountKey: String {
        didSet { UserDefaults.standard.set(accountKey, forKey: "accountKey") }
    }
    @Published var zl: ZLConfig {
        didSet {
            UserDefaults.standard.set(zl.domain, forKey: "zlDomain")
            UserDefaults.standard.set(zl.cookie, forKey: "zlCookie")
        }
    }
    @Published var reach: Reach = .unknown
    @Published var lastStatus: Int = 0
    @Published var sessionNames: [String] = []
    @Published var showChallenge = false
    @Published var toast: String?

    let downloads = DownloadManager()

    init() {
        let saved = UserDefaults.standard.string(forKey: "mirror") ?? Mirror.gl.rawValue
        mirror = Mirror(rawValue: saved) ?? .gl
        accountKey = UserDefaults.standard.string(forKey: "accountKey") ?? ""
        zl = ZLConfig(domain: UserDefaults.standard.string(forKey: "zlDomain") ?? "",
                      cookie: UserDefaults.standard.string(forKey: "zlCookie") ?? "")
        AnnasClient.shared.setMirror(mirror)
        CookieJar.shared.setMirror(mirror)
    }

    var hasKey: Bool { !accountKey.trimmingCharacters(in: .whitespaces).isEmpty }
    var sessionLabel: String? { sessionNames.isEmpty ? nil : "已登录" }

    func bootstrap() async {
        await refreshReach()
        refreshSession()
        if hasKey && reach == .ok && sessionNames.isEmpty {
            try? await AnnasClient.shared.login(key: accountKey)
            refreshSession()
        }
    }

    func refreshSession() { sessionNames = CookieJar.shared.sessionNames() }

    func refreshReach() async {
        reach = .unknown
        let r = await AnnasClient.shared.probe()
        lastStatus = r.status
        if r.ok { reach = .ok }
        else if r.status == 0 { reach = .offline }
        else { reach = .blocked }
    }

    func login() async {
        do {
            let names = try await AnnasClient.shared.login(key: accountKey)
            sessionNames = names
            reach = .ok
            show("已登录")
            Haptic.notify(true)
        } catch {
            show(error.localizedDescription)
            Haptic.notify(false)
        }
    }

    func logout() {
        CookieJar.shared.clear()
        sessionNames = []
        show("已退出登录")
        Haptic.toggle()
    }

    func show(_ text: String) {
        withAnimation(Motion.soft) { toast = text }
        let captured = text
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if toast == captured { withAnimation(Motion.soft) { toast = nil } }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @State private var tab: Int = 0
    @Namespace private var pill

    var body: some View {
        ZStack(alignment: .bottom) {
            AppBackground()

            // 三个页面常驻挂载，切换只改透明度 —— 切页零重建、搜索结果不丢
            ZStack {
                SearchView().opacity(tab == 0 ? 1 : 0).allowsHitTesting(tab == 0)
                DownloadsView().opacity(tab == 1 ? 1 : 0).allowsHitTesting(tab == 1)
                SettingsView().opacity(tab == 2 ? 1 : 0).allowsHitTesting(tab == 2)
            }

            tabBar
                .padding(.horizontal, 56)
                .padding(.bottom, 6)
        }
        .sheet(isPresented: $state.showChallenge) {
            ChallengeView().environmentObject(state)
        }
        .overlay(alignment: .top) {
            if let t = state.toast {
                Text(t)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.paper)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassCapsule(padding: 0, strong: true)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            item(0, "magnifyingglass", "检索")
            item(1, "arrow.down", "下载")
            item(2, "circle.grid.2x2", "设置")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .glassCapsule(padding: 0, strong: true)
    }

    private func item(_ index: Int, _ icon: String, _ label: String) -> some View {
        Button {
            guard tab != index else { return }
            Haptic.select()
            withAnimation(Motion.snappy) { tab = index }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: tab == index ? .semibold : .regular))
                    .symbolVariant(tab == index ? .fill : .none)
                Text(label)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .kerning(0.3)
            }
            .foregroundStyle(tab == index ? Palette.ink : Palette.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background {
                if tab == index {
                    Capsule()
                        .fill(Palette.accent)
                        .matchedGeometryEffect(id: "tabpill", in: pill)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
