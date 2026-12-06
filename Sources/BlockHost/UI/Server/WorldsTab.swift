import SwiftUI

struct WorldsTab: View {
    let rt: ServerRuntime
    @State private var backups: [BackupInfo] = []
    @State private var worldSize: Int64?
    @State private var error: String?
    @State private var info: String?
    @State private var confirmReset = false
    @State private var newSeed = ""
    @State private var restoreTarget: BackupInfo?
    @State private var working = false

    private var worlds: [String] { BackupManager.worldFolders(serverDir: rt.dir, levelName: rt.levelName) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let error { Banner(kind: .error, text: error) }
                if let info { Banner(kind: .success, text: info) }
                worldCard
                backupCard
                scheduleCard
            }
            .padding(28)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear(perform: refresh)
        .onChange(of: rt.backupInProgress) { _, v in if !v { refresh() } }
        .confirmationDialog(tr("Сбросить мир?", "Reset the world?"), isPresented: $confirmReset) {
            Button(tr("Сбросить (старый мир — в Корзину)", "Reset (old world goes to Trash)"), role: .destructive, action: resetWorld)
        } message: {
            Text(tr("При следующем запуске будет сгенерирован новый мир.", "A new world will be generated on next start."))
        }
        .confirmationDialog(tr("Восстановить бэкап?", "Restore backup?"), isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } })) {
            Button(tr("Восстановить", "Restore"), role: .destructive) { if let b = restoreTarget { restore(b) } }
        } message: {
            Text(tr("Текущий мир будет перемещён в Корзину и заменён миром из бэкапа.", "The current world will be moved to Trash and replaced by the backup."))
        }
    }

    private func refresh() {
        backups = BackupManager.list(serverDir: rt.dir)
        let dir = rt.dir, names = worlds
        Task.detached(priority: .utility) {
            let size = names.reduce(Int64(0)) { $0 + Paths.directorySize(dir.appendingPathComponent($1)) }
            await MainActor.run { worldSize = size }
        }
    }

    private var worldCard: some View {
        Card(title: tr("Мир «\(rt.levelName)»", "World \"\(rt.levelName)\""),
             subtitle: worlds.isEmpty ? tr("Мир будет создан при первом запуске", "World will be created on first start")
                                      : tr("Размер: ", "Size: ") + (worldSize.map(formatBytes) ?? "…") + " · " + worlds.joined(separator: ", ")) {
            HStack(spacing: 10) {
                Button { importWorld() } label: { Label(tr("Загрузить свой мир…", "Import a world…"), systemImage: "square.and.arrow.down") }
                    .buttonStyle(.mc)
                    .disabled(rt.state.isActive)
                Button { confirmReset = true } label: { Label(tr("Новый мир", "New world"), systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.mc)
                    .disabled(rt.state.isActive || worlds.isEmpty)
                Spacer()
                Button { AppStore.shared.open(rt.dir.appendingPathComponent(rt.levelName)) } label: { Label(tr("Открыть папку", "Open folder"), systemImage: "folder") }
                    .buttonStyle(.mc(.ghost))
                    .disabled(worlds.isEmpty)
            }
            if rt.state.isActive {
                Text(tr("Остановите сервер, чтобы заменить или сбросить мир.", "Stop the server to replace or reset the world."))
                    .font(.system(size: 11.5)).foregroundStyle(Theme.textMuted)
            }
            HStack {
                Text(tr("Сид для нового мира", "Seed for a new world")).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                TextField(tr("случайный", "random"), text: $newSeed).textFieldStyle(.mc).frame(width: 220)
                Text(tr("используется при «Новый мир»", "used by \"New world\"")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private var backupCard: some View {
        Card(title: tr("Резервные копии", "Backups"), subtitle: "\(backups.count) · " + formatBytes(backups.reduce(0) { $0 + $1.size })) {
            HStack(spacing: 10) {
                Button {
                    Task { if await rt.createBackup() { info = tr("Бэкап создан.", "Backup created.") } else { error = tr("Не удалось создать бэкап — подробности в консоли.", "Backup failed — see console.") }; refresh() }
                } label: { Label(tr("Создать бэкап сейчас", "Back up now"), systemImage: "externaldrive.badge.plus") }
                    .buttonStyle(.mcPrimary)
                    .disabled(rt.backupInProgress || working)
                if rt.backupInProgress { ProgressView().controlSize(.small); Text(tr("Архивируем…", "Archiving…")).font(.system(size: 12)).foregroundStyle(Theme.textMuted) }
                Spacer()
                Button { AppStore.shared.open(BackupManager.folder(rt.dir)) } label: { Label(tr("Папка бэкапов", "Backups folder"), systemImage: "folder") }
                    .buttonStyle(.mc(.ghost))
            }
            VStack(spacing: 2) {
                ForEach(backups) { b in
                    HStack(spacing: 12) {
                        Image(systemName: b.name.hasPrefix("full_") ? "shippingbox.fill" : "globe.europe.africa.fill").foregroundStyle(Theme.textSecondary).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(b.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 13, weight: .semibold))
                            Text((b.name.hasPrefix("full_") ? tr("Весь сервер", "Full server") : tr("Только мир", "World only")) + " · " + formatBytes(b.size))
                                .font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                        Button(tr("Восстановить", "Restore")) { restoreTarget = b }
                            .buttonStyle(.mc(.secondary, compact: true))
                            .disabled(rt.state.isActive || working)
                        Button { AppStore.shared.reveal(b.url) } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.mc(.ghost, compact: true))
                        Button {
                            try? FileManager.default.trashItem(at: b.url, resultingItemURL: nil)
                            refresh()
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.mc(.ghost, compact: true))
                    }
                    .padding(.vertical, 5)
                }
                if backups.isEmpty {
                    Text(tr("Бэкапов пока нет.", "No backups yet.")).font(.system(size: 13)).foregroundStyle(Theme.textMuted)
                }
            }
        }
    }

    private var scheduleCard: some View {
        @Bindable var rt = rt
        return Card(title: tr("Автоматические бэкапы", "Automatic backups"), subtitle: tr("Делаются, пока сервер запущен", "Made while the server is running")) {
            SettingRow(title: tr("Включить", "Enabled")) {
                Toggle("", isOn: Binding(get: { rt.config.backupEnabled }, set: { rt.config.backupEnabled = $0; persist() }))
                    .toggleStyle(.switch).tint(Theme.accent).labelsHidden()
            }
            SettingRow(title: tr("Интервал", "Interval")) {
                Picker("", selection: Binding(get: { rt.config.backupIntervalHours }, set: { rt.config.backupIntervalHours = $0; persist() })) {
                    ForEach([1, 2, 3, 6, 12, 24], id: \.self) { h in Text(tr("каждые \(h) ч", "every \(h) h")).tag(h) }
                }.labelsHidden().frame(width: 160)
            }
            SettingRow(title: tr("Хранить последних", "Keep last"), help: tr("Старые автоматически удаляются", "Older ones are deleted automatically")) {
                Picker("", selection: Binding(get: { rt.config.backupKeep }, set: { rt.config.backupKeep = $0; persist() })) {
                    ForEach([3, 5, 10, 20, 50], id: \.self) { Text("\($0)").tag($0) }
                }.labelsHidden().frame(width: 160)
            }
            SettingRow(title: tr("Включать весь сервер", "Include whole server"), help: tr("Конфиги, моды и плагины вместе с миром", "Configs, mods and plugins along with the world")) {
                Toggle("", isOn: Binding(get: { rt.config.backupIncludeAll }, set: { rt.config.backupIncludeAll = $0; persist() }))
                    .toggleStyle(.switch).tint(Theme.accent).labelsHidden()
            }
        }
    }

    private func persist() {
        rt.saveConfig()
        rt.scheduleBackups()
    }

    private func resetWorld() {
        do {
            try BackupManager.resetWorld(serverDir: rt.dir, levelName: rt.levelName)
            var p = rt.properties
            p["level-seed"] = newSeed
            try rt.saveProperties(p)
            info = tr("Мир сброшен. Новый будет создан при запуске.", "World reset. A new one will be generated on start.")
            error = nil
        } catch { self.error = error.localizedDescription }
        refresh()
    }

    private func importWorld() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = tr("Выберите папку мира (в ней должен быть level.dat). Миры одиночной игры лежат в ~/Library/Application Support/minecraft/saves",
                           "Choose a world folder (with level.dat). Singleplayer worlds are in ~/Library/Application Support/minecraft/saves")
        let saves = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/minecraft/saves")
        if FileManager.default.fileExists(atPath: saves.path) { panel.directoryURL = saves }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try BackupManager.importWorld(from: url, serverDir: rt.dir, levelName: rt.levelName)
            info = tr("Мир «\(url.lastPathComponent)» загружен.", "World \"\(url.lastPathComponent)\" imported.")
            error = nil
        } catch { self.error = error.localizedDescription }
        refresh()
    }

    private func restore(_ b: BackupInfo) {
        working = true
        Task {
            do {
                try await BackupManager.restore(b, serverDir: rt.dir, levelName: rt.levelName)
                info = tr("Бэкап восстановлен.", "Backup restored.")
                error = nil
            } catch { self.error = error.localizedDescription }
            working = false
            refresh()
        }
    }
}
