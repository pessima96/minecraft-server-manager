import SwiftUI

struct AppSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Localizer.self) private var loc
    @State private var java = JavaManager.shared
    @State private var sizes: [Int: Int64] = [:]
    @State private var downloading: Int?
    @State private var javaError: String?

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow("BlockHost", tr("приложение", "application"))
                Text(tr("Настройки", "Settings")).font(.display(28)).tracking(-0.7)
                    .shadow(color: .black.opacity(0.35), radius: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 20)
            .background(alignment: .top) {
                ZStack(alignment: .top) {
                    PixelBanner(seed: 3, biome: .dusk).frame(height: 160).opacity(0.5)
                    LinearGradient(colors: [Color.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130)
                }
                .frame(height: 160, alignment: .top)
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Card(title: tr("Интерфейс", "Interface")) {
                        SettingRow(title: tr("Язык", "Language")) {
                            Picker("", selection: Binding(get: { loc.language }, set: { loc.setLanguage($0) })) {
                                ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                            }.labelsHidden().frame(width: 200)
                        }
                        SettingRow(title: tr("Иконка в строке меню", "Menu bar icon"), help: tr("Управление серверами, когда окно закрыто", "Control servers while the window is closed")) {
                            Toggle("", isOn: $store.showMenuBarIcon).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                        }
                    }

                    Card(title: tr("Серверы", "Servers")) {
                        SettingRow(title: tr("Папка с серверами", "Servers folder"), help: store.serversRoot.path) {
                            HStack {
                                Button(tr("Изменить…", "Change…"), action: chooseRoot).buttonStyle(.mc)
                                Button { store.open(store.serversRoot) } label: { Image(systemName: "folder") }.buttonStyle(.mc(.ghost))
                            }
                        }
                        SettingRow(title: tr("Память по умолчанию", "Default memory"), help: tr("Для новых серверов", "For new servers")) {
                            Picker("", selection: $store.defaultMemoryMB) {
                                ForEach([1024, 2048, 3072, 4096, 6144, 8192, 12288, 16384].filter { $0 < ProcessStats.physicalMemoryMB }, id: \.self) {
                                    Text(formatMB($0)).tag($0)
                                }
                            }.labelsHidden().frame(width: 140)
                        }
                    }

                    Card(title: "Java", subtitle: tr("BlockHost сам скачивает нужную Java (Azul Zulu) для каждой версии Minecraft.",
                                                     "BlockHost downloads the right Java (Azul Zulu) for each Minecraft version.")) {
                        if let javaError { Banner(kind: .error, text: javaError) }
                        ForEach(JavaManager.supportedMajors, id: \.self) { major in
                            let rt = java.runtimes.first { $0.major == major }
                            HStack {
                                Text("Java \(major)").font(.system(size: 13, weight: .semibold)).frame(width: 80, alignment: .leading)
                                Text(usage(major)).font(.system(size: 11.5)).foregroundStyle(Theme.textMuted)
                                Spacer()
                                if let rt {
                                    Text("\(rt.version) · \(sizes[major].map(formatBytes) ?? "…")").font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                                    Button { java.remove(major); sizes[major] = nil } label: { Image(systemName: "trash") }
                                        .buttonStyle(.mc(.ghost, compact: true))
                                        .disabled(store.servers.contains { $0.state.isActive && $0.config.javaMajor == major })
                                } else if downloading == major {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Button(tr("Скачать", "Download")) { download(major) }.buttonStyle(.mc(.secondary, compact: true))
                                        .disabled(downloading != nil)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                    .task { computeSizes() }

                    Card(title: tr("О программе", "About")) {
                        Text("BlockHost \(AppInfo.version) — " + tr("нативный менеджер серверов Minecraft для macOS.", "a native Minecraft server manager for macOS."))
                            .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                        Text(tr("Не связан с Mojang Studios или Microsoft. Minecraft — товарный знак Mojang Studios.",
                                "Not affiliated with Mojang Studios or Microsoft. Minecraft is a trademark of Mojang Studios."))
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textMuted)
                    }
                }
                .padding(28)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func usage(_ major: Int) -> String {
        switch major {
        case 8: return tr("Minecraft 1.16.5 и старше", "Minecraft 1.16.5 and older")
        case 11: return tr("редко нужна", "rarely needed")
        case 17: return "Minecraft 1.17 – 1.20.4"
        case 21: return "Minecraft 1.20.5 – 1.21.x"
        case 25: return tr("Minecraft 26.x и новее", "Minecraft 26.x and newer")
        default: return ""
        }
    }

    private func computeSizes() {
        for r in java.runtimes where sizes[r.major] == nil {
            sizes[r.major] = java.size(of: r.major)
        }
    }

    private func download(_ major: Int) {
        downloading = major
        javaError = nil
        Task {
            do { _ = try await java.ensure(major) { _, _ in } } catch { javaError = error.localizedDescription }
            downloading = nil
            computeSizes()
        }
    }

    private func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = store.serversRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.changeServersRoot(url)
    }
}
