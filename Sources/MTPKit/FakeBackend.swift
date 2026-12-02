import Foundation

/// Aparelho de mentira para snapshots, testes e para rodar o app sem cabo
/// (`POCKETPORT_FAKE=android|kindle|locked` no ambiente).
public final class FakeBackend: MTPBackend, @unchecked Sendable {
    public enum Scenario: String, Sendable { case android, kindle, locked }

    private let lock = NSLock()
    private var tree: [String: [RemoteEntry]] = [:]
    private let scenario: Scenario
    private var unlocked: Bool
    /// Atraso por MB nas cópias (deixa a barra de progresso visível).
    public var secondsPerMB: Double = 0.004

    public init(_ scenario: Scenario) {
        self.scenario = scenario
        unlocked = scenario != .locked
        seed()
    }

    /// Simula o usuário desbloqueando a tela (cenário `locked`).
    public func unlock() { lock.lock(); unlocked = true; lock.unlock() }

    private var info: DeviceInfo {
        scenario == .kindle ? DeviceInfo(manufacturer: "Amazon", model: "Kindle Paperwhite")
                            : DeviceInfo(manufacturer: "Google", model: "Pixel 8")
    }

    private func seed() {
        let day: TimeInterval = 86_400
        let now = Date()
        func f(_ dir: String, _ name: String, _ size: Int64, _ ago: TimeInterval) -> RemoteEntry {
            RemoteEntry(name: name, path: MTPRules.join(dir, name), isFolder: false, size: size, modified: now - ago)
        }
        func d(_ dir: String, _ name: String, _ ago: TimeInterval = day * 3) -> RemoteEntry {
            RemoteEntry(name: name, path: MTPRules.join(dir, name), isFolder: true, size: 0, modified: now - ago)
        }
        if scenario == .kindle {
            tree["/"] = [d("/", "documents", 600), d("/", "audible"), d("/", "fonts"), d("/", "system", day * 40)]
            tree["/documents"] = [f("/documents", "A Hora da Estrela.azw3", 1_100_000, 3600),
                                  f("/documents", "Dom Casmurro.mobi", 820_000, day * 30),
                                  f("/documents", "Artigo — MTP.pdf", 2_300_000, day * 35),
                                  f("/documents", "My Clippings.txt", 46_000, day)]
            for k in ["/audible", "/fonts", "/system"] { tree[k] = [] }
        } else {
            tree["/"] = ["Alarms", "DCIM", "Documents", "Download", "Movies", "Music", "Pictures", "Podcasts", "Ringtones"].map { d("/", $0) }
            tree["/DCIM"] = [d("/DCIM", "Camera", 3600), d("/DCIM", "Screenshots", day)]
            tree["/DCIM/Camera"] = [
                f("/DCIM/Camera", "PXL_20261201_181022.jpg", 4_200_000, day),
                f("/DCIM/Camera", "PXL_20261201_181045.jpg", 3_900_000, day),
                f("/DCIM/Camera", "PXL_20261201_190311.mp4", 148_600_000, day),
                f("/DCIM/Camera", "PXL_20261130_120502.jpg", 4_000_000, day * 2),
                f("/DCIM/Camera", "PXL_20261129_083000.jpg", 3_600_000, day * 3),
                f("/DCIM/Camera", "PXL_20261128_221514.jpg", 2_800_000, day * 4),
                f("/DCIM/Camera", ".thumbnails", 0, day * 9),
            ]
            tree["/DCIM/Screenshots"] = [f("/DCIM/Screenshots", "Screenshot_20261202.png", 900_000, 7200)]
            tree["/Download"] = [f("/Download", "boleto.pdf", 120_000, day * 6), f("/Download", "Relatório.pdf", 812_000, day)]
            for k in ["/Alarms", "/Documents", "/Movies", "/Music", "/Pictures", "/Podcasts", "/Ringtones"] { tree[k] = [] }
        }
    }

    /// Trava fora de contexto assíncrono (NSLock.lock não pode ser chamado direto de `async`).
    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    private func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

    private func guardUnlocked() throws {
        let ok = sync { unlocked }
        if !ok { throw MTPError(kind: "ErrorDeviceLocked") }
    }

    public func connect() async throws -> MTPConnection {
        await pause(0.2)
        try guardUnlocked()
        return MTPConnection(info: info, storages: try await storages())
    }

    public func ping() async throws -> DeviceInfo { info }

    public func storages() async throws -> [Storage] {
        scenario == .kindle
            ? [Storage(id: 0x10001, name: "Armazenamento interno", freeBytes: 9_200_000_000, capacityBytes: 16_000_000_000)]
            : [Storage(id: 0x10001, name: "Armazenamento interno", freeBytes: 41_000_000_000, capacityBytes: 128_000_000_000),
               Storage(id: 0x20001, name: "Cartão SD", freeBytes: 20_000_000_000, capacityBytes: 64_000_000_000)]
    }

    public func list(storage: UInt32, path: String, skipHidden: Bool) async throws -> [RemoteEntry] {
        try guardUnlocked()
        await pause(0.05)
        return try sync {
            guard let items = tree[path] else { throw MTPError(kind: "ErrorListDirectory") }
            return skipHidden ? items.filter { !MTPRules.isHidden($0.name) } : items
        }
    }

    public func makeDirectory(storage: UInt32, path: String) async throws { sync {
        let parent = MTPRules.parent(path)
        tree[parent, default: []].append(RemoteEntry(name: MTPRules.lastComponent(path), path: path, isFolder: true, size: 0, modified: Date()))
        tree[path] = []
    } }

    public func rename(storage: UInt32, path: String, newName: String) async throws { try sync {
        let parent = MTPRules.parent(path)
        guard var items = tree[parent], let i = items.firstIndex(where: { $0.path == path }) else { throw MTPError(kind: "ErrorFileNotFound") }
        let newPath = MTPRules.join(parent, newName)
        items[i].name = newName
        items[i].path = newPath
        tree[parent] = items
        if let sub = tree.removeValue(forKey: path) { tree[newPath] = sub }
    } }

    public func delete(storage: UInt32, paths: [String]) async throws { sync {
        for p in paths {
            tree[MTPRules.parent(p)]?.removeAll { $0.path == p }
            for k in tree.keys where k == p || k.hasPrefix(p + "/") { tree[k] = nil }
        }
    } }

    public func transfer(_ direction: TransferDirection, storage: UInt32, sources: [String], destination: String,
                         progress: @escaping @Sendable (TransferProgress) -> Void) async throws {
        try guardUnlocked()
        let fm = FileManager.default
        var sizes: [(String, Int64)] = []
        for s in sources {
            if direction == .toDevice {
                let size = (try? fm.attributesOfItem(atPath: s)[.size] as? Int64) ?? 0
                sizes.append((s, size ?? 0))
            } else {
                let e = sync { tree[MTPRules.parent(s)]?.first { $0.path == s } }
                sizes.append((s, e?.size ?? 0))
            }
        }
        let total = sizes.reduce(0) { $0 + $1.1 }
        var p = TransferProgress()
        p.totalFiles = sizes.count
        p.totalBytes = total
        let start = Date()
        for (i, (path, size)) in sizes.enumerated() {
            let steps = 8
            for k in 1...steps {
                try Task.checkCancellation()
                await pause(Double(size) / MTPRules.bytesPerMB * secondsPerMB / Double(steps))
                p.currentPath = path
                p.activeTotalBytes = size
                p.activeSentBytes = size * Int64(k) / Int64(steps)
                p.sentBytes = sizes[..<i].reduce(0) { $0 + $1.1 } + p.activeSentBytes
                p.elapsedMs = Int64(Date().timeIntervalSince(start) * 1000)
                let secs = max(0.001, Date().timeIntervalSince(start))
                p.speedMBps = (Double(p.sentBytes) / secs / MTPRules.bytesPerMB * 100).rounded() / 100
                progress(p)
            }
            p.filesSent = i + 1
            let name = MTPRules.lastComponent(path)
            if direction == .toMac {
                let url = URL(fileURLWithPath: destination).appendingPathComponent(name)
                fm.createFile(atPath: url.path, contents: Data("Pocketport (aparelho de teste)\n".utf8))
            } else {
                let dest = MTPRules.join(destination, name)
                sync {
                    tree[destination, default: []].removeAll { $0.path == dest }
                    tree[destination, default: []].append(RemoteEntry(name: name, path: dest, isFolder: false, size: size, modified: Date()))
                }
            }
        }
        progress(p)
    }

    public func disconnect() async {}
}
