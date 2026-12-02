import AppKit
import Core
import MTPKit
import SwiftUI

/// Telas prontas para `swift run Snapshots` (aparelho de mentira, sem cabo e sem IOKit).
@MainActor
public enum SnapshotSupport {
    public enum Scene: String, CaseIterable, Sendable {
        case connect = "01-conectar"
        case browsing = "02-navegando"
        case copying = "03-copiando"
        case kindle = "05-kindle"
        case locked = "06a-bloqueado"
        case disk = "06b-kindle-disco"
    }

    /// Monta o estado da cena e devolve a janela (o chamador gira o runloop e captura).
    public static func window(_ scene: Scene, dark: Bool, size: CGSize = CGSize(width: 1240, height: 760)) async -> NSWindow {
        let backend: FakeBackend = scene == .kindle ? FakeBackend(.kindle) : FakeBackend(.android)
        backend.secondsPerMB = 0.5
        let app = AppModel(backend: backend)
        app.autoStart = false
        // Pasta de mentira no lugar de “Imagens” (as cenas de cópia gravam arquivos aqui, nunca na pasta real).
        let fm = FileManager.default
        let pics = fm.temporaryDirectory.appendingPathComponent("pocketport-snapshots/Imagens")
        try? fm.removeItem(at: pics)
        try? fm.createDirectory(at: pics, withIntermediateDirectories: true)
        for (n, kb) in [("Férias 2026", 0), ("Capturas", 0), ("IMG_0412.HEIC", 2400), ("IMG_0413.HEIC", 2100), ("Logo Pocketport.png", 180)] {
            let u = pics.appendingPathComponent(n)
            if kb == 0 { try? fm.createDirectory(at: u, withIntermediateDirectories: true) }
            else { fm.createFile(atPath: u.path, contents: Data(count: kb * 1000)) }
        }
        app.mac.reset(.mac(pics))
        switch scene {
        case .connect: app.devices.setStateForPreview(.searching)
        case .locked: app.devices.setStateForPreview(.locked(MTPError(kind: "ErrorDeviceLocked")))
        case .disk:
            let d = KindleDisk(url: URL(fileURLWithPath: "/Volumes/Kindle"), name: "Kindle")
            app.devices.setDisksForPreview([d])
            app.select(d)
        case .browsing, .copying, .kindle:
            if let c = try? await backend.connect() { app.devices.setStateForPreview(.connected(c)) }
            app.deviceChanged()
            if scene != .kindle {
                app.device.reset(.device(storage: 0x10001, path: "/DCIM/Camera"))
                await app.device.reload()
                app.focused = .device
            }
        }
        let root = RootView().environment(app).frame(width: size.width, height: size.height)
        let w = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.contentView = NSHostingView(rootView: root)
        w.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        w.orderFrontRegardless()
        if scene == .browsing || scene == .copying {
            // A tabela zera a seleção ao montar as linhas: seleciona depois que a janela aparece.
            try? await Task.sleep(nanoseconds: 300_000_000)
            app.device.selection = Set(app.device.items.prefix(3).map(\.id))
            if scene == .copying { app.copySelection(from: .device) }
        }
        return w
    }

    /// PNG da janela inteira (2x).
    public static func png(_ w: NSWindow) -> Data? {
        guard let v = w.contentView?.superview ?? w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
