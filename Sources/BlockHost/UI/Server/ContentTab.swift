import SwiftUI
import UniformTypeIdentifiers

struct ContentTab: View {
    let rt: ServerRuntime
    enum Mode: Hashable { case installed, browse }
    @State private var mode: Mode = .installed
    @State private var installed: [InstalledContent] = []
    @State private var installedIds: Set<String> = []
    @State private var error: String?
    @State private var info: String?

    // Каталог
    @State private var query = ""
    @State private var sort: Modrinth.Sort = .relevance
    @State private var hits: [Modrinth.Hit] = []
    @State private var total = 0
    @State private var loading = false
    @State private var installing: Set<String> = []
    @State private var progress: [String: ContentInstallProgress] = [:]
    @State private var searchTask: Task<Void, Never>?

    private var kind: ContentKind { rt.config.core.contentKind ?? .mods }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TabStrip {
                    TabButton(title: tr("Установленные", "Installed") + " (\(installed.count))", selected: mode == .installed) { mode = .installed }
                    TabButton(title: tr("Каталог Modrinth", "Modrinth catalog"), selected: mode == .browse) { mode = .browse }
                }
                Spacer()
                if mode == .installed {
                    Button { importJar() } label: { Label(tr("Добавить .jar", "Add .jar"), systemImage: "plus") }.buttonStyle(.mc(.secondary, compact: true))
                    Button { AppStore.shared.open(rt.dir.appendingPathComponent(kind.folder)) } label: { Label(tr("Папка", "Folder"), systemImage: "folder") }
                        .buttonStyle(.mc(.ghost, compact: true))
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .background(Theme.content)

            VStack(alignment: .leading, spacing: 10) {
                if let error { Banner(kind: .error, text: error) }
                if let info { Banner(kind: .success, text: info) }
                if rt.state.isActive { Banner(kind: .info, text: tr("Изменения применятся после перезапуска сервера.", "Changes apply after a server restart.")) }
            }
            .padding(.horizontal, 28)
            .padding(.top, (error != nil || info != nil || rt.state.isActive) ? 12 : 0)

            switch mode {
            case .installed: installedList
            case .browse: browser
            }
        }
        .onAppear(perform: reloadInstalled)
    }

    private func reloadInstalled() {
        installed = ContentManager.list(serverDir: rt.dir, kind: kind)
        installedIds = ContentManager.installedProjectIds(rt.dir)
    }

    // MARK: Установленные

    private var installedList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                if installed.isEmpty {
                    VStack(spacing: 12) {
                        Text(tr("Пока ничего не установлено", "Nothing installed yet")).font(.system(size: 16, weight: .bold))
                        Text(tr("Найдите \(kind == .mods ? "моды" : "плагины") в каталоге Modrinth и установите в один клик.",
                                "Find \(kind == .mods ? "mods" : "plugins") in the Modrinth catalog and install in one click."))
                            .font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                        Button(tr("Открыть каталог", "Open catalog")) { mode = .browse }.buttonStyle(.mcPrimary)
                    }
                    .padding(.top, 60)
                }
                ForEach(installed) { item in
                    HStack(spacing: 14) {
                        RemoteIcon(url: item.meta?.value.iconURL.flatMap(URL.init(string:)), size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(item.enabled ? .white : Theme.textMuted)
                            Text([item.meta?.value.version, item.baseName, formatBytes(item.size)].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { item.enabled }, set: { on in
                            do { try ContentManager.setEnabled(item, on, serverDir: rt.dir, kind: kind) } catch { self.error = error.localizedDescription }
                            reloadInstalled()
                        }))
                        .toggleStyle(.switch).tint(Theme.accent).labelsHidden()
                        .help(item.enabled ? tr("Выключить", "Disable") : tr("Включить", "Enable"))
                        if let m = item.meta {
                            if installing.contains(m.value.projectId) {
                                InstallProgressView(progress: progress[m.value.projectId], mainTitle: m.value.title).frame(width: 150)
                            } else {
                                Button { install(projectId: m.value.projectId, title: m.value.title, icon: m.value.iconURL) } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                                    .buttonStyle(.mc(.ghost, compact: true))
                                    .help(tr("Обновить до последней версии", "Update to latest version"))
                            }
                        }
                        Button {
                            do { try ContentManager.remove(item, serverDir: rt.dir, kind: kind) } catch { self.error = error.localizedDescription }
                            reloadInstalled()
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.mc(.ghost, compact: true))
                            .help(tr("Удалить (в Корзину)", "Remove (to Trash)"))
                    }
                    .padding(12)
                    .background(Theme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                }
            }
            .padding(28)
        }
    }

    private func importJar() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "jar") ?? .data]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for u in panel.urls {
            do { try ContentManager.importJar(u, serverDir: rt.dir, kind: kind) } catch { self.error = error.localizedDescription }
        }
        reloadInstalled()
    }

    // MARK: Каталог

    private var browser: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.textMuted)
                    TextField(tr("Поиск \(kind == .mods ? "модов" : "плагинов") для \(rt.config.core.displayName) \(rt.config.mcVersion)",
                                 "Search \(kind == .mods ? "mods" : "plugins") for \(rt.config.core.displayName) \(rt.config.mcVersion)"), text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit { search(reset: true) }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Theme.field)
                .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall).strokeBorder(Theme.border))
                Picker("", selection: $sort) {
                    ForEach(Modrinth.Sort.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().frame(width: 190)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(hits) { hit in
                        HitRow(hit: hit, installed: installedIds.contains(hit.project_id), installing: installing.contains(hit.project_id),
                               progress: progress[hit.project_id]) {
                            install(projectId: hit.project_id, title: hit.title, icon: hit.icon_url)
                        }
                    }
                    if loading { ProgressView().padding() }
                    if !loading && hits.isEmpty {
                        Text(tr("Ничего не найдено.", "Nothing found.")).foregroundStyle(Theme.textMuted).padding(.top, 40)
                    }
                    if !loading && hits.count < total {
                        Button(tr("Показать ещё", "Load more")) { search(reset: false) }.buttonStyle(.mc).padding()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 20)
            }
        }
        .onAppear { if hits.isEmpty { search(reset: true) } }
        .onChange(of: sort) { _, _ in search(reset: true) }
        .onChange(of: query) { _, _ in
            searchTask?.cancel()
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if !Task.isCancelled { search(reset: true) }
            }
        }
    }

    private func search(reset: Bool) {
        let offset = reset ? 0 : hits.count
        loading = true
        let q = query, s = sort
        Task {
            do {
                let r = try await Modrinth.search(query: q, projectType: kind.modrinthType, loaders: rt.config.core.modrinthLoaders,
                                                  mcVersion: rt.config.mcVersion, serverOnly: kind == .mods, sort: s, offset: offset)
                if reset { hits = r.hits } else { hits += r.hits }
                total = r.total_hits
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }

    private func install(projectId: String, title: String, icon: String?) {
        installing.insert(projectId)
        progress[projectId] = nil
        info = nil
        Task {
            do {
                let names = try await ContentManager.install(projectId: projectId, title: title, iconURL: icon, serverDir: rt.dir,
                                                             core: rt.config.core, mcVersion: rt.config.mcVersion) { p in
                    Task { @MainActor in
                        if installing.contains(projectId) { progress[projectId] = p }
                    }
                }
                info = tr("Установлено: ", "Installed: ") + names.joined(separator: ", ")
                error = nil
            } catch {
                self.error = "\(title): " + error.localizedDescription
            }
            installing.remove(projectId)
            progress[projectId] = nil
            reloadInstalled()
        }
    }
}

struct HitRow: View {
    let hit: Modrinth.Hit
    let installed: Bool
    let installing: Bool
    var progress: ContentInstallProgress? = nil
    let install: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RemoteIcon(url: hit.iconURL, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(hit.title).font(.system(size: 14.5, weight: .bold))
                    if let a = hit.author { Text(tr("от \(a)", "by \(a)")).font(.system(size: 11.5)).foregroundStyle(Theme.textMuted) }
                }
                Text(hit.description).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary).lineLimit(2)
                HStack(spacing: 10) {
                    Label(compact(hit.downloads), systemImage: "arrow.down.circle").font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                    if hit.server_side == "required" {
                        Text(tr("нужен на сервере", "server-side")).font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.greenLight)
                    }
                }
            }
            Spacer()
            Group {
                if installing {
                    InstallProgressView(progress: progress, mainTitle: hit.title)
                } else if installed {
                    Label(tr("Установлено", "Installed"), systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.greenLight)
                } else {
                    Button(tr("Установить", "Install"), action: install).buttonStyle(.mc(.primary, compact: true))
                }
            }
            .frame(width: 150)
            .padding(.top, 8)
        }
        .padding(12)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func compact(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.0fK", Double(n) / 1_000) }
        return "\(n)"
    }
}

/// Полоса установки мода: проценты и скорость; если качается зависимость — её название сверху.
struct InstallProgressView: View {
    let progress: ContentInstallProgress?
    let mainTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let p = progress, p.title != mainTitle {
                Text(tr("Зависимость: ", "Dependency: ") + p.title)
                    .font(.system(size: 10.5)).foregroundStyle(Theme.textSecondary).lineLimit(1).truncationMode(.middle)
            }
            MCProgressBar(value: progress?.fraction)
            Text(progress?.detail ?? tr("Подготовка…", "Preparing…"))
                .font(.mono(10.5)).foregroundStyle(Theme.textMuted).lineLimit(1)
                .monospacedDigit()
        }
        .help(progress.map { tr("Скачивается: ", "Downloading: ") + $0.title } ?? "")
    }
}

struct RemoteIcon: View {
    let url: URL?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().interpolation(.medium).scaledToFill() }
                    else { placeholder }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall))
    }

    private var placeholder: some View {
        ZStack {
            Theme.panelLight
            Image(systemName: "shippingbox.fill").foregroundStyle(Theme.textMuted)
        }
    }
}
