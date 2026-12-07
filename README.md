# BlockHost

A native macOS app for running Minecraft: Java Edition servers. Pick a server core and a version,
and BlockHost downloads the right Java and the server, then lets you configure everything from the
UI: no text editors, no terminal.

![Server overview](docs/screenshots/overview.jpg)

Built with SwiftUI, no Electron or web views: the app itself uses about 50 MB of RAM and the
binary is around 2 MB. The look borrows from the official Minecraft Launcher (sidebar, tabs,
full-width key art, blocky 3D buttons and the big green START button) and from the Horizon
launcher (dark palette, monospace labels, numbered lists, pixel-art sunsets), in green.

## Features

- **Server cores:** Vanilla, Paper, Purpur, Fabric, Forge and NeoForge, any version including snapshots.
- **Java is handled for you:** the matching Java runtime (Azul Zulu 8, 11, 17, 21 or 25) is downloaded for each Minecraft version.
- **Everything in the UI:** `server.properties` as toggles, pickers and fields; memory, JVM flags (Aikar's flags by default), server icon.
- **Console** with colours, command history (↑/↓) and quick actions (day, night, weather, save).
- **Players:** online players (kick, ban, op, game mode), whitelist, operators, bans and IP bans. Lists can be edited while the server is stopped; UUIDs come from Mojang or are computed for offline mode.
- **Mods and plugins from Modrinth:** search, one-click install with required dependencies, enable or disable, add your own `.jar` files.
- **Modpacks (`.mrpack`):** from a file or straight from the Modrinth catalog. Core, version and mods are detected automatically; client-only mods are skipped.
- **Worlds and backups:** live backups (save-off / save-all), scheduled backups with rotation, restore, world reset with a new seed, importing a singleplayer world.
- **Playing with friends:** LAN and public address, automatic port forwarding over UPnP, CGNAT detection and tips.
- **Monitoring:** CPU and memory, players online, uptime, auto-restart after a crash.
- Menu bar icon, graceful shutdown of running servers on quit, English and Russian UI.

## Screenshots

| Home | Creating a server |
|---|---|
| ![Home screen](docs/screenshots/home.jpg) | ![Create a server](docs/screenshots/create.jpg) |
| **Plugins from Modrinth** | **Server settings** |
| ![Modrinth catalog](docs/screenshots/catalog.jpg) | ![Server settings](docs/screenshots/settings.jpg) |

Each server gets its own pixel-art cover (dusk, plains, sunset forest, snowy taiga, desert, Nether, End, night):

![Modded server overview](docs/screenshots/overview-modded.jpg)

## Requirements

- macOS 14 Sonoma or later (Apple Silicon or Intel)
- To build: Xcode 15+ (Swift 5.10+)

## Download

Grab `BlockHost-<version>-macOS.zip` from the
[latest release](https://github.com/pessima96/minecraft-server-manager/releases/latest), unzip it and
move `BlockHost.app` to Applications. It is a universal build for Apple Silicon and Intel.

The app is signed ad hoc and not notarized, so macOS will say it can't verify the developer the
first time you open it. Open System Settings → Privacy & Security, scroll down and click
Open Anyway (on macOS 14 you can also right-click the app and choose Open).

## Build from source

```bash
./scripts/build-app.sh
```

The app is written to `build/BlockHost.app`. To install it:

```bash
cp -R build/BlockHost.app /Applications/
```

`./scripts/build-app.sh --release` builds a universal app and packs it into
`build/BlockHost-<version>-macOS.zip`, the file attached to GitHub releases.

The Minecraft EULA is never accepted for you: BlockHost asks you to read and accept it before a
server starts for the first time.

## Where data lives

- Servers: `~/Library/Application Support/BlockHost/Servers/<name>` (can be changed in Settings)
- Java runtimes: `~/Library/Application Support/BlockHost/Java/<version>`
- Per-server BlockHost settings: `blockhost.json` in the server folder

## Development

The binary has a few command-line modes for testing without the UI:

```bash
swift build
.build/debug/BlockHost --versions paper                  # list versions of a core
.build/debug/BlockHost --install fabric 1.21.11 /tmp/srv # install a server without the UI
.build/debug/BlockHost --mrpack-plan pack.mrpack         # inspect a modpack
.build/debug/BlockHost --mrpack-files pack.mrpack /tmp/m # download its server files
.build/debug/BlockHost --render-banners /tmp/banners     # render every pixel-art cover to PNG
```

To try the UI on a separate set of servers or in another language without touching your
settings, pass user defaults on launch:

```bash
open -n build/BlockHost.app --args -serversRoot /tmp/demo-servers -appLanguage en
```

### Project layout

```
Sources/BlockHost/
  App/        entry point, AppStore (server list, creating and installing), CLI
  Core/       models, localization, paths
  Services/   core versions, installer, Java, server process, Modrinth, mrpack, backups, players, network/UPnP
  UI/         theme and components, sidebar, server tabs, create wizard, settings
```

## License

[MIT](LICENSE)

BlockHost is not affiliated with Mojang Studios or Microsoft. Minecraft is a trademark of Mojang
Studios. The app ships no Minecraft code or assets: server files are downloaded from their official
sources on your machine.
