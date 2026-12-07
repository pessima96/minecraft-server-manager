import Foundation
import SwiftUI
import AppKit

/// Служебные команды для сборки и проверки без интерфейса:
///   BlockHost --render-icon out.png
///   BlockHost --versions <core>
///   BlockHost --install <core> <mcVersion> <dir>
enum CLI {
    static func run(_ args: [String]) {
        signal(SIGPIPE, SIG_IGN)
        Task { @MainActor in
            do {
                try await handle(args)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        RunLoop.main.run()
    }

    @MainActor
    private static func handle(_ args: [String]) async throws {
        switch args.first {
        case "--render-icon":
            guard args.count >= 2 else { throw AppError("usage: --render-icon out.png") }
            try renderIcon(to: URL(fileURLWithPath: args[1]))
        case "--render-banners":
            guard args.count >= 2 else { throw AppError("usage: --render-banners dir") }
            let dir = URL(fileURLWithPath: args[1], isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for b in BannerBiome.allCases {
                let view = Canvas { ctx, size in PixelBanner.draw(ctx: ctx, size: size, seed: 42, biome: b, fadeTo: Theme.content) }
                    .frame(width: 990, height: 790)
                let r = ImageRenderer(content: view)
                r.scale = 1
                guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
                try png.write(to: dir.appendingPathComponent("\(b.rawValue).png"))
            }
            let sheet = LazyVGrid(columns: Array(repeating: GridItem(.fixed(495), spacing: 4), count: 4), spacing: 4) {
                ForEach(BannerBiome.allCases) { b in
                    Canvas { ctx, size in PixelBanner.draw(ctx: ctx, size: size, seed: 42, biome: b, fadeTo: Theme.content) }
                        .frame(width: 495, height: 395)
                        .clipped()
                        .overlay(alignment: .topLeading) { Text(b.rawValue).font(.mono(14)).foregroundStyle(.white).padding(6) }
                }
            }
            .frame(width: 1992).background(Color.black)
            let r = ImageRenderer(content: sheet)
            r.scale = 1
            if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                try png.write(to: dir.appendingPathComponent("sheet.png"))
            }
        case "--versions":
            guard args.count >= 2, let core = ServerCore(rawValue: args[1]) else { throw AppError("usage: --versions <core>") }
            let list = try await VersionService.shared.mcVersions(for: core, snapshots: false)
            print(list.prefix(15).joined(separator: ", "))
            if core.hasLoaderVersion, let mc = list.first {
                let loaders = try await VersionService.shared.loaderVersions(for: core, mc: mc)
                print("loaders for \(mc): " + loaders.prefix(5).map { $0.label + ($0.recommended ? "*" : "") }.joined(separator: ", "))
            }
            print("java for \(list.first ?? "?"): \(await VersionService.shared.javaMajor(for: list.first ?? ""))")
        case "--install":
            guard args.count >= 4, let core = ServerCore(rawValue: args[1]) else { throw AppError("usage: --install <core> <mc> <dir>") }
            let dir = URL(fileURLWithPath: args[3], isDirectory: true)
            let cfg = ServerConfig(name: "cli-test", core: core, mcVersion: args[2])
            let result = try await ServerInstaller.install(config: cfg, dir: dir, progress: { step, p in
                if let p { print(String(format: "  %@ %.0f%%", step, p * 100)) } else { print("  " + step) }
            }, log: { print("    | " + $0) })
            let rt = ServerRuntime(config: result, dir: dir)
            print("java: \(JavaManager.shared.javaURL(for: result.javaMajor)?.path ?? "-")")
            print("args: " + rt.buildArguments().joined(separator: " "))
        case "--mrpack-plan":
            guard args.count >= 2 else { throw AppError("usage: --mrpack-plan file.mrpack") }
            let (idx, tmp) = try await MrpackImporter.readIndex(URL(fileURLWithPath: args[1]))
            try? FileManager.default.removeItem(at: tmp)
            let p = try await MrpackImporter.plan(idx)
            print("\(p.name) \(p.packVersion): \(p.core.displayName) \(p.mcVersion) loader=\(p.loaderVersion ?? "-") serverFiles=\(p.serverFiles)/\(idx.files.count)")
        case "--mrpack-files":
            guard args.count >= 3 else { throw AppError("usage: --mrpack-files file.mrpack dir") }
            let (idx, tmp) = try await MrpackImporter.readIndex(URL(fileURLWithPath: args[1]))
            defer { try? FileManager.default.removeItem(at: tmp) }
            let started = Date()
            try await MrpackImporter.installFiles(idx, extracted: tmp, serverDir: URL(fileURLWithPath: args[2])) { step, p in
                print(String(format: "[%5.1fs] %3.0f%% ", Date().timeIntervalSince(started), (p ?? 0) * 100) + step)
            }
            print(String(format: "done in %.1fs", Date().timeIntervalSince(started)))
        default:
            throw AppError("unknown command \(args.first ?? "")")
        }
    }

    @MainActor
    private static func renderIcon(to url: URL) throws {
        let view = AppIconView().frame(width: 1024, height: 1024)
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard let cg = r.cgImage else { throw AppError("render failed") }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw AppError("png failed") }
        try png.write(to: url)
    }
}
