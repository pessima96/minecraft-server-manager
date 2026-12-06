import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// Палитра в духе официального лаунчера Minecraft.
enum Theme {
    static let sidebar = Color(hex: 0x1E1E1F)
    static let sidebarHover = Color(hex: 0x2A2A2B)
    static let sidebarSelected = Color(hex: 0x3A3B3C)
    static let content = Color(hex: 0x262627)
    static let header = Color(hex: 0x1A1A1B)
    static let panel = Color(hex: 0x313233)
    static let panelLight = Color(hex: 0x3C3D3E)
    static let field = Color(hex: 0x1B1B1C)
    static let border = Color(hex: 0x48494A)
    static let text = Color.white
    static let textSecondary = Color(hex: 0xB1B2B5)
    static let textMuted = Color(hex: 0x7E7F82)
    static let green = Color(hex: 0x3C8527)
    static let greenHover = Color(hex: 0x46962F)
    static let greenDark = Color(hex: 0x1D4D13)
    static let greenLight = Color(hex: 0x52A535)
    static let red = Color(hex: 0xC33636)
    static let redHover = Color(hex: 0xD13F3F)
    static let redDark = Color(hex: 0x7A1E1E)
    static let yellow = Color(hex: 0xF2C94C)
    static let blue = Color(hex: 0x6CB6FF)
    static let console = Color(hex: 0x111112)

    static func statusColor(_ s: ServerState) -> Color {
        switch s {
        case .running: return Color(hex: 0x5DD141)
        case .starting, .stopping, .installing: return yellow
        case .crashed, .installFailed: return red
        case .stopped: return textMuted
        }
    }

    static func statusText(_ s: ServerState) -> String {
        switch s {
        case .running: return tr("Работает", "Running")
        case .starting: return tr("Запускается…", "Starting…")
        case .stopping: return tr("Останавливается…", "Stopping…")
        case .installing: return tr("Установка…", "Installing…")
        case .installFailed: return tr("Ошибка установки", "Install failed")
        case .crashed: return tr("Упал", "Crashed")
        case .stopped: return tr("Остановлен", "Stopped")
        }
    }
}

// MARK: - Кнопки

/// Большая «объёмная» кнопка как «ИГРАТЬ» в лаунчере.
struct PlayButtonStyle: ButtonStyle {
    enum Kind { case green, red, neutral }
    var kind: Kind = .green
    var height: CGFloat = 54
    var minWidth: CGFloat = 260
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        PlayButtonBody(configuration: configuration, kind: kind, height: height, minWidth: minWidth, enabled: enabled)
    }

    private struct PlayButtonBody: View {
        let configuration: Configuration
        let kind: Kind
        let height: CGFloat
        let minWidth: CGFloat
        let enabled: Bool
        @State private var hover = false

        var colors: (Color, Color, Color, Color) {
            switch kind {
            case .green: return (Theme.green, Theme.greenHover, Theme.greenDark, Theme.greenLight)
            case .red: return (Theme.red, Theme.redHover, Theme.redDark, Color(hex: 0xE06060))
            case .neutral: return (Color(hex: 0x58595B), Color(hex: 0x646568), Color(hex: 0x2E2F30), Color(hex: 0x7A7B7D))
            }
        }

        var body: some View {
            let (base, hov, dark, light) = colors
            let pressed = configuration.isPressed
            let depth: CGFloat = pressed ? 2 : 5
            configuration.label
                .font(.system(size: height > 46 ? 19 : 14, weight: .heavy))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 0, x: 0, y: 1.5)
                .frame(minWidth: minWidth, minHeight: height - depth)
                .padding(.horizontal, 22)
                .background(
                    ZStack(alignment: .top) {
                        (hover && enabled ? hov : base)
                        light.frame(height: 2).opacity(pressed ? 0 : 0.8)
                    }
                )
                .padding(.bottom, depth)
                .background(dark)
                .overlay(Rectangle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
                .offset(y: pressed ? 3 : 0)
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.08), value: pressed)
        }
    }
}

/// Обычная кнопка лаунчера.
struct MCButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger, ghost }
    var kind: Kind = .secondary
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        MCButtonBody(configuration: configuration, kind: kind, compact: compact, enabled: enabled)
    }

    private struct MCButtonBody: View {
        let configuration: Configuration
        let kind: Kind
        let compact: Bool
        let enabled: Bool
        @State private var hover = false

        var body: some View {
            let pressed = configuration.isPressed
            let (bg, bgHover, shadow): (Color, Color, Color) = {
                switch kind {
                case .primary: return (Theme.green, Theme.greenHover, Theme.greenDark)
                case .secondary: return (Color(hex: 0x48494A), Color(hex: 0x58595B), Color(hex: 0x1E1E1F))
                case .danger: return (Theme.red, Theme.redHover, Theme.redDark)
                case .ghost: return (Color.clear, Color.white.opacity(0.08), Color.clear)
                }
            }()
            configuration.label
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .foregroundStyle(kind == .ghost ? Theme.textSecondary : .white)
                .padding(.horizontal, compact ? 10 : 16)
                .padding(.vertical, compact ? 5 : 8)
                .background(hover && enabled ? bgHover : bg)
                .overlay(alignment: .bottom) {
                    if kind != .ghost { shadow.frame(height: pressed ? 0 : 2) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .offset(y: pressed && kind != .ghost ? 1 : 0)
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

extension ButtonStyle where Self == MCButtonStyle {
    static var mc: MCButtonStyle { MCButtonStyle() }
    static var mcPrimary: MCButtonStyle { MCButtonStyle(kind: .primary) }
    static var mcDanger: MCButtonStyle { MCButtonStyle(kind: .danger) }
    static var mcGhost: MCButtonStyle { MCButtonStyle(kind: .ghost) }
    static func mc(_ kind: MCButtonStyle.Kind, compact: Bool = false) -> MCButtonStyle { MCButtonStyle(kind: kind, compact: compact) }
}

// MARK: - Поля ввода и карточки

struct MCTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.field)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

extension TextFieldStyle where Self == MCTextFieldStyle {
    static var mc: MCTextFieldStyle { MCTextFieldStyle() }
}

struct Card<Content: View>: View {
    var title: String?
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.text)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                    }
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.04)))
    }
}

/// Строка «название + описание слева, контрол справа».
struct SettingRow<Control: View>: View {
    let title: String
    var help: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
                if let help {
                    Text(help).font(.system(size: 11.5)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.vertical, 4)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .bold))
            .tracking(1)
            .foregroundStyle(Theme.textMuted)
    }
}

struct StatusDot: View {
    let state: ServerState
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(Theme.statusColor(state)).frame(width: size, height: size)
            .shadow(color: state == .running ? Theme.statusColor(state).opacity(0.7) : .clear, radius: 4)
    }
}

struct Banner: View {
    enum Kind { case info, warning, error, success }
    let kind: Kind
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(color.opacity(0.13))
        .overlay(Rectangle().fill(color).frame(width: 3), alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
    private var icon: String {
        switch kind {
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .success: return "checkmark.circle.fill"
        }
    }
    private var color: Color {
        switch kind {
        case .info: return Theme.blue
        case .warning: return Theme.yellow
        case .error: return Theme.red
        case .success: return Theme.greenLight
        }
    }
}

/// Тонкий пиксельный прогресс-бар.
struct MCProgressBar: View {
    let value: Double?
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.field)
                if let value {
                    Rectangle().fill(Theme.green).frame(width: g.size.width * CGFloat(min(1, max(0, value))))
                } else {
                    Rectangle().fill(Theme.green).frame(width: g.size.width * 0.3)
                        .offset(x: phase * g.size.width * 1.3 - g.size.width * 0.3)
                        .onAppear {
                            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = 1 }
                        }
                }
            }
            .clipped()
        }
        .frame(height: 8)
        .overlay(Rectangle().strokeBorder(Color.black.opacity(0.5), lineWidth: 1))
    }
}

/// Мини-график (без Swift Charts — дешевле по памяти).
struct Sparkline: View {
    let values: [Double]
    var maxValue: Double?
    var color: Color = Theme.greenLight

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let maxV = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let step = size.width / CGFloat(max(1, values.count - 1))
            var line = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: CGFloat(i) * step, y: size.height - CGFloat(v / maxV) * (size.height - 2) - 1)
                i == 0 ? line.move(to: p) : line.addLine(to: p)
            }
            var fill = line
            fill.addLine(to: CGPoint(x: CGFloat(values.count - 1) * step, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            ctx.fill(fill, with: .color(color.opacity(0.18)))
            ctx.stroke(line, with: .color(color), lineWidth: 1.5)
        }
    }
}

extension View {
    func hoverHighlight(_ color: Color = Theme.sidebarHover) -> some View {
        modifier(HoverHighlight(color: color))
    }
}

private struct HoverHighlight: ViewModifier {
    let color: Color
    @State private var hover = false
    func body(content: Content) -> some View {
        content.background(hover ? color : .clear).onHover { hover = $0 }
    }
}

func copyToPasteboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}
