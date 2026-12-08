import SwiftUI
import UIKit
import CoreHaptics

// MARK: - 调色板（冷黑 + 暖金，只有两个主色）

enum Palette {
    static let ink       = Color(red: 0.047, green: 0.051, blue: 0.059)
    static let inkDeep   = Color(red: 0.020, green: 0.022, blue: 0.027)
    static let paper     = Color(red: 0.957, green: 0.953, blue: 0.941)
    static let muted     = Color(red: 0.596, green: 0.596, blue: 0.588)
    static let accent    = Color(red: 0.910, green: 0.671, blue: 0.337)
    static let accentDim = Color(red: 0.910, green: 0.671, blue: 0.337).opacity(0.14)
    static let good      = Color(red: 0.396, green: 0.784, blue: 0.522)
    static let bad       = Color(red: 0.921, green: 0.451, blue: 0.427)
    static let hairline  = Color.white.opacity(0.10)
}

// MARK: - 触感引擎（CoreHaptics，真机才有手感）

enum HapticEvent {
    case tap          // 轻点卡片
    case select       // 切换标签
    case toggle       // 开关 / 勾选
    case pop          // 主按钮
    case success      // 下载完成
    case warning
    case error
    case sweep        // 滚动 / 下拉
}

@MainActor
final class HapticEngine {

    static let shared = HapticEngine()

    private var engine: CHHapticEngine?
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var lastSweep: TimeInterval = 0

    private init() {
        guard supported else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.stoppedHandler = { _ in }
        engine?.resetHandler = { [weak self] in
            try? self?.engine?.start()
        }
        try? engine?.start()
        // 预热一次，首次触发不延迟
        play(.tap)
    }

    func play(_ event: HapticEvent) {
        guard supported, let engine else {
            fallback(event)
            return
        }
        do {
            if engine.currentTime == 0 { try engine.start() }
            let p = try pattern(for: event)
            let player = try engine.makePlayer(with: p)
            try player.start(atTime: 0)
        } catch {
            fallback(event)
        }
    }

    private func pattern(for event: HapticEvent) throws -> CHHapticPattern {
        func transient(_ t: Double, _ i: Float, _ s: Float) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                .init(parameterID: .hapticIntensity, value: i),
                .init(parameterID: .hapticSharpness, value: s)
            ], relativeTime: t)
        }
        var events: [CHHapticEvent] = []

        switch event {
        case .tap:
            events = [transient(0, 0.52, 0.52)]
        case .select:
            events = [transient(0, 0.30, 0.74)]
        case .toggle:
            events = [transient(0, 0.42, 0.62), transient(0.035, 0.62, 0.34)]
        case .pop:
            events = [transient(0, 0.86, 0.30)]
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                .init(parameterID: .hapticIntensity, value: 0.32),
                .init(parameterID: .hapticSharpness, value: 0.12)
            ], relativeTime: 0, duration: 0.075))
        case .success:
            events = [transient(0, 0.55, 0.42), transient(0.055, 0.75, 0.50), transient(0.110, 0.95, 0.58)]
        case .warning:
            events = [transient(0, 0.80, 0.60), transient(0.075, 0.80, 0.60)]
        case .error:
            events = [transient(0, 0.95, 0.24), transient(0.060, 0.85, 0.18), transient(0.120, 0.70, 0.14)]
        case .sweep:
            let now = Date().timeIntervalSince1970
            guard now - lastSweep > 0.055 else {
                return try CHHapticPattern(events: [], parameters: [])
            }
            lastSweep = now
            events = [transient(0, 0.16, 0.80)]
        }

        return try CHHapticPattern(events: events, parameters: [])
    }

    private func fallback(_ event: HapticEvent) {
        switch event {
        case .tap, .sweep:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .select, .toggle:
            UISelectionFeedbackGenerator().selectionChanged()
        case .pop:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
}

/// 全 App 统一的触感门面（无参数版本保持向后兼容）
enum Haptic {
    @MainActor static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        HapticEngine.shared.play(style == .heavy ? .pop : .tap)
    }
    @MainActor static func select() { HapticEngine.shared.play(.select) }
    @MainActor static func toggle() { HapticEngine.shared.play(.toggle) }
    @MainActor static func pop() { HapticEngine.shared.play(.pop) }
    @MainActor static func notify(_ ok: Bool) { HapticEngine.shared.play(ok ? .success : .error) }
    @MainActor static func sweep() { HapticEngine.shared.play(.sweep) }
}

// MARK: - 动效曲线

enum Motion {
    static let snappy = Animation.spring(response: 0.30, dampingFraction: 0.86)
    static let soft = Animation.spring(response: 0.46, dampingFraction: 0.90)
    static let quick = Animation.easeOut(duration: 0.18)
}

// MARK: - 液态玻璃

/// 手写的「液态玻璃」：材质底 + 双向镜面高光 + 边缘折线 + 内阴影 + 外层投影。
/// 不用 iOS 26 的 glassEffect，保证任何 SDK 都能编、任何系统版本观感一致。
struct LiquidGlass<S: InsettableShape>: ViewModifier {
    var shape: S
    var tint: Color? = nil
    var strong: Bool = false
    var radius: CGFloat = 18
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                ZStack {
                    shape.fill(strong ? AnyShapeStyle(.thickMaterial) : AnyShapeStyle(.ultraThinMaterial))
                    if let tint {
                        shape.fill(tint.opacity(strong ? 0.16 : 0.09))
                    }
                    // 玻璃厚度：上亮下暗的内部渐变
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.16)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    // 折射感：左上到右下的斜向高光
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.13), Color.clear, Color.white.opacity(0.035)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                // 镜面边：上边缘最亮，向内快速衰减
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.46), location: 0.0),
                            .init(color: Color.white.opacity(0.10), location: 0.42),
                            .init(color: Color.white.opacity(0.05), location: 0.75),
                            .init(color: Color.white.opacity(0.22), location: 1.0)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
            .overlay {
                // 内阴影，压出厚度
                shape.strokeBorder(Color.black.opacity(0.28), lineWidth: 1.6)
                    .blur(radius: 1.6)
                    .mask(shape)
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.42), radius: strong ? 26 : 16, y: strong ? 14 : 8)
    }
}

extension View {
    /// 标准玻璃卡片
    func glass(radius: CGFloat = 18, padding: CGFloat = 14, tint: Color? = nil) -> some View {
        modifier(LiquidGlass(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                             tint: tint, strong: false, radius: radius, padding: padding))
    }

    /// 更重的一层：浮起的控制条 / 主按钮
    func glassStrong(radius: CGFloat = 22, padding: CGFloat = 14, tint: Color? = nil) -> some View {
        modifier(LiquidGlass(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                             tint: tint, strong: true, radius: radius, padding: padding))
    }

    func glassCapsule(padding: CGFloat = 10, tint: Color? = nil, strong: Bool = false) -> some View {
        modifier(LiquidGlass(shape: Capsule(), tint: tint, strong: strong, radius: 999, padding: padding))
    }
}

// MARK: - 背景

struct AppBackground: View {
    var body: some View {
        ZStack {
            Palette.inkDeep
            LinearGradient(
                colors: [Palette.ink, Palette.inkDeep, Color.black],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            // 暖色光晕，给玻璃一点可折射的底色
            RadialGradient(
                colors: [Palette.accent.opacity(0.13), .clear],
                center: UnitPoint(x: 0.86, y: -0.06), startRadius: 8, endRadius: 460
            )
            // 冷色补光，避免整体发脏
            RadialGradient(
                colors: [Color(red: 0.31, green: 0.42, blue: 0.62).opacity(0.12), .clear],
                center: UnitPoint(x: 0.05, y: 0.92), startRadius: 8, endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - 小组件

struct TagChip: View {
    var text: String
    var tint: Color = Palette.muted

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.055)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5))
    }
}

struct SectionHeader: View {
    var title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.muted)
                .kerning(1.2)
                .textCase(.uppercase)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Palette.muted.opacity(0.75))
            }
        }
    }
}

/// 按钮按下时的缩放 + 触感
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.975
    var event: HapticEvent = .tap

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                guard pressed else { return }
                let event = event
                Task { @MainActor in HapticEngine.shared.play(event) }
            }
    }
}

struct EmptyStateView: View {
    var icon: String
    var title: String
    var message: String
    var action: (title: String, run: () -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .ultraLight))
                .foregroundStyle(Palette.accent.opacity(0.8))
                .padding(.bottom, 2)

            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.paper)

            Text(message)
                .font(.system(size: 12.5, design: .rounded))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let action {
                Button {
                    action.run()
                } label: {
                    Text(action.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.accent)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                }
                .buttonStyle(PressableStyle(scale: 0.96, event: .pop))
                .glassCapsule(padding: 0, tint: Palette.accent)
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
    }
}
