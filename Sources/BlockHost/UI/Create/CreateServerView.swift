import SwiftUI
import UniformTypeIdentifiers

struct CreateServerView: View {
    @Environment(AppStore.self) private var store

    enum Source: Hashable { case fresh, mrpackFile, modrinthPack }

    @State private var source: Source = .fresh
    @State private var name = ""
    @State private var core: ServerCore = .paper
    @State private var versions: [String] = []
    @State private var mcVersion = ""
    @State private var snapshots = false
    @State private var loaders: [LoaderVersion] = []
    @State private var loader: String = ""
    @State private var loadingVersions = false
    @State private var versionError: String?
    @State private var memoryMB = AppStore.shared.defaultMemoryMB
    @State private var settings = InitialSettings()
    @State private var eula = false
    @State private var creating = false

    // .mrpack
    @State private var mrpackURL: URL?
    @State private var mrpackPlan: MrpackImporter.Plan?
    @State private var mrpackError: String?

    // Modrinth модпаки
    @State private var packQuery = ""
    @State private var packHits: [Modrinth.Hit] = []
    @State private var packSelected: Modrinth.Hit?
    @State private var packVersions: [Modrinth.Version] = []
    @State private var packVersion: Modrinth.Version?
    @State private var packLoading = false
    @State private var packSearchTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch source {
                    case .fresh: freshForm
                    case .mrpackFile: mrpackForm
                    case .modrinthPack: modrinthForm
                    }
                    commonForm
                }
                .padding(28)
                .frame(maxWidth: 960, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            createBar
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(tr("Новый сервер", "New server"), tr("шаг 1 из 1", "step 1 of 1"))
                Text(tr("Создать сервер", "Create a server"))
                    .font(.display(28)).tracking(-0.7)
                    .shadow(color: .black.opacity(0.35), radius: 8)
            }
            TabStrip {
                PillTab(title: tr("С нуля", "From scratch"), icon: "sparkles", selected: source == .fresh) { source = .fresh }
                PillTab(title: tr("Модпак из файла", "Modpack file"), icon: "doc.zipper", selected: source == .mrpackFile) { source = .mrpackFile }
                PillTab(title: tr("Модпаки Modrinth", "Modrinth modpacks"), icon: "square.grid.2x2", selected: source == .modrinthPack) { source = .modrinthPack }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                PixelBanner(seed: 7, biome: core.defaultBiome).frame(height: 190).opacity(0.55)
                LinearGradient(colors: [Color.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150)
            }
            .frame(height: 190, alignment: .top)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    // MARK: С нуля

    private var freshForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            Card(title: tr("Ядро", "Server core"), subtitle: tr("Определяет, что можно поставить на сервер: плагины или моды", "Determines what you can install: plugins or mods")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10)], spacing: 10) {
                    ForEach(ServerCore.allCases) { c in
                        CoreCard(core: c, selected: core == c) { core = c }
                    }
                }
            }
            .task(id: "\(core.rawValue)|\(snapshots)") { await loadVersions() }

            Card(title: tr("Версия", "Version")) {
                if let versionError {
                    Banner(kind: .error, text: versionError)
                    Button(tr("Повторить", "Retry")) { Task { await loadVersions() } }.buttonStyle(.mc)
                }
                SettingRow(title: tr("Версия Minecraft", "Minecraft version")) {
                    HStack {
                        if loadingVersions { ProgressView().controlSize(.small) }
                        Picker("", selection: $mcVersion) {
                            ForEach(versions, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden().frame(width: 200)
                        .disabled(versions.isEmpty)
                    }
                }
                SettingRow(title: tr("Показывать снапшоты и пре-релизы", "Show snapshots and pre-releases")) {
                    Toggle("", isOn: $snapshots).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                }
                if core.hasLoaderVersion {
                    SettingRow(title: tr("Версия \(core.displayName)", "\(core.displayName) version"), help: tr("Рекомендуемая выбрана автоматически", "Recommended one is preselected")) {
                        Picker("", selection: $loader) {
                            ForEach(loaders) { l in Text(l.label + (l.recommended ? " ★" : "") + (l.stable ? "" : " (beta)")).tag(l.id) }
                        }
                        .labelsHidden().frame(width: 200)
                        .disabled(loaders.isEmpty)
                    }
                    .task(id: "\(core.rawValue)|\(mcVersion)") { await loadLoaders() }
                }
            }
        }
    }

    private func loadVersions() async {
        loadingVersions = true
        versionError = nil
        do {
            let v = try await VersionService.shared.mcVersions(for: core, snapshots: snapshots)
            versions = v
            if !v.contains(mcVersion) { mcVersion = v.first ?? "" }
        } catch {
            versionError = error.localizedDescription
            versions = []
        }
        loadingVersions = false
    }

    private func loadLoaders() async {
        guard core.hasLoaderVersion, !mcVersion.isEmpty else { loaders = []; return }
        loaders = []
        loader = ""
        let l = (try? await VersionService.shared.loaderVersions(for: core, mc: mcVersion)) ?? []
        loaders = Array(l.prefix(80))
        loader = l.first(where: { $0.recommended })?.id ?? l.first?.id ?? ""
    }

    // MARK: .mrpack

    private var mrpackForm: some View {
        Card(title: tr("Модпак Modrinth (.mrpack)", "Modrinth modpack (.mrpack)"),
             subtitle: tr("Ядро, версия и моды определятся автоматически. Клиентские моды пропускаются.", "Core, version and mods are detected automatically. Client-only mods are skipped.")) {
            HStack {
                Button { pickMrpack() } label: { Label(tr("Выбрать файл…", "Choose file…"), systemImage: "doc.zipper") }.buttonStyle(.mc)
                if let mrpackURL { Text(mrpackURL.lastPathComponent).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary) }
            }
            if let mrpackError { Banner(kind: .error, text: mrpackError) }
            if let p = mrpackPlan { planView(p) }
        }
    }

    private func planView(_ p: MrpackImporter.Plan) -> some View {
        HStack(spacing: 14) {
            CoreBlockIcon(core: p.core, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(p.name) \(p.packVersion)").font(.system(size: 15, weight: .bold))
                Text("\(p.core.displayName) · Minecraft \(p.mcVersion)" + (p.loaderVersion.map { " · \($0)" } ?? "") + " · " +
                     tr("\(p.serverFiles) файлов для сервера", "\(p.serverFiles) server files"))
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
        }
        .padding(12)
        .background(Theme.field)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func pickMrpack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "mrpack") ?? .zip, .zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        mrpackURL = url
        mrpackPlan = nil
        mrpackError = nil
        Task {
            do {
                let (idx, tmp) = try await MrpackImporter.readIndex(url)
                try? FileManager.default.removeItem(at: tmp)
                mrpackPlan = try await MrpackImporter.plan(idx)
                if name.isEmpty { name = mrpackPlan?.name ?? "" }
                if let p = mrpackPlan, p.core == .forge || p.core == .neoforge { memoryMB = max(memoryMB, 4096) }
            } catch { mrpackError = error.localizedDescription }
        }
    }

    // MARK: Modrinth модпаки

    private var modrinthForm: some View {
        Card(title: tr("Модпаки с Modrinth", "Modpacks from Modrinth"), subtitle: tr("Fabric, Forge и NeoForge сборки", "Fabric, Forge and NeoForge packs")) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textMuted)
                TextField(tr("Поиск модпаков", "Search modpacks"), text: $packQuery).textFieldStyle(.plain)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.border))
            .onChange(of: packQuery) { _, _ in
                packSearchTask?.cancel()
                packSearchTask = Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if !Task.isCancelled { await searchPacks() }
                }
            }
            .task { if packHits.isEmpty { await searchPacks() } }

            if let sel = packSelected {
                HStack(spacing: 12) {
                    RemoteIcon(url: sel.iconURL, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sel.title).font(.system(size: 15, weight: .bold))
                        Text(sel.description).font(.system(size: 12)).foregroundStyle(Theme.textMuted).lineLimit(2)
                    }
                    Spacer()
                    Picker("", selection: $packVersion) {
                        ForEach(packVersions) { v in
                            Text("\(v.version_number) · \(v.game_versions.last ?? "") · \(v.loaders.joined(separator: "/"))").tag(Optional(v))
                        }
                    }
                    .labelsHidden().frame(width: 260)
                    Button { packSelected = nil } label: { Image(systemName: "xmark") }.buttonStyle(.mc(.ghost, compact: true))
                }
                .padding(12)
                .background(Theme.field)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            } else {
                LazyVStack(spacing: 6) {
                    if packLoading { ProgressView().padding() }
                    ForEach(packHits) { hit in
                        Button { select(hit) } label: {
                            HStack(spacing: 12) {
                                RemoteIcon(url: hit.iconURL, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.title).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                    Text(hit.description).font(.system(size: 12)).foregroundStyle(Theme.textMuted).lineLimit(1)
                                }
                                Spacer()
                                Text(hit.versions?.last ?? "").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.textSecondary)
                                Image(systemName: "chevron.right").foregroundStyle(Theme.textMuted)
                            }
                            .padding(10)
                            .background(Color.white.opacity(0.035))
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func searchPacks() async {
        packLoading = true
        let r = try? await Modrinth.search(query: packQuery, projectType: "modpack", loaders: ["fabric", "forge", "neoforge"],
                                           mcVersion: nil, serverOnly: true, sort: packQuery.isEmpty ? .downloads : .relevance, offset: 0, limit: 25)
        packHits = r?.hits ?? []
        packLoading = false
    }

    private func select(_ hit: Modrinth.Hit) {
        packSelected = hit
        packVersions = []
        packVersion = nil
        if name.isEmpty { name = hit.title }
        Task {
            let v = (try? await Modrinth.versions(project: hit.project_id, loaders: nil, mcVersion: nil)) ?? []
            packVersions = v.filter { !$0.loaders.contains("quilt") || $0.loaders.count > 1 }
            packVersion = packVersions.first(where: { $0.version_type == "release" }) ?? packVersions.first
        }
    }

    // MARK: Общие настройки

    private var commonForm: some View {
        Card(title: tr("Основные настройки", "Basic settings"), subtitle: tr("Всё это можно изменить позже", "You can change all of this later")) {
            SettingRow(title: tr("Название", "Name")) {
                TextField(tr("Мой сервер", "My server"), text: $name).textFieldStyle(.mc).frame(width: 280)
            }
            SettingRow(title: tr("Память", "Memory"), help: tr("В этом Mac \(formatMB(ProcessStats.physicalMemoryMB))", "This Mac has \(formatMB(ProcessStats.physicalMemoryMB))")) {
                HStack {
                    Slider(value: Binding(get: { Double(memoryMB) }, set: { memoryMB = Int($0 / 256) * 256 }),
                           in: 1024...Double(max(2048, min(65536, ProcessStats.physicalMemoryMB - 1024))), step: 256)
                        .tint(Theme.accent).frame(width: 220)
                    Text(formatMB(memoryMB)).font(.system(size: 13, weight: .bold).monospacedDigit()).frame(width: 64, alignment: .trailing)
                }
            }
            if source == .fresh {
                SettingRow(title: tr("Режим игры", "Game mode")) {
                    Picker("", selection: $settings.gamemode) {
                        Text(tr("Выживание", "Survival")).tag("survival")
                        Text(tr("Творческий", "Creative")).tag("creative")
                        Text(tr("Приключение", "Adventure")).tag("adventure")
                    }.labelsHidden().frame(width: 200)
                }
                SettingRow(title: tr("Сложность", "Difficulty")) {
                    Picker("", selection: $settings.difficulty) {
                        Text(tr("Мирная", "Peaceful")).tag("peaceful")
                        Text(tr("Лёгкая", "Easy")).tag("easy")
                        Text(tr("Нормальная", "Normal")).tag("normal")
                        Text(tr("Сложная", "Hard")).tag("hard")
                    }.labelsHidden().frame(width: 200)
                }
                SettingRow(title: tr("Сид мира", "World seed"), help: tr("Пусто — случайный", "Empty for random")) {
                    TextField("", text: $settings.seed).textFieldStyle(.mc).frame(width: 200)
                }
            }
            SettingRow(title: tr("Максимум игроков", "Max players")) {
                Stepper("\(settings.maxPlayers)", value: $settings.maxPlayers, in: 1...500)
            }
            SettingRow(title: tr("Порт", "Port")) {
                TextField("", value: $settings.port, format: .number.grouping(.never)).textFieldStyle(.mc).frame(width: 100)
            }
            SettingRow(title: tr("Только лицензия", "Online mode (licensed only)"), help: tr("Выключите, если друзья играют через пиратские лаунчеры", "Turn off if friends use non-premium launchers")) {
                Toggle("", isOn: $settings.onlineMode).toggleStyle(.switch).tint(Theme.accent).labelsHidden()
            }
            Divider().overlay(Color.white.opacity(0.05))
            HStack(spacing: 8) {
                Toggle(isOn: $eula) {
                    Text(tr("Я принимаю ", "I accept the ")) + Text(tr("лицензионное соглашение Minecraft (EULA)", "Minecraft EULA")).foregroundColor(Theme.link)
                }
                .toggleStyle(.checkbox)
                Link(destination: URL(string: "https://aka.ms/MinecraftEULA")!) { Image(systemName: "arrow.up.right.square") }
                    .foregroundStyle(Theme.link)
            }
        }
    }

    // MARK: Создание

    private var canCreate: Bool {
        guard eula, !creating else { return false }
        switch source {
        case .fresh: return !mcVersion.isEmpty && (!core.hasLoaderVersion || !loader.isEmpty)
        case .mrpackFile: return mrpackPlan != nil
        case .modrinthPack: return packVersion?.primaryFile != nil
        }
    }

    private var createBar: some View {
        HStack {
            if !eula {
                Text(tr("Отметьте согласие с EULA, чтобы продолжить", "Accept the EULA to continue"))
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
            }
            Spacer()
            Button(creating ? tr("Подготовка…", "Preparing…") : tr("Создать сервер", "Create server"), action: create)
                .buttonStyle(PlayButtonStyle(kind: .accent))
                .disabled(!canCreate)
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(height: 86)
        .background(Theme.sidebar.opacity(0.9))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func create() {
        settings.acceptEULA = eula
        let finalName = name.trimmingCharacters(in: .whitespaces)
        switch source {
        case .fresh:
            store.createServer(name: finalName.isEmpty ? "\(core.displayName) \(mcVersion)" : finalName, core: core, mcVersion: mcVersion,
                               loaderVersion: core.hasLoaderVersion ? loader : nil, memoryMB: memoryMB, settings: settings)
        case .mrpackFile:
            guard let url = mrpackURL else { return }
            creating = true
            Task {
                await store.createFromMrpack(url, memoryMB: memoryMB, settings: settings, nameOverride: finalName)
                creating = false
            }
        case .modrinthPack:
            guard let file = packVersion?.primaryFile else { return }
            creating = true
            Task {
                do {
                    let dest = Paths.cache.appendingPathComponent(file.filename)
                    try await HTTP.download(file.url, to: dest, sha1: file.hashes["sha1"])
                    await store.createFromMrpack(dest, memoryMB: memoryMB, settings: settings, nameOverride: finalName)
                    try? FileManager.default.removeItem(at: dest)
                } catch {
                    store.alert = error.localizedDescription
                }
                creating = false
            }
        }
    }
}

struct CoreCard: View {
    let core: ServerCore
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                CoreBlockIcon(core: core, size: 40)
                    .frame(width: 50, height: 50)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Color.white.opacity(0.05)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(core.displayName).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.text)
                        if let k = core.contentKind {
                            Text(k.title.uppercased()).font(.mono(9.5)).tracking(1).foregroundStyle(selected ? Theme.accentText : Theme.textMuted)
                        }
                    }
                    Text(core.summary).font(.system(size: 11.5)).foregroundStyle(Theme.textMuted).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? Theme.accent : Theme.textMuted.opacity(0.5))
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius)
                .fill(selected ? Theme.accent.opacity(0.12) : (hover ? Color.white.opacity(0.05) : Color.white.opacity(0.025))))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius)
                .strokeBorder(selected ? Theme.accent.opacity(0.7) : Theme.hairline, lineWidth: selected ? 1.5 : 1))
            .shadow(color: selected ? Theme.accent.opacity(0.25) : .clear, radius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
