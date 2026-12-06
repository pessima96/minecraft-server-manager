import SwiftUI

struct NetworkTab: View {
    let rt: ServerRuntime
    @State private var localIP = NetworkInfo.localIPv4()
    @State private var publicIP: String?
    @State private var loadingPublic = false
    @State private var upnpBusy = false
    @State private var upnpResult: UPnP.Result?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                lanCard
                internetCard
                tipsCard
            }
            .padding(28)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func addressRow(_ title: String, _ value: String?) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value ?? "—").font(.system(size: 16, weight: .heavy, design: .monospaced)).textSelection(.enabled)
            Button(tr("Копировать", "Copy")) { if let value { copyToPasteboard(value) } }
                .buttonStyle(.mc(.secondary, compact: true))
                .disabled(value == nil)
        }
    }

    private var lanCard: some View {
        Card(title: tr("Игра на одном компьютере или в одной сети", "Same computer or home network"),
             subtitle: tr("В Minecraft: Сетевая игра → Добавить сервер → введите адрес.", "In Minecraft: Multiplayer → Add Server → enter the address.")) {
            addressRow(tr("На этом Mac", "On this Mac"), "localhost" + (rt.port == 25565 ? "" : ":\(rt.port)"))
            addressRow(tr("В домашней сети (Wi‑Fi)", "Home network (Wi‑Fi)"), localIP.map { $0 + (rt.port == 25565 ? "" : ":\(rt.port)") })
        }
    }

    private var internetCard: some View {
        Card(title: tr("Игра с друзьями через интернет", "Play with friends over the internet"),
             subtitle: tr("Друзьям нужен ваш внешний IP и открытый порт \(rt.port) на роутере.", "Friends need your public IP and port \(rt.port) open on the router.")) {
            HStack {
                Text(tr("Внешний IP", "Public IP")).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                Spacer()
                if loadingPublic { ProgressView().controlSize(.small) }
                if let publicIP {
                    Text(publicIP + (rt.port == 25565 ? "" : ":\(rt.port)")).font(.system(size: 16, weight: .heavy, design: .monospaced)).textSelection(.enabled)
                    Button(tr("Копировать", "Copy")) { copyToPasteboard(publicIP + (rt.port == 25565 ? "" : ":\(rt.port)")) }
                        .buttonStyle(.mc(.secondary, compact: true))
                } else {
                    Button(tr("Узнать внешний IP", "Get public IP")) {
                        loadingPublic = true
                        Task { publicIP = await NetworkInfo.publicIP(); loadingPublic = false }
                    }
                    .buttonStyle(.mc(.secondary, compact: true))
                }
            }
            Divider().overlay(Color.white.opacity(0.05))
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Автоматический проброс порта (UPnP)", "Automatic port forwarding (UPnP)")).font(.system(size: 13, weight: .semibold))
                Text(tr("BlockHost попросит роутер открыть порт \(rt.port). Работает, если UPnP включён в настройках роутера. macOS может спросить разрешение на доступ к локальной сети — разрешите.",
                        "BlockHost asks your router to open port \(rt.port). Works if UPnP is enabled on the router. macOS may ask for Local Network access — allow it."))
                    .font(.system(size: 12)).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(tr("Открыть порт", "Open port")) { runUPnP(open: true) }.buttonStyle(.mcPrimary).disabled(upnpBusy)
                    Button(tr("Закрыть порт", "Close port")) { runUPnP(open: false) }.buttonStyle(.mc).disabled(upnpBusy)
                    if upnpBusy { ProgressView().controlSize(.small) }
                    Spacer()
                    Toggle(tr("Открывать при каждом запуске", "Open on every start"), isOn: Binding(get: { rt.config.upnpOnStart }, set: { rt.config.upnpOnStart = $0; rt.saveConfig() }))
                        .toggleStyle(.checkbox)
                }
                if let r = upnpResult {
                    Banner(kind: r.ok ? ((r.externalIP.map(NetworkInfo.isPrivateOrCGNAT) ?? false) ? .warning : .success) : .error, text: r.message)
                }
            }
        }
    }

    private var tipsCard: some View {
        Card(title: tr("Если друзья не могут подключиться", "If friends can't connect")) {
            VStack(alignment: .leading, spacing: 8) {
                tip("1", tr("Проверьте, что сервер запущен и вы сами заходите по адресу из домашней сети.", "Make sure the server is running and you can join via the home network address."))
                tip("2", tr("Если macOS спросила «Разрешить входящие подключения для java» — нажмите «Разрешить». Иначе: Системные настройки → Сеть → Файрвол.", "If macOS asked to allow incoming connections for java — click Allow. Otherwise: System Settings → Network → Firewall."))
                tip("3", tr("Если UPnP не сработал, пробросьте TCP-порт \(rt.port) на адрес \(localIP ?? "вашего Mac") вручную в настройках роутера.", "If UPnP failed, forward TCP port \(rt.port) to \(localIP ?? "your Mac") manually in the router settings."))
                tip("4", tr("Если у провайдера «серый» IP (CGNAT), проброс не поможет — используйте туннель: playit.gg, ZeroTier, Radmin VPN или Hamachi.", "If your ISP uses CGNAT, port forwarding won't help — use a tunnel: playit.gg, ZeroTier, Radmin VPN or Hamachi."))
                tip("5", tr("Для пиратских лаунчеров отключите «Только лицензия» в настройках (online-mode).", "For non-premium launchers disable \"Online mode\" in settings."))
            }
        }
    }

    private func tip(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n).font(.system(size: 11, weight: .heavy)).frame(width: 20, height: 20).background(Theme.panelLight).clipShape(RoundedRectangle(cornerRadius: 3))
            Text(text).font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func runUPnP(open: Bool) {
        upnpBusy = true
        let port = rt.port
        Task {
            upnpResult = open ? await UPnP.shared.openPort(port) : await UPnP.shared.closePort(port)
            if open, let ext = upnpResult?.externalIP, !NetworkInfo.isPrivateOrCGNAT(ext) { publicIP = publicIP ?? ext }
            upnpBusy = false
        }
    }
}
