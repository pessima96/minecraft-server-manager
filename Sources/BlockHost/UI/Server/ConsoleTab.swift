import SwiftUI
import AppKit

struct ConsoleTab: View {
    let rt: ServerRuntime
    @State private var input = ""
    @State private var history: [String] = []
    @State private var historyIndex: Int?
    @FocusState private var focused: Bool
    @State private var scrollState = ConsoleScrollState()

    private var quick: [(String, String, String)] {
        [("square.and.arrow.down", tr("Сохранить мир", "Save world"), "save-all"),
         ("sun.max.fill", tr("День", "Day"), "time set day"),
         ("moon.fill", tr("Ночь", "Night"), "time set night"),
         ("cloud.sun.fill", tr("Ясно", "Clear weather"), "weather clear"),
         ("person.3.fill", tr("Кто онлайн", "Who's online"), "list")]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(quick, id: \.2) { q in
                    Button { rt.send(q.2) } label: { Label(q.1, systemImage: q.0) }
                        .buttonStyle(.mc(.secondary, compact: true))
                        .disabled(rt.state != .running)
                }
                Spacer()
                Button { rt.clearConsole() } label: { Label(tr("Очистить", "Clear"), systemImage: "trash") }
                    .buttonStyle(.mc(.ghost, compact: true))
                Button {
                    copyToPasteboard(rt.console.lines.map(\.text).joined(separator: "\n"))
                } label: { Label(tr("Копировать", "Copy"), systemImage: "doc.on.doc") }
                    .buttonStyle(.mc(.ghost, compact: true))
                Button { AppStore.shared.open(rt.dir.appendingPathComponent("logs")) } label: { Label(tr("Логи", "Logs"), systemImage: "folder") }
                    .buttonStyle(.mc(.ghost, compact: true))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Theme.content)

            ConsoleTextView(rt: rt, scrollState: scrollState)
                .overlay(alignment: .bottomTrailing) {
                    if !scrollState.atBottom {
                        Button { scrollState.scrollToBottom() } label: {
                            Label(tr("Вниз", "Jump to bottom"), systemImage: "arrow.down")
                        }
                        .buttonStyle(.mc(.secondary, compact: true))
                        .keyboardShortcut(.downArrow, modifiers: .command)
                        .help(tr("Прокрутить к последним строкам (⌘↓)", "Scroll to the latest lines (⌘↓)"))
                        .padding(16)
                        .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: scrollState.atBottom)

            HStack(spacing: 10) {
                Text(">").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Theme.greenLight)
                TextField(rt.state == .running ? tr("Введите команду (без /) и нажмите Enter", "Type a command (no /) and press Enter")
                                               : tr("Сервер не запущен", "Server is not running"), text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($focused)
                    .disabled(!rt.state.isActive)
                    .onSubmit(send)
                    .onKeyPress(.upArrow) { navigate(-1); return .handled }
                    .onKeyPress(.downArrow) { navigate(1); return .handled }
                Button(tr("Отправить", "Send"), action: send)
                    .buttonStyle(.mc(.primary, compact: true))
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || !rt.state.isActive)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Theme.field)
        }
        .onAppear { focused = true }
    }

    private func send() {
        let c = input.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return }
        rt.send(c)
        if history.last != c { history.append(c) }
        if history.count > 100 { history.removeFirst() }
        historyIndex = nil
        input = ""
    }

    private func navigate(_ d: Int) {
        guard !history.isEmpty else { return }
        var i = (historyIndex ?? history.count) + d
        i = max(0, min(history.count, i))
        historyIndex = i
        input = i < history.count ? history[i] : ""
    }
}

/// Следит, стоит ли консоль внизу, и даёт кнопке «Вниз» прокрутить её.
@Observable @MainActor
final class ConsoleScrollState {
    var atBottom = true
    @ObservationIgnored var scrollToBottom: () -> Void = {}
}

/// Консоль на NSTextView: быстро, выделяемый текст, ограничение объёма.
/// Пока пользователь внизу, консоль сама едет за новыми строками; стоит прокрутить вверх — останавливается.
struct ConsoleTextView: NSViewRepresentable {
    let rt: ServerRuntime
    /// Нужен, только если рядом есть кнопка «Вниз» (в журнале установки её нет).
    var scrollState: ConsoleScrollState? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let tv = scroll.documentView as! NSTextView
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = true
        tv.drawsBackground = true
        tv.backgroundColor = NSColor(Theme.console)
        tv.textContainerInset = NSSize(width: 12, height: 10)
        tv.isAutomaticLinkDetectionEnabled = false
        tv.layoutManager?.allowsNonContiguousLayout = true
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(Theme.console)
        scroll.scrollerStyle = .overlay
        scroll.hasHorizontalScroller = false
        context.coordinator.attach(textView: tv, scroll: scroll, rt: rt, state: scrollState)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator {
        private weak var tv: NSTextView?
        private weak var scroll: NSScrollView?
        private weak var rt: ServerRuntime?
        private weak var state: ConsoleScrollState?
        private var listener: UUID?
        private var observers: [NSObjectProtocol] = []
        /// Держимся за низ: новые строки и изменение размера окна прокручивают к концу.
        private var pinned = true
        private var lastClipSize: NSSize = .zero
        private let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        private let maxChars = 600_000

        private lazy var attrs: [ConsoleLine.Level: [NSAttributedString.Key: Any]] = {
            func a(_ hex: UInt32) -> [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: NSColor(Color(hex: hex))] }
            return [.info: a(0xD5E0D7), .warn: a(0xF2C94C), .error: a(0xFF6B6B), .command: a(0x6CB6FF), .system: a(0x6BDB5A)]
        }()

        func attach(textView: NSTextView, scroll: NSScrollView, rt: ServerRuntime, state: ConsoleScrollState?) {
            self.tv = textView
            self.scroll = scroll
            self.rt = rt
            self.state = state
            state?.atBottom = true
            state?.scrollToBottom = { [weak self] in self?.scrollToBottom() }

            let clip = scroll.contentView
            clip.postsBoundsChangedNotifications = true
            textView.postsFrameChangedNotifications = true
            let nc = NotificationCenter.default
            observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clipBoundsChanged() }
            })
            // Текст дорос или перенёсся по новой ширине — если мы внизу, остаёмся внизу.
            observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: textView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.pinned else { return }
                    self.tv?.scrollToEndOfDocument(nil)
                }
            })

            append(rt.console.lines)
            listener = rt.addListener { [weak self] lines in
                guard let self else { return }
                if lines.isEmpty { self.tv?.textStorage?.setAttributedString(NSAttributedString()) }
                else { self.append(lines) }
            }
            // При открытии вкладки вид ещё нулевого размера: прокручиваем, когда SwiftUI его разметит.
            DispatchQueue.main.async { [weak self] in self?.scrollToBottom() }
        }

        func detach() {
            if let listener { rt?.removeListener(listener) }
            listener = nil
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        func scrollToBottom() {
            setPinned(true)
            tv?.scrollToEndOfDocument(nil)
        }

        private var isAtBottom: Bool {
            guard let tv, let scroll else { return true }
            return scroll.documentVisibleRect.maxY >= tv.frame.maxY - 40
        }

        /// Сдвиг области просмотра. Если поменялся её размер — это изменение окна, а не прокрутка:
        /// тогда сохраняем прежнее решение «держаться низа». Иначе низ решает, где сейчас пользователь.
        private func clipBoundsChanged() {
            guard let scroll else { return }
            let size = scroll.contentView.bounds.size
            if size != lastClipSize {
                lastClipSize = size
                if pinned { tv?.scrollToEndOfDocument(nil) }
                return
            }
            setPinned(isAtBottom)
        }

        private func setPinned(_ value: Bool) {
            pinned = value
            if state?.atBottom != value { state?.atBottom = value }
        }

        private func append(_ lines: [ConsoleLine]) {
            guard let tv, let storage = tv.textStorage, !lines.isEmpty else { return }
            let chunk = NSMutableAttributedString()
            for l in lines {
                chunk.append(NSAttributedString(string: l.text + "\n", attributes: attrs[l.level] ?? attrs[.info]!))
            }
            storage.beginEditing()
            storage.append(chunk)
            if storage.length > maxChars {
                let cut = storage.length - maxChars * 3 / 4
                let ns = storage.string as NSString
                let lineEnd = ns.range(of: "\n", options: [], range: NSRange(location: cut, length: ns.length - cut)).location
                storage.deleteCharacters(in: NSRange(location: 0, length: lineEnd == NSNotFound ? cut : lineEnd + 1))
            }
            storage.endEditing()
            if pinned { tv.scrollToEndOfDocument(nil) }
        }
    }
}
