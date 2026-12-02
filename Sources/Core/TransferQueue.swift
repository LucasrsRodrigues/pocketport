import Foundation
import MTPKit
import Observation

/// Um item a copiar e o que fazer se já existir no destino (Figma 04).
public struct TransferItem: Sendable, Hashable {
    public var source: String
    public var name: String
    public var size: Int64
    public var isFolder: Bool
    /// Nome no destino (“Manter os dois” troca para “nome 2.ext”).
    public var targetName: String
    /// Apaga o item de mesmo nome no destino antes de copiar.
    public var replace = false

    public init(source: String, name: String, size: Int64, isFolder: Bool) {
        self.source = source
        self.name = name
        self.size = size
        self.isFolder = isFolder
        targetName = name
    }
}

public struct TransferJob: Identifiable, Sendable {
    public let id = UUID()
    public var direction: TransferDirection
    public var storage: UInt32
    public var items: [TransferItem]
    /// Pasta de destino (caminho do Mac ou do aparelho).
    public var destination: String
    /// “Este Mac › Imagens”, “Pixel 8 › DCIM › Camera”.
    public var destinationLabel: String

    public init(direction: TransferDirection, storage: UInt32, items: [TransferItem], destination: String, destinationLabel: String) {
        self.direction = direction
        self.storage = storage
        self.items = items
        self.destination = destination
        self.destinationLabel = destinationLabel
    }

    public var totalBytes: Int64 { items.reduce(0) { $0 + ($1.isFolder ? 0 : $1.size) } }
}

/// O que a barra de cópia mostra (Figma 03).
public struct ActiveTransfer: Sendable, Equatable {
    public var jobID: UUID
    public var direction: TransferDirection
    public var destinationLabel: String
    public var index: Int
    public var count: Int
    public var currentName: String
    public var fraction: Double
    public var sentBytes: Int64
    public var totalBytes: Int64
    public var speedMBps: Double
    public var remainingSeconds: Double
    public var cancelling: Bool
    public var queued: Int
}

public struct TransferResult: Sendable, Equatable {
    public var copied: Int
    public var total: Int
    public var destinationLabel: String
    public var destination: String
    public var direction: TransferDirection
    public var cancelled: Bool
    public var error: MTPError?
}

@MainActor
@Observable
public final class TransferQueue {
    public private(set) var active: ActiveTransfer?
    public private(set) var pending: [TransferJob] = []
    public private(set) var lastResult: TransferResult?

    @ObservationIgnored private let backend: any MTPBackend
    @ObservationIgnored private var cancelRequested = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var samples: [(Date, Int64)] = []
    /// Cada arquivo que termina (o app atualiza o painel de destino).
    @ObservationIgnored public var onItemFinished: (@MainActor (TransferJob) -> Void)?
    @ObservationIgnored public var onJobFinished: (@MainActor (TransferJob, TransferResult) -> Void)?

    public init(backend: any MTPBackend) { self.backend = backend }

    public var isBusy: Bool { running }

    public func enqueue(_ job: TransferJob) {
        var job = job
        if job.direction == .toDevice {
            // walkLocalFiles: .DS_Store e atalhos simbólicos nunca vão para o aparelho.
            job.items.removeAll { MTPRules.disallowedFiles.contains($0.name) || Self.isSymlink($0.source) }
        }
        guard !job.items.isEmpty else { return }
        pending.append(job)
        if let a = active { active?.queued = pending.count; _ = a }
        if !running { Task { await runLoop() } }
    }

    /// A Kalam não cancela uma cópia no meio: paramos depois do arquivo atual.
    public func cancel() {
        guard active != nil else { return }
        cancelRequested = true
        active?.cancelling = true
        pending.removeAll()
    }

    public func clearResult() { lastResult = nil }

    private func runLoop() async {
        running = true
        defer { running = false; active = nil }
        while !pending.isEmpty {
            let job = pending.removeFirst()
            let result = await run(job)
            lastResult = result
            onJobFinished?(job, result)
        }
    }

    private func run(_ job: TransferJob) async -> TransferResult {
        cancelRequested = false
        samples = []
        let total = job.totalBytes
        var doneBytes: Int64 = 0
        var copied = 0
        active = ActiveTransfer(jobID: job.id, direction: job.direction, destinationLabel: job.destinationLabel, index: 1,
                                count: job.items.count, currentName: job.items[0].name, fraction: 0, sentBytes: 0,
                                totalBytes: total, speedMBps: 0, remainingSeconds: .nan, cancelling: false, queued: pending.count)
        for (i, item) in job.items.enumerated() {
            if cancelRequested { break }
            active?.index = i + 1
            active?.currentName = item.targetName
            let done = doneBytes
            let count = job.items.count
            do {
                try await copy(item, job: job) { [weak self] p in
                    Task { @MainActor in self?.update(p, item: item, doneBytes: done, total: total, count: count, index: i) }
                }
                copied += 1
                doneBytes += item.isFolder ? 0 : item.size
                onItemFinished?(job)
            } catch let e as MTPError {
                return TransferResult(copied: copied, total: job.items.count, destinationLabel: job.destinationLabel,
                                      destination: job.destination, direction: job.direction, cancelled: false, error: e)
            } catch {
                return TransferResult(copied: copied, total: job.items.count, destinationLabel: job.destinationLabel,
                                      destination: job.destination, direction: job.direction, cancelled: false,
                                      error: MTPError(kind: "ErrorFileTransfer", message: error.localizedDescription))
            }
        }
        active?.fraction = 1
        return TransferResult(copied: copied, total: job.items.count, destinationLabel: job.destinationLabel,
                              destination: job.destination, direction: job.direction,
                              cancelled: cancelRequested && copied < job.items.count, error: nil)
    }

    private func update(_ p: TransferProgress, item: TransferItem, doneBytes: Int64, total: Int64, count: Int, index: Int) {
        guard active != nil else { return }
        let itemSent = item.isFolder ? 0 : min(item.size, p.activeSentBytes > 0 ? p.activeSentBytes : p.sentBytes)
        let sent = doneBytes + itemSent
        active?.sentBytes = sent
        active?.speedMBps = p.speedMBps
        if total > 0 {
            active?.fraction = min(1, Double(sent) / Double(total))
        } else {
            active?.fraction = (Double(index) + p.fraction) / Double(max(1, count))
        }
        // Tempo restante com média móvel de 3 s (não pula a cada aviso).
        let now = Date()
        samples.append((now, sent))
        samples.removeAll { now.timeIntervalSince($0.0) > 3 }
        if let first = samples.first, now.timeIntervalSince(first.0) > 0.4, total > 0 {
            let rate = Double(sent - first.1) / now.timeIntervalSince(first.0)
            active?.remainingSeconds = rate > 0 ? Double(total - sent) / rate : .nan
        } else if p.speedMBps > 0, total > 0 {
            active?.remainingSeconds = Double(total - sent) / (p.speedMBps * MTPRules.bytesPerMB)
        }
    }

    private func copy(_ item: TransferItem, job: TransferJob, progress: @escaping @Sendable (TransferProgress) -> Void) async throws {
        let fm = FileManager.default
        let renamed = item.targetName != item.name
        switch job.direction {
        case .toDevice:
            if item.replace {
                try await backend.delete(storage: job.storage, paths: [MTPRules.join(job.destination, item.targetName)])
            }
            var source = item.source
            var staging: URL?
            if renamed {
                // A Kalam usa o nome do arquivo de origem: copia para uma pasta temporária já com o nome novo.
                let dir = fm.temporaryDirectory.appendingPathComponent("pocketport-\(UUID().uuidString)")
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let tmp = dir.appendingPathComponent(item.targetName)
                try fm.copyItem(atPath: item.source, toPath: tmp.path)
                source = tmp.path
                staging = dir
            }
            defer { if let staging { try? fm.removeItem(at: staging) } }
            try await backend.transfer(.toDevice, storage: job.storage, sources: [source], destination: job.destination, progress: progress)
        case .toMac:
            let dest = URL(fileURLWithPath: job.destination)
            if item.replace {
                let existing = dest.appendingPathComponent(item.targetName)
                if fm.fileExists(atPath: existing.path) { try fm.trashItem(at: existing, resultingItemURL: nil) }
            }
            if renamed {
                let dir = fm.temporaryDirectory.appendingPathComponent("pocketport-\(UUID().uuidString)")
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: dir) }
                try await backend.transfer(.toMac, storage: job.storage, sources: [item.source], destination: dir.path, progress: progress)
                try fm.moveItem(at: dir.appendingPathComponent(item.name), to: dest.appendingPathComponent(item.targetName))
            } else {
                try await backend.transfer(.toMac, storage: job.storage, sources: [item.source], destination: job.destination, progress: progress)
            }
        }
    }

    private static func isSymlink(_ path: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }
}

/// Conflitos antes da cópia: nomes que já existem no destino (comparação sem maiúsculas, como APFS e MTP).
public func conflicts(_ items: [TransferItem], existing: [FileItem]) -> [(TransferItem, FileItem)] {
    var byName: [String: FileItem] = [:]
    for e in existing { byName[e.name.lowercased()] = e }
    return items.compactMap { i in byName[i.targetName.lowercased()].map { (i, $0) } }
}
