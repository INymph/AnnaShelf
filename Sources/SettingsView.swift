import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var keyDraft: String = ""
    @State private var showKey: Bool = false
    @State private var busy = false
    @State private var zlBusy = false
    @State private var zlResult: (ok: Bool, text: String)?

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        mirrorCard
                        keyCard
                        zlibCard
                        challengeCard
                        storageCard
                        aboutCard
                    }
                    .padding(16)
                    .padding(.bottom, 90)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { keyDraft = state.accountKey }
        }
    }

    // MARK: - 镜像

    private var mirrorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "镜像", trailing: statusText)

            HStack(spacing: 8) {
                ForEach(Mirror.allCases) { m in
                    Button {
                        Haptic.select()
                        state.mirror = m
                        Task { await state.refreshReach() }
                    } label: {
                        VStack(spacing: 2) {
                            Text(m.label)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(domainHint(m))
                                .font(.system(size: 9, design: .rounded))
                                .foregroundStyle(state.mirror == m ? Palette.ink.opacity(0.6) : Palette.muted)
                        }
                        .foregroundStyle(state.mirror == m ? Palette.ink : Palette.paper)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(state.mirror == m ? Palette.accent : Color.white.opacity(0.05))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text("三个域名指向同一站点，哪个通就用哪个。连接失败时先换镜像。")
            }
            .font(.system(size: 10.5, design: .rounded))
            .foregroundStyle(Palette.muted)

            Button {
                Haptic.tap()
                Task { await state.refreshReach() }
            } label: {
                HStack(spacing: 6) {
                    if state.reach == .unknown {
                        ProgressView().scaleEffect(0.7).tint(Palette.accent)
                    } else {
                        Image(systemName: "bolt.horizontal.circle")
                    }
                    Text("重新检测连通性")
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Palette.accent)
            }
            .buttonStyle(.plain)
        }
        .glass()
    }

    private func domainHint(_ m: Mirror) -> String {
        switch m {
        case .gl: return "主站"
        case .gd: return "备用"
        case .pk: return "备用"
        }
    }

    private var statusText: String? {
        switch state.reach {
        case .ok: return "可直连"
        case .blocked: return "需过盾 (\(state.lastStatus))"
        case .offline: return "连不上"
        case .unknown: return "检测中"
        }
    }

    // MARK: - 密钥

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "会员密钥", trailing: state.sessionNames.isEmpty ? "未登录" : "已登录")

            HStack(spacing: 8) {
                Group {
                    if showKey {
                        TextField("账户密钥（account key）", text: $keyDraft)
                    } else {
                        SecureField("账户密钥（account key）", text: $keyDraft)
                    }
                }
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Palette.paper)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 0.6)
                }

                Button {
                    showKey.toggle()
                    Haptic.tap()
                } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye")
                        .foregroundStyle(Palette.muted)
                        .frame(width: 30, height: 34)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    Haptic.tap(.medium)
                    state.accountKey = keyDraft
                    busy = true
                    Task {
                        await state.login()
                        busy = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        if busy { ProgressView().scaleEffect(0.7).tint(Palette.ink) }
                        Text("登录")
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.accent))
                }
                .buttonStyle(.plain)
                .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty || busy)

                Button {
                    Haptic.tap()
                    state.logout()
                } label: {
                    Text("退出")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .disabled(state.sessionNames.isEmpty)
            }

            if !state.sessionNames.isEmpty {
                Text("会话：" + state.sessionNames.joined(separator: ", "))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.good.opacity(0.9))
            }

            Text("有密钥时可直接走快速下载（官方直链）；没有密钥也能用免费线路，但要先过盾。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Palette.muted)
        }
        .glass()
    }

    // MARK: - Z-Library

    private var zlibCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Z-Library",
                          trailing: state.zl.normalizedDomain.isEmpty ? "未配置" : "已配置")

            field(prompt: "个人域名，如 z-library.sk", text: Binding(
                get: { state.zl.domain },
                set: { state.zl.domain = $0 }
            ), mono: true)

            field(prompt: "登录 cookie（复制整段 Cookie 头）", text: Binding(
                get: { state.zl.cookie },
                set: { state.zl.cookie = $0 }
            ), mono: true, secure: true)

            HStack(spacing: 8) {
                Button {
                    Haptic.tap(.medium)
                    Task { await verifyZlib() }
                } label: {
                    HStack(spacing: 6) {
                        if zlBusy { ProgressView().scaleEffect(0.7).tint(Palette.ink) }
                        Text("测试")
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.accent))
                }
                .buttonStyle(.plain)
                .disabled(state.zl.normalizedDomain.isEmpty || zlBusy)

                Button {
                    Haptic.tap()
                    state.zl = ZLConfig(domain: "", cookie: "")
                } label: {
                    Text("清除")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .disabled(state.zl.domain.isEmpty && state.zl.cookie.isEmpty)
            }

            if let r = zlResult {
                Text(r.text)
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(r.ok ? Palette.good : Palette.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Z-Library 没有公开 API，且会拦机房 IP。这里填你自己的域名与浏览器里的 cookie：电脑浏览器登录后按 F12 → Network → 任意请求 → 复制整条 Cookie。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glass()
    }

    @ViewBuilder
    private func field(prompt: String,
                       text: Binding<String>,
                       mono: Bool = false,
                       secure: Bool = false) -> some View {
        Group {
            if secure {
                SecureField(prompt, text: text)
            } else {
                TextField(prompt, text: text)
            }
        }
        .font(.system(size: mono ? 12 : 13, design: mono ? .monospaced : .rounded))
        .foregroundStyle(Palette.paper)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.05))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 0.6)
        }
    }

    @MainActor
    private func verifyZlib() async {
        zlBusy = true
        zlResult = nil
        do {
            let r = try await PublicSources.zlibrary("the great gatsby", page: 1, config: state.zl)
            if r.blocked {
                zlResult = (false, "被拦了：域名可能需要过盾，或 cookie 过期。换域名后重试。")
            } else if r.results.isEmpty {
                zlResult = (true, "通了，但没解析到结果（页面结构可能变了）。")
            } else {
                zlResult = (true, "通了，解析到 \(r.results.count) 条结果。")
            }
        } catch {
            zlResult = (false, error.localizedDescription)
        }
        zlBusy = false
    }

    // MARK: - 过盾

    private var challengeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "人机校验")
            Text("站点用 DDoS-Guard 拦匿名请求。打开内置浏览器把校验跑完，App 会记住结果。")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Haptic.tap(.medium)
                state.showChallenge = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                    Text("打开内置浏览器")
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.paper)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Palette.accent.opacity(0.35), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
        .glass()
    }

    // MARK: - 存储

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "存储")
            Button {
                Haptic.tap()
                UIApplication.shared.open(state.downloads.booksDir)
            } label: {
                HStack {
                    Image(systemName: "folder")
                    Text("打开 Books 文件夹")
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(Palette.paper)
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            Text("文件会同时出现在系统「文件」App → 我的 iPhone → 安娜书架 → Books。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Palette.muted)
        }
        .glass()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "关于", trailing: "v\(version)")
            Text("安娜书架 · AnnaShelf")
                .font(.system(size: 13, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.paper)
            Text("一个只做检索与下载的客户端：不内置任何书籍内容，所有元数据与文件都来自 Anna's Archive 站点本身。下载能力取决于你的网络与站点策略。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text("Built unsigned · arm64 · iOS 16+")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Palette.muted.opacity(0.7))
        }
        .glass()
    }
}
