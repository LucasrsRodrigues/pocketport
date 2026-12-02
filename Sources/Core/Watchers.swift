import AppKit
import Foundation
import IOKit
import IOKit.usb

/// Avisa quando qualquer aparelho USB entra ou sai (IOKit). Não diz se é MTP: quem decide é a Kalam.
@MainActor
public final class USBWatcher {
    public enum Event: Sendable { case arrived, removed }

    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private let handler: @MainActor (Event) -> Void
    private var box: Unmanaged<Box>?

    final class Box {
        let fire: (Event) -> Void
        init(_ fire: @escaping (Event) -> Void) { self.fire = fire }
    }

    public init(handler: @escaping @MainActor (Event) -> Void) {
        self.handler = handler
    }

    public func start() {
        guard port == nil, let p = IONotificationPortCreate(kIOMainPortDefault) else { return }
        port = p
        IONotificationPortSetDispatchQueue(p, .main)
        let b = Unmanaged.passRetained(Box { [weak self] e in MainActor.assumeIsolated { self?.handler(e) } })
        box = b
        let ctx = b.toOpaque()
        let arrived: IOServiceMatchingCallback = { refcon, it in
            let empty = drain(it)
            if !empty, let refcon { Unmanaged<Box>.fromOpaque(refcon).takeUnretainedValue().fire(.arrived) }
        }
        let removed: IOServiceMatchingCallback = { refcon, it in
            _ = drain(it)
            if let refcon { Unmanaged<Box>.fromOpaque(refcon).takeUnretainedValue().fire(.removed) }
        }
        for (type, cb) in [(kIOFirstMatchNotification, arrived), (kIOTerminatedNotification, removed)] {
            var it: io_iterator_t = 0
            let match = IOServiceMatching("IOUSBHostDevice")
            if IOServiceAddMatchingNotification(p, type, match, cb, ctx, &it) == KERN_SUCCESS {
                _ = drain(it) // arma a notificação; os aparelhos já presentes não contam como “chegou”
                iterators.append(it)
            }
        }
    }

    public func stop() {
        for it in iterators { IOObjectRelease(it) }
        iterators = []
        if let p = port { IONotificationPortDestroy(p) }
        port = nil
        box?.release()
        box = nil
    }
}

/// Esvazia o iterador (obrigatório para rearmar). Devolve true se estava vazio.
private func drain(_ it: io_iterator_t) -> Bool {
    var empty = true
    while case let obj = IOIteratorNext(it), obj != 0 {
        empty = false
        IOObjectRelease(obj)
    }
    return empty
}

/// Kindles antigos (micro-USB) montam como disco: volume com pastas `documents` e `system`.
public struct KindleDisk: Identifiable, Hashable, Sendable {
    public var id: String { url.path }
    public var url: URL
    public var name: String
    public var documents: URL { url.appendingPathComponent("documents") }

    public init(url: URL, name: String) { self.url = url; self.name = name }

    public static func detect(_ url: URL) -> KindleDisk? {
        let fm = FileManager.default
        let name = (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? url.lastPathComponent
        var isDir: ObjCBool = false
        let hasDocs = fm.fileExists(atPath: url.appendingPathComponent("documents").path, isDirectory: &isDir) && isDir.boolValue
        let hasSystem = fm.fileExists(atPath: url.appendingPathComponent("system").path)
        guard hasDocs, hasSystem || name.lowercased().contains("kindle") else { return nil }
        return KindleDisk(url: url, name: name)
    }
}

@MainActor
public final class DiskWatcher {
    private var tokens: [NSObjectProtocol] = []
    private let onChange: @MainActor ([KindleDisk]) -> Void

    public init(onChange: @escaping @MainActor ([KindleDisk]) -> Void) { self.onChange = onChange }

    public func start() {
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            tokens.append(nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scan() }
            })
        }
        scan()
    }

    public func scan() {
        let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsRemovableKey],
                                                         options: [.skipHiddenVolumes]) ?? []
        onChange(vols.filter { $0.path.hasPrefix("/Volumes/") }.compactMap(KindleDisk.detect))
    }

    public static func eject(_ disk: KindleDisk) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: disk.url)
    }
}
