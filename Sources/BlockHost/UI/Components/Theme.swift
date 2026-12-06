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

/// Дизайн-система: структура и «рубленые» объёмные кнопки официального лаунчера Minecraft
/// (боковая панель, вкладки, большая обложка, зелёная «ЗАПУСТИТЬ» внизу) + приёмы Horizon
/// (тёмная сумеречная палитра — здесь в зелёном, моно-подписи, нумерованные списки, пиксельный закат).
enum Theme {
    /// Единая шкала скруглений: кнопки и вкладки — прямые углы, поля и карточки — едва заметные.
    static let radiusSmall: CGFloat = 2
    static let radius: CGFloat = 4

    // Поверхности (тёмно-зелёные)
    static let sidebar = Color(hex: 0x090E0B)
    static let content = Color(hex: 0x0E1511)
    static let header = Color(hex: 0x0E1511)
    static let panel = Color(hex: 0x15201A)
    static let panelLight = Color(hex: 0x1D2B23)
    static let field = Color(hex: 0x070C09)
    static let console = Color(hex: 0x060B08)
    static let glass = Color(hex: 0x0C140F, alpha: 0.8)

    // Линии и подсветки (полупрозрачные — одинаково смотрятся на любом фоне)
    static let hairline = Color.white.opacity(0.07)
    static let border = Color.white.opacity(0.11)
    static let sidebarHover = Color.white.opacity(0.045)
    static let sidebarSelected = Color.white.opacity(0.085)

    // Текст
    static let text = Color(hex: 0xEFF5F0)
    static let textSecondary = Color(hex: 0xAABDAF)
    static let textMuted = Color(hex: 0x6E8474)

    // Акцент — зелень Minecraft
    static let accent = Color(hex: 0x5CC453)
    static let accentHover = Color(hex: 0x70D366)
    static let accentDeep = Color(hex: 0x3C8527)
    static let accentText = Color(hex: 0x9BE68F)
    static let link = Color(hex: 0x8FDD84)

    // Кнопки официального лаунчера
    static let green = Color(hex: 0x3C8527)
    static let greenHover = Color(hex: 0x469A2E)
    static let greenDark = Color(hex: 0x1D4D13)
    static let greenLight = Color(hex: 0x6BCB4F)
    static let grey = Color(hex: 0x48494A)
    static let greyHover = Color(hex: 0x58595B)
    static let greyDark = Color(hex: 0x1E1E1F)
    static let ok = Color(hex: 0x6BDB5A)

    static let red = Color(hex: 0xC33636)
    static let redHover = Color(hex: 0xD13F3F)
    static let redDark = Color(hex: 0x6E1A1A)
    static let yellow = Color(hex: 0xF2C94C)
    static let blue = Color(hex: 0x6CB6FF)
    static let cyan = Color(hex: 0x4FC9D9)

    static func statusColor(_ s: ServerState) -> Color {
        switch s {
        case .running: return ok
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

    /// Цвет моно-статуса: «готов» — зелёный.
    static func statusWordColor(_ s: ServerState, installed: Bool) -> Color {
        s == .stopped ? (installed ? ok : yellow) : statusColor(s)
    }

    /// Короткий статус для моно-подписей («ГОТОВ», «ОНЛАЙН»…).
    static func statusWord(_ s: ServerState, installed: Bool) -> String {
        switch s {
        case .running: return tr("онлайн", "online")
        case .starting: return tr("запуск", "starting")
        case .stopping: return tr("остановка", "stopping")
        case .installing: return tr("установка", "installing")
        case .installFailed: return tr("ошибка", "error")
        case .crashed: return tr("упал", "crashed")
        case .stopped: return installed ? tr("готов", "ready") : tr("не установлен", "not installed")
        }
    }
}

// MARK: - Типографика

extension Font {
    /// Моноширинный шрифт для подписей и цифр (как в лаунчере Horizon).
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    /// Крупный заголовок с плотным трекингом.
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold)
    }
}

/// Моно-подпись в верхнем регистре: «PAPER 1.21.4 · ГОТОВ».
struct Eyebrow: View {
    var parts: [String]
    var highlight: String?
    var highlightColor: Color = Theme.ok
    var size: CGFloat = 10.5

    init(_ parts: String..., highlight: String? = nil, color: Color = Theme.ok, size: CGFloat = 10.5) {
        self.parts = parts.filter { !$0.isEmpty }
        self.highlight = highlight
        self.highlightColor = color
        self.size = size
    }

    var body: some View {
        var t = Text("")
        for (i, p) in parts.enumerated() {
            if i > 0 { t = t + Text("  ·  ").foregroundColor(Theme.textMuted.opacity(0.7)) }
            t = t + Text(p.uppercased()).foregroundColor(Theme.textMuted)
        }
        if let highlight {
            if !parts.isEmpty { t = t + Text("  ·  ").foregroundColor(Theme.textMuted.opacity(0.7)) }
            t = t + Text(highlight.uppercased()).foregroundColor(highlightColor)
        }
        return t.font(.mono(size)).tracking(1.3).lineLimit(1)
    }
}

// MARK: - Кнопки (как в официальном лаунчере: прямые углы, светлая кромка сверху, «толщина» снизу)

/// Палитра объёмной кнопки: основной цвет, цвет при наведении, нижняя грань, верхняя кромка.
private struct BlockColors {
    let base: Color, hover: Color, edge: Color, light: Color
    static let green = BlockColors(base: Theme.green, hover: Theme.greenHover, edge: Theme.greenDark, light: Color(hex: 0x5FAE3E))
    static let red = BlockColors(base: Theme.red, hover: Theme.redHover, edge: Theme.redDark, light: Color(hex: 0xE06060))
    static let grey = BlockColors(base: Theme.grey, hover: Theme.greyHover, edge: Theme.greyDark, light: Color(hex: 0x6C6D6F))
    static let busy = BlockColors(base: Color(hex: 0x3A3B3C), hover: Color(hex: 0x3A3B3C), edge: Color(hex: 0x1A1A1B), light: Color(hex: 0x505153))
}

/// Общее тело «рубленой» кнопки: прямоугольник, верхняя светлая кромка, нижняя тёмная грань.
/// Наведение — цвет на ступень светлее, нажатие — кнопка «проваливается» на толщину грани.
private struct BlockButtonBody<Label: View>: View {
    let label: Label
    let colors: BlockColors
    let depth: CGFloat
    let pressed: Bool
    let enabled: Bool
    @State private var hover = false

    var body: some View {
        let d = pressed ? 0 : depth
        label
            .background(
                ZStack(alignment: .top) {
                    Rectangle().fill(hover && enabled ? colors.hover : colors.base)
                    Rectangle().fill(colors.light).frame(height: max(1, depth / 2)).opacity(pressed ? 0.4 : 1)
                }
            )
            .padding(.bottom, d)
            .background(Rectangle().fill(colors.edge))
            .overlay(Rectangle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
            .offset(y: pressed ? depth : 0)
            .padding(.bottom, pressed ? depth : 0)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.06), value: pressed)
    }
}

/// Большая кнопка «ЗАПУСТИТЬ» — как «ИГРАТЬ» в официальном лаунчере.
struct PlayButtonStyle: ButtonStyle {
    enum Kind { case green, red, neutral, accent }
    var kind: Kind = .green
    var height: CGFloat = 54
    var minWidth: CGFloat = 260
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let colors: BlockColors = {
            switch kind {
            case .green, .accent: return .green
            case .red: return .red
            case .neutral: return .busy
            }
        }()
        let depth: CGFloat = height > 46 ? 5 : 4
        return BlockButtonBody(
            label: configuration.label
                .font(.system(size: height > 46 ? 17 : 14, weight: .heavy))
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 0, x: 0, y: 1.5)
                .frame(minWidth: minWidth, minHeight: height - depth)
                .padding(.horizontal, 24),
            colors: colors, depth: depth, pressed: configuration.isPressed, enabled: enabled)
    }
}

/// Обычная кнопка лаунчера: зелёная, серая, красная или «призрак» без фона.
struct MCButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger, ghost }
    var kind: Kind = .secondary
    var compact = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 4 : 6)
        return Group {
            switch kind {
            case .ghost:
                GhostButtonBody(label: label, pressed: configuration.isPressed, enabled: enabled)
            default:
                BlockButtonBody(label: label.foregroundStyle(.white),
                                colors: kind == .primary ? .green : (kind == .danger ? .red : .grey),
                                depth: compact ? 2 : 3, pressed: configuration.isPressed, enabled: enabled)
            }
        }
    }
}

private struct GhostButtonBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let enabled: Bool
    @State private var hover = false

    var body: some View {
        label
            .foregroundStyle(hover && enabled ? Theme.text : Theme.textSecondary)
            .background(Rectangle().fill(Color.white.opacity(pressed ? 0.1 : (hover && enabled ? 0.06 : 0))))
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

extension ButtonStyle where Self == MCButtonStyle {
    static var mc: MCButtonStyle { MCButtonStyle() }
    static var mcPrimary: MCButtonStyle { MCButtonStyle(kind: .primary) }
    static var mcDanger: MCButtonStyle { MCButtonStyle(kind: .danger) }
    static var mcGhost: MCButtonStyle { MCButtonStyle(kind: .ghost) }
    static func mc(_ kind: MCButtonStyle.Kind, compact: Bool = false) -> MCButtonStyle { MCButtonStyle(kind: kind, compact: compact) }
}

/// Вкладка как в официальном лаунчере: прямоугольная, выбранная — с зелёной полосой снизу.
struct PillTab: View {
    let title: String
    var icon: String?
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(selected || hover ? Theme.text : Theme.textSecondary)
            .padding(.horizontal, 13)
            .padding(.top, 8)
            .padding(.bottom, 9)
            .background(Rectangle().fill(selected ? Color.white.opacity(0.09) : (hover ? Color.white.opacity(0.045) : .clear)))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(selected ? Theme.accent : (hover ? Theme.textMuted : .clear))
                    .frame(height: 3)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Контейнер для ряда вкладок: тёмная прямоугольная полоса.
struct TabStrip<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 0) { content }
            .background(Rectangle().fill(Color.black.opacity(0.38)))
            .overlay(Rectangle().strokeBorder(Color.white.opacity(0.07)))
    }
}

/// Сегментный переключатель (прямоугольный).
struct Segmented<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T

    var body: some View {
        TabStrip {
            ForEach(items, id: \.0) { item in
                PillTab(title: item.1, selected: item.0 == selection) { selection = item.0 }
            }
        }
    }
}

// MARK: - Поля ввода и карточки

struct MCTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSmall).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(Theme.border, lineWidth: 1))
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
                    Text(title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.text)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }
}

extension View {
    /// Карточка на тёмном фоне: лёгкая заливка + тонкая рамка.
    func surface(_ radius: CGFloat = Theme.radius) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(Theme.panel.opacity(0.72)))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    /// «Стеклянная» панель поверх обложки (как карточка бенчмарка у Horizon).
    func glass(_ radius: CGFloat = Theme.radius) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(Theme.glass))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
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

/// Нумерованная строка списка, как на главной лаунчера Horizon: «01  Название / описание … действие».
struct NumberedRow<Trailing: View>: View {
    let number: Int
    let title: String
    var subtitle: String?
    var divider = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            Text(String(format: "%02d", number))
                .font(.mono(11))
                .foregroundStyle(Theme.textMuted)
                .frame(width: 20, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.textMuted).lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { if divider { Rectangle().fill(Theme.hairline).frame(height: 1) } }
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.mono(10.5))
            .tracking(1.4)
            .foregroundStyle(Theme.textMuted)
    }
}

struct StatusDot: View {
    let state: ServerState
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(Theme.statusColor(state)).frame(width: size, height: size)
            .shadow(color: state == .running ? Theme.ok.opacity(0.8) : .clear, radius: 5)
    }
}

struct Banner: View {
    enum Kind { case info, warning, error, success }
    let kind: Kind
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).padding(.top, 1)
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Rectangle().fill(color.opacity(0.1)))
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 3) }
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
        case .success: return Theme.ok
        }
    }
}

/// Полоса прогресса (зелёная, прямоугольная).
struct MCProgressBar: View {
    let value: Double?
    var height: CGFloat = 6
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.08))
                if let value {
                    Rectangle().fill(fill).frame(width: max(height, g.size.width * CGFloat(min(1, max(0, value)))))
                } else {
                    Rectangle().fill(fill).frame(width: g.size.width * 0.3)
                        .offset(x: phase * g.size.width * 1.3 - g.size.width * 0.3)
                        .onAppear {
                            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = 1 }
                        }
                }
            }
            .clipShape(Rectangle())
        }
        .frame(height: height)
    }

    private var fill: LinearGradient {
        LinearGradient(colors: [Theme.accentDeep, Theme.accent], startPoint: .leading, endPoint: .trailing)
    }
}

/// Шкала-метр: подпись, крупное число, полоса.
struct MeterRow: View {
    let icon: String
    let title: String
    let value: String
    var unit: String = ""
    let fraction: Double?
    var color: Color = Theme.accent
    var dim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .lastTextBaseline) {
                Label(title, systemImage: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(dim ? Theme.textMuted : Theme.textSecondary)
                Spacer()
                Text(value)
                    .font(.system(size: 26, weight: .bold).monospacedDigit())
                    .foregroundStyle(dim ? Theme.textMuted : Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textMuted)
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.08))
                    if let fraction, fraction > 0 {
                        Rectangle()
                            .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, g.size.width * CGFloat(min(1, fraction))))
                            .shadow(color: color.opacity(0.5), radius: 6)
                    }
                }
            }
            .frame(height: 6)
        }
    }
}

/// Мини-график (без Swift Charts — дешевле по памяти).
struct Sparkline: View {
    let values: [Double]
    var maxValue: Double?
    var color: Color = Theme.accent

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
            ctx.fill(fill, with: .linearGradient(Gradient(colors: [color.opacity(0.28), color.opacity(0)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
    }
}

/// Огромная полупрозрачная надпись внизу экрана.
struct Wordmark: View {
    let text: String
    var size: CGFloat = 150

    var body: some View {
        Text(text.lowercased())
            .font(.system(size: size, weight: .heavy))
            .tracking(-size * 0.04)
            .foregroundStyle(LinearGradient(colors: [Color.white.opacity(0.06), Color.white.opacity(0.0)], startPoint: .top, endPoint: .bottom))
            .lineLimit(1)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
