import Foundation
import MTPKit
import Observation

/// Estado do aparelho MTP (Figma 01, 02, 06a). Não existe botão “Conectar”: o app tenta sozinho.
public enum DeviceState: Equatable, Sendable {
    /// Nenhum aparelho; tentando a cada 2 s.
    case searching
    /// Aparelho no cabo, mas bloqueado ou sem permitir acesso.
    case locked(MTPError)
    case connected(MTPConnection)
    /// Erro que não se resolve sozinho (biblioteca ausente, outro app segurando o aparelho…).
    case failed(MTPError)
}

@MainActor
@Observable
public final class DeviceManager {
    public private(set) var state: DeviceState = .searching
    public private(set) var kindleDisks: [KindleDisk] = []
    /// Armazenamento escolhido (interno, cartão SD).
    public var storageID: UInt32?

    public let backend: any MTPBackend
    @ObservationIgnored private var usb: USBWatcher?
    @ObservationIgnored private var disks: DiskWatcher?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var busy = false
    /// O app pausa as tentativas durante uma cópia (a Kalam faz uma coisa de cada vez).
    @ObservationIgnored public var isTransferring: () -> Bool = { false }
    public var retryInterval: TimeInterval = 2

    public init(backend: any MTPBackend) {
        self.backend = backend
    }

    public var connection: MTPConnection? {
        if case let .connected(c) = state { return c }
        return nil
    }

    public var storage: Storage? {
        guard let c = connection else { return nil }
        return c.storages.first { $0.id == storageID } ?? c.storages.first
    }

    public func start() {
        usb = USBWatcher { [weak self] e in self?.usbEvent(e) }
        usb?.start()
        disks = DiskWatcher { [weak self] d in self?.kindleDisks = d }
        disks?.start()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                let wait = self?.retryInterval ?? 2
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    public func stop() {
        loop?.cancel()
        usb?.stop()
    }

    private func usbEvent(_ e: USBWatcher.Event) {
        switch e {
        case .arrived:
            ejectedAt = nil
            Task { await tick() }
        case .removed: Task { await verify() }
        }
    }

    /// Procurando ou bloqueado: tenta abrir a sessão.
    public func tick() async {
        if ejectedAt != nil { return }
        switch state {
        case .connected, .failed: return
        case .searching, .locked: await attempt()
        }
    }

    public func attempt() async {
        guard !busy, !isTransferring() else { return }
        busy = true
        defer { busy = false }
        do {
            let c = try await backend.connect()
            if storageID == nil || !c.storages.contains(where: { $0.id == storageID }) { storageID = c.storages.first?.id }
            state = .connected(c)
        } catch let e as MTPError {
            if e.isLocked { state = .locked(e) }
            else if e.isNoDevice || e.kind == "ErrorGeneral" || e.kind == "ErrorMtpLockExists" { state = .searching }
            else if e.kind == "NoLibrary" || e.kind == "LibraryLoad" { state = .failed(e) }
            else { state = .searching }
        } catch {
            state = .searching
        }
    }

    /// Algo saiu do USB: confere se ainda é o nosso aparelho.
    public func verify() async {
        guard connection != nil, !busy, !isTransferring() else { return }
        busy = true
        defer { busy = false }
        do { _ = try await backend.ping() } catch {
            await backend.disconnect()
            state = .searching
        }
    }

    /// Relê o espaço livre depois de uma cópia.
    public func refreshStorages() async {
        guard var c = connection, !busy else { return }
        if let st = try? await backend.storages(), !st.isEmpty {
            c.storages = st
            state = .connected(c)
        }
    }

    /// Ejetar (⏏): fecha a sessão. O aparelho só volta se for desplugado e plugado de novo… ou em 2 s
    /// se continuar no cabo; por isso pausa as tentativas até o próximo evento USB.
    public func eject() async {
        await backend.disconnect()
        state = .searching
        ejectedAt = Date()
    }

    @ObservationIgnored public private(set) var ejectedAt: Date?

    /// Tentar de novo depois de um erro fixo.
    public func retry() async {
        ejectedAt = nil
        state = .searching
        await attempt()
    }

    public func ejectDisk(_ disk: KindleDisk) throws {
        try DiskWatcher.eject(disk)
        kindleDisks.removeAll { $0 == disk }
    }

    /// Para testes e snapshots.
    public func setStateForPreview(_ s: DeviceState) { state = s; if case let .connected(c) = s { storageID = c.storages.first?.id } }
    public func setDisksForPreview(_ d: [KindleDisk]) { kindleDisks = d }
}
