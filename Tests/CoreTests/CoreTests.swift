import Foundation
@testable import Core
import MTPKit
import Testing

private func item(_ name: String, folder: Bool = false, size: Int64 = 0, ago: TimeInterval = 0) -> FileItem {
    FileItem(name: name, path: "/" + name, isFolder: folder, size: size, modified: Date(timeIntervalSince1970: 1_000_000 - ago))
}

@Suite("Ordenação e formatos")
struct FormatTests {
    @Test func foldersFirstThenName() {
        let list = [item("b.txt"), item("Zeta", folder: true), item("a.txt"), item("alfa", folder: true)]
        #expect(sortItems(list, by: .name, ascending: true, foldersFirst: true).map(\.name) == ["alfa", "Zeta", "a.txt", "b.txt"])
        #expect(sortItems(list, by: .name, ascending: true, foldersFirst: false).map(\.name).first == "a.txt")
    }

    @Test func bySize() {
        let list = [item("p", size: 1), item("g", size: 100), item("m", size: 10)]
        #expect(sortItems(list, by: .size, ascending: false, foldersFirst: true).map(\.name) == ["g", "m", "p"])
    }

    @Test func remaining() {
        #expect(Format.remaining(.nan) == "")
        #expect(Format.remaining(14.6) == "15 s restantes")
        #expect(Format.remaining(125) == "2 min restantes")
        #expect(Format.remaining(3600) == "1 h restantes")
        #expect(Format.speed(1.5) == "1,50 MB/s")
    }

    @Test func todayAndYesterday() {
        let now = Date()
        #expect(Format.date(now, now: now).hasPrefix("Hoje, "))
        #expect(Format.date(now.addingTimeInterval(-86_400), now: now).hasPrefix("Ontem, "))
        #expect(Format.date(nil) == "—")
    }

    @Test func categories() {
        #expect(item("a.azw3").category == .book)
        #expect(item("a.HEIC").category == .image)
        #expect(item("a.tar.gz").category == .archive)
        #expect(item("x", folder: true).category == .folder)
    }

    @Test func conflictsIgnoreCase() {
        let items = [TransferItem(source: "/m/A.jpg", name: "A.jpg", size: 1, isFolder: false),
                     TransferItem(source: "/m/b.jpg", name: "b.jpg", size: 1, isFolder: false)]
        let found = conflicts(items, existing: [item("a.jpg"), item("c.jpg")])
        #expect(found.map(\.0.name) == ["A.jpg"])
    }
}

@Suite("Fila de cópia com aparelho de mentira")
@MainActor
struct TransferQueueTests {
    @Test func copiesFromDeviceToMac() async throws {
        let fake = FakeBackend(.android)
        fake.secondsPerMB = 0
        let q = TransferQueue(backend: fake)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pp-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var renamed = TransferItem(source: "/Download/boleto.pdf", name: "boleto.pdf", size: 120_000, isFolder: false)
        renamed.targetName = "boleto 2.pdf"
        let job = TransferJob(direction: .toMac, storage: 0x10001,
                              items: [TransferItem(source: "/Download/Relatório.pdf", name: "Relatório.pdf", size: 812_000, isFolder: false), renamed],
                              destination: dir.path, destinationLabel: "Teste")
        let result: TransferResult = await withCheckedContinuation { c in
            q.onJobFinished = { _, r in c.resume(returning: r) }
            q.enqueue(job)
        }
        #expect(result.error == nil)
        #expect(result.copied == 2)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names == ["Relatório.pdf", "boleto 2.pdf"].sorted())
    }

    @Test func toDeviceSkipsDSStoreAndReplaces() async throws {
        let fake = FakeBackend(.android)
        fake.secondsPerMB = 0
        let q = TransferQueue(backend: fake)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pp-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("boleto.pdf"); FileManager.default.createFile(atPath: f.path, contents: Data(count: 10))
        let ds = dir.appendingPathComponent(".DS_Store"); FileManager.default.createFile(atPath: ds.path, contents: Data(count: 1))

        var replace = TransferItem(source: f.path, name: "boleto.pdf", size: 10, isFolder: false)
        replace.replace = true
        let job = TransferJob(direction: .toDevice, storage: 0x10001,
                              items: [replace, TransferItem(source: ds.path, name: ".DS_Store", size: 1, isFolder: false)],
                              destination: "/Download", destinationLabel: "Pixel 8 › Download")
        let result: TransferResult = await withCheckedContinuation { c in
            q.onJobFinished = { _, r in c.resume(returning: r) }
            q.enqueue(job)
        }
        #expect(result.total == 1)
        let list = try await fake.list(storage: 0x10001, path: "/Download", skipHidden: false)
        #expect(list.filter { $0.name == "boleto.pdf" }.count == 1)
        #expect(list.first { $0.name == "boleto.pdf" }?.size == 10)
        #expect(!list.contains { $0.name == ".DS_Store" })
    }
}
