import AppKit
import Core
import Foundation
import MTPKit
import Observation
@preconcurrency import UserNotifications

/// Aviso rápido no rodapé (Figma 07 “Toast”).
public struct Toast: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var title: String
    public var detail: String
    public var style: Style
    /// Pasta para o botão “Mostrar” (só no Mac).
    public var reveal: URL?

    public enum Style: Equatable, Sendable { case success, warning, error }
}

/// Pedido de confirmação quando nomes já existem no destino (Figma 04).
public struct ConflictRequest: Identifiable {
    public let id = UUID()
    public var job: TransferJob
    /// Índices em `job.items` que já existem no destino, com o item existente.
    public var pending: [(index: Int, existing: FileItem)]
    public var destinationName: String
}

/// Estado do app inteiro. Uma instância (`shared`), usada pelas cenas e pelos comandos do menu.
@MainActor
@Observable
public final class AppModel {
    public static let shared = AppModel(backend: AppModel.makeBackend())

    public let devices: DeviceManager
    public let queue: TransferQueue
    public let mac = PaneModel(side: .mac)
    public let device = PaneModel(side: .device)
    public var focused: Side = .mac
    public var toast: Toast?
    public var conflict: ConflictRequest?
    /// Kindle em modo disco escolhido na barra lateral.
    public var selectedDisk: KindleDisk?
    public var renaming: FileItem?
    public var newFolderSide: Side?
    public var deleteRequest: [FileItem]?
    public var showHelp = false
    /// Snapshots desligam: sem USB, sem laço de reconexão.
    @ObservationIgnored public var autoStart = true

    @ObservationIgnored private var started = false
    @ObservationIgnored private var lastConnected: MTPConnection?

    /// `POCKETPORT_FAKE=android|kindle|locked` roda com um aparelho de mentira.
    static func makeBackend() -> any MTPBackend {
        if let s = ProcessInfo.processInfo.environment["POCKETPORT_FAKE"], let sc = FakeBackend.Scenario(rawValue: s) {
            let f = FakeBackend(sc)
            f.secondsPerMB = 0.02
            return f
        }
        return KalamBackend()
    }

    public init(backend: any MTPBackend) {
        Pref.registerDefaults()
        devices = DeviceManager(backend: backend)
        queue = TransferQueue(backend: backend)
        mac.app = self
        device.app = self
        devices.isTransferring = { [weak self] in self?.queue.isBusy ?? false }
        queue.onItemFinished = { [weak self] job in self?.refreshDestination(of: job) }
        queue.onJobFinished = { [weak self] job, result in self?.finished(job, result) }
        mac.reset(.mac(FileManager.default.homeDirectoryForCurrentUser))
    }

    public func start() {
        guard !started else { return }
        started = true
        devices.start()
        observeDevice()
    }

    /// Acompanha o estado do aparelho e ajusta o painel (chegou, saiu, trocou de armazenamento).
    private func observeDevice() {
        withObservationTracking {
            _ = devices.state
            _ = devices.storageID
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.deviceChanged()
                self?.observeDevice()
            }
        }
    }

    func deviceChanged() {
        let conn = devices.connection
        defer { lastConnected = conn }
        if let conn, let storage = devices.storage {
            let isNew = lastConnected?.info != conn.info
            let sameStorage: Bool = { if case let .device(s, _) = device.location { return s == storage.id }; return false }()
            if isNew || !sameStorage {
                selectedDisk = nil
                device.reset(.device(storage: storage.id, path: "/"))
                if conn.info.kind == .kindle {
                    // Kindle abre direto em /documents (Figma 05).
                    Task { [weak self] in
                        guard let self else { return }
                        await self.device.reload()
                        if self.device.items.contains(where: { $0.isFolder && $0.name == "documents" }) {
                            self.device.reset(.device(storage: storage.id, path: "/documents"))
                        }
                    }
                }
                if isNew { appeared(conn) }
            }
        } else if lastConnected != nil, selectedDisk == nil {
            if case .device = device.location { device.reset(.none) }
            if case .connected = devices.state {} else if lastConnected != nil, queue.isBusy == false {
                showToast(Toast(title: "\(lastConnected!.info.displayName) saiu", detail: "Ligue o cabo de novo; ele aparece sozinho.", style: .warning))
            }
        }
    }

    private func appeared(_ conn: MTPConnection) {
        if UserDefaults.standard.bool(forKey: Pref.openOnPlug), !NSApp.isActive {
            NSApp.activate()
            NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "Pocketport" }?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Nomes

    public var deviceName: String { devices.connection?.info.displayName ?? selectedDisk?.name ?? "o aparelho" }
    public var deviceKind: DeviceKind { selectedDisk != nil ? .kindle : (devices.connection?.info.kind ?? .android) }

    public func pane(_ s: Side) -> PaneModel { s == .mac ? mac : device }
    public var focusedPane: PaneModel { pane(focused) }

    func label(for pane: PaneModel) -> String {
        if pane.side == .mac { return "Este Mac" }
        return selectedDisk?.name ?? deviceName
    }

    /// “Este Mac › Imagens”.
    func destinationLabel(_ pane: PaneModel) -> String {
        let root = label(for: pane)
        let parts = pane.crumbs(rootLabel: root).map(\.0)
        if pane.side == .mac {
            return (["Este Mac"] + parts.suffix(1)).joined(separator: " › ")
        }
        return parts.suffix(3).joined(separator: " › ")
    }

    // MARK: - Cópia

    /// Dá para copiar do painel `from` para o outro?
    public func canCopy(from: Side) -> Bool {
        let src = pane(from), dst = pane(from == .mac ? .device : .mac)
        guard !src.selection.isEmpty, dst.location != .none, src.location != .none else { return false }
        return src.location.isDevice || dst.location.isDevice || isDiskPair(src, dst)
    }

    private func isDiskPair(_ a: PaneModel, _ b: PaneModel) -> Bool {
        if case .disk = a.location { return true }
        if case .disk = b.location { return true }
        return false
    }

    public func copySelection(from: Side) {
        let src = pane(from)
        copy(src.selectedItems, from: src, to: pane(from == .mac ? .device : .mac))
    }

    /// Monta a cópia; se algum nome já existe no destino, pergunta antes (Figma 04).
    public func copy(_ files: [FileItem], from src: PaneModel, to dst: PaneModel) {
        guard !files.isEmpty, let destPath = dst.currentPath else { return }
        let items = files.map { TransferItem(source: $0.path, name: $0.name, size: $0.size, isFolder: $0.isFolder) }
        // Kindle em modo disco ou Mac → Mac: é cópia de arquivo comum.
        if !src.location.isDevice && !dst.location.isDevice {
            localCopy(items, to: URL(fileURLWithPath: destPath), dst: dst)
            return
        }
        guard let storage = devices.storage?.id else { return }
        let job = TransferJob(direction: dst.side == .device ? .toDevice : .toMac, storage: storage, items: items,
                              destination: destPath, destinationLabel: destinationLabel(dst))
        let found = conflicts(items, existing: dst.items)
        if found.isEmpty { start(job, into: dst); return }
        let policy = ConflictPolicy(rawValue: UserDefaults.standard.string(forKey: Pref.conflictPolicy) ?? "ask") ?? .ask
        let pendingList = found.compactMap { pair -> (index: Int, existing: FileItem)? in
            items.firstIndex(of: pair.0).map { ($0, pair.1) }
        }
        if policy == .ask {
            conflict = ConflictRequest(job: job, pending: pendingList, destinationName: dst.crumbs(rootLabel: label(for: dst)).last?.0 ?? "")
        } else {
            var j = job
            apply(policy, to: pendingList.map(\.index), in: &j, existing: Set(dst.names))
            start(j, into: dst)
        }
    }

    func apply(_ policy: ConflictPolicy, to indices: [Int], in job: inout TransferJob, existing: Set<String>) {
        var taken = existing.union(job.items.map(\.targetName))
        var drop: [Int] = []
        for i in indices {
            switch policy {
            case .replace: job.items[i].replace = true
            case .keepBoth:
                let n = MTPRules.uniqueName(job.items[i].name, taken: taken)
                job.items[i].targetName = n
                taken.insert(n)
            case .skip, .ask: drop.append(i)
            }
        }
        for i in drop.sorted(by: >) { job.items.remove(at: i) }
    }

    /// Resposta da folha de conflito.
    public func resolve(_ policy: ConflictPolicy, applyToAll: Bool) {
        guard var req = conflict else { return }
        let dst = req.job.direction == .toDevice ? device : mac
        let indices = applyToAll ? req.pending.map(\.index) : [req.pending[0].index]
        if policy == .skip {
            // Marca para tirar no fim (índices mudam se remover agora).
            for i in indices { req.job.items[i].targetName = "\u{0}skip" }
        } else {
            var j = req.job
            apply(policy, to: indices, in: &j, existing: Set(dst.names))
            req.job = j
        }
        req.pending.removeFirst(applyToAll ? req.pending.count : 1)
        if req.pending.isEmpty {
            conflict = nil
            var job = req.job
            job.items.removeAll { $0.targetName == "\u{0}skip" }
            if !job.items.isEmpty { start(job, into: dst) }
        } else {
            conflict = req
        }
    }

    public func cancelConflict() { conflict = nil }

    private func start(_ job: TransferJob, into dst: PaneModel) {
        dst.incoming = job.items.map(\.targetName)
        queue.enqueue(job)
        updateDockBadge()
    }

    private func refreshDestination(of job: TransferJob) {
        let dst = job.direction == .toDevice ? device : mac
        if dst.currentPath == job.destination { Task { await dst.reload() } }
        updateDockBadge()
    }

    private func finished(_ job: TransferJob, _ r: TransferResult) {
        let dst = job.direction == .toDevice ? device : mac
        dst.incoming = []
        Task { await dst.reload(); await devices.refreshStorages() }
        NSApp.dockTile.badgeLabel = nil
        let reveal = job.direction == .toMac ? URL(fileURLWithPath: job.destination) : nil
        let t: Toast
        if let e = r.error {
            let f = FriendlyError(e, deviceName: deviceName)
            t = Toast(title: r.copied > 0 ? "\(r.copied) de \(r.total) copiados · \(f.title)" : f.title, detail: f.detail, style: .error)
        } else if r.cancelled {
            t = Toast(title: "Cópia cancelada · \(r.copied) de \(r.total) copiados", detail: "Para \(r.destinationLabel)", style: .warning, reveal: reveal)
        } else {
            let what = r.copied == 1 ? "1 item copiado" : "\(r.copied) itens copiados"
            t = Toast(title: what, detail: "Para \(r.destinationLabel)", style: .success, reveal: reveal)
        }
        showToast(t)
        if !NSApp.isActive, UserDefaults.standard.bool(forKey: Pref.notifyWhenDone) { notify(t) }
    }

    private func localCopy(_ items: [TransferItem], to dir: URL, dst: PaneModel) {
        let fm = FileManager.default
        var n = 0
        var taken = Set(dst.names)
        for i in items {
            let name = MTPRules.uniqueName(i.name, taken: taken)
            taken.insert(name)
            if (try? fm.copyItem(at: URL(fileURLWithPath: i.source), to: dir.appendingPathComponent(name))) != nil { n += 1 }
        }
        Task { await dst.reload() }
        showToast(Toast(title: n == 1 ? "1 item copiado" : "\(n) itens copiados", detail: "Para \(destinationLabel(dst))", style: .success))
    }

    private func updateDockBadge() {
        if let a = queue.active { NSApp.dockTile.badgeLabel = "\(Int(a.fraction * 100))%" }
    }

    func notify(_ t: Toast) {
        // Fora de um .app (swift run, testes) o centro de notificações derruba o processo.
        guard Bundle.main.bundleIdentifier != nil, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let c = UNMutableNotificationContent()
            c.title = t.title
            c.body = t.detail
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    public func showToast(_ t: Toast) {
        toast = t
        let id = t.id
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if self?.toast?.id == id { self?.toast = nil }
        }
    }

    // MARK: - Arquivos

    func openFile(_ item: FileItem, from pane: PaneModel) {
        switch pane.location {
        case .mac, .disk: NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
        case let .device(s, _):
            // Abre uma cópia temporária no app padrão do Mac.
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pocketport-open-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            Task {
                do {
                    try await devices.backend.transfer(.toMac, storage: s, sources: [item.path], destination: dir.path) { _ in }
                    NSWorkspace.shared.open(dir.appendingPathComponent(item.name))
                } catch {
                    report(error)
                }
            }
        case .none: break
        }
    }

    public func makeFolder(in side: Side, name: String) async {
        let p = pane(side)
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if MTPRules.nameConflicts(clean, existing: p.names) {
            showToast(Toast(title: "“\(clean)” já existe", detail: "Escolha outro nome.", style: .warning)); return
        }
        do {
            switch p.location {
            case let .mac(u), let .disk(u, _): _ = try LocalFileSystem.makeFolder(in: u, name: clean)
            case let .device(s, path): try await devices.backend.makeDirectory(storage: s, path: MTPRules.join(path, clean))
            case .none: return
            }
            await p.reload()
            p.selection = [p.items.first { $0.name == clean }?.id].compactMap { $0 }.reduce(into: Set<String>()) { $0.insert($1) }
        } catch { report(error) }
    }

    public func rename(_ item: FileItem, in side: Side, to newName: String) async {
        let p = pane(side)
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != item.name else { return }
        if MTPRules.nameConflicts(clean, existing: p.names, renaming: item.name) {
            showToast(Toast(title: "“\(clean)” já existe", detail: "Escolha outro nome.", style: .warning)); return
        }
        do {
            switch p.location {
            case .mac, .disk: _ = try LocalFileSystem.rename(URL(fileURLWithPath: item.path), to: clean)
            case let .device(s, _): try await devices.backend.rename(storage: s, path: item.path, newName: clean)
            case .none: return
            }
            await p.reload()
        } catch { report(error) }
    }

    /// Mac: Lixeira sem perguntar (como o Finder). Aparelho: confirma antes (não tem Lixeira).
    public func requestDelete(in side: Side) {
        let p = pane(side)
        let sel = p.selectedItems
        guard !sel.isEmpty else { return }
        if case .device = p.location { deleteRequest = sel; return }
        do {
            try LocalFileSystem.trash(sel.map { URL(fileURLWithPath: $0.path) })
            Task { await p.reload() }
        } catch { report(error) }
    }

    public func confirmDelete() async {
        guard let sel = deleteRequest, case let .device(s, _) = device.location else { deleteRequest = nil; return }
        deleteRequest = nil
        do {
            try await devices.backend.delete(storage: s, paths: sel.map(\.path))
            await device.reload()
            await devices.refreshStorages()
        } catch { report(error) }
    }

    func report(_ error: Error) {
        if let e = error as? MTPError {
            let f = FriendlyError(e, deviceName: deviceName)
            showToast(Toast(title: f.title, detail: f.detail, style: .error))
        } else {
            showToast(Toast(title: "Não deu certo", detail: error.localizedDescription, style: .error))
        }
    }

    // MARK: - Barra lateral

    public func showDevice() {
        selectedDisk = nil
        focused = .device
        if let s = devices.storage, device.location == .none { device.reset(.device(storage: s.id, path: "/")) }
    }

    public func select(_ disk: KindleDisk) {
        selectedDisk = disk
        device.reset(.none)
        focused = .device
    }

    /// “Abrir aqui” (Figma 06b).
    public func openDiskHere(_ disk: KindleDisk) {
        selectedDisk = disk
        let start = FileManager.default.fileExists(atPath: disk.documents.path) ? disk.documents : disk.url
        device.reset(.disk(start, root: disk.url))
    }

    public func eject() async {
        if let d = selectedDisk {
            do { try devices.ejectDisk(d); selectedDisk = nil; device.reset(.none) } catch { report(error) }
            return
        }
        let name = deviceName
        lastConnected = nil
        await devices.eject()
        device.reset(.none)
        showToast(Toast(title: "\(name) pode ser desconectado", detail: "Para usar de novo, desligue e ligue o cabo.", style: .success))
    }

    public func goMac(_ url: URL) {
        focused = .mac
        mac.go(.mac(url))
    }
}
