import Darwin
import Foundation

// Ponte com a biblioteca USB do OpenMTP (kalam.dylib, Go c-shared, MIT).
// Cada função exportada recebe um JSON e responde por callback `void cb(char*)` com
// `{"error","errorType","data"}`. O ponteiro do callback é chamado direto
// (send_cb_result faz `blr x0`), então passamos a função C em si.

private typealias Callback = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
private typealias Fn0 = @convention(c) (UnsafeRawPointer?) -> Void
private typealias Fn1 = @convention(c) (UnsafeMutablePointer<CChar>?, UnsafeRawPointer?) -> Void
private typealias Fn3 = @convention(c) (UnsafeMutablePointer<CChar>?, UnsafeRawPointer?, UnsafeRawPointer?, UnsafeRawPointer?) -> Void

/// Para onde vão os callbacks da chamada em andamento (uma por vez).
private final class Router: @unchecked Sendable {
    static let shared = Router()
    private let lock = NSLock()
    private var done: ((String) -> Void)?
    private var progress: ((String) -> Void)?

    func set(done: @escaping (String) -> Void, progress: ((String) -> Void)? = nil) {
        lock.lock(); self.done = done; self.progress = progress; lock.unlock()
    }
    func clear() { lock.lock(); done = nil; progress = nil; lock.unlock() }
    func fireDone(_ s: String) { lock.lock(); let d = done; lock.unlock(); d?(s) }
    func fireProgress(_ s: String) { lock.lock(); let p = progress; lock.unlock(); p?(s) }
}

private func string(_ p: UnsafeMutablePointer<CChar>?) -> String { p.map { String(cString: $0) } ?? "" }
private let onDone: Callback = { Router.shared.fireDone(string($0)) }
private let onProgress: Callback = { Router.shared.fireProgress(string($0)) }
private let onPreprocess: Callback = { p in
    // Pré-processamento só interessa se trouxer erro: aí encerra a espera como o original (Kalam.js).
    let s = string(p)
    if Reply(s).error != nil { Router.shared.fireDone(s) }
}
private func ptr(_ cb: Callback) -> UnsafeRawPointer { unsafeBitCast(cb, to: UnsafeRawPointer.self) }

/// Resposta crua da Kalam.
struct Reply {
    var error: MTPError?
    var data: Any?

    init(_ s: String) {
        guard let d = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            error = s.isEmpty ? nil : MTPError(kind: "ErrorGeneral", message: s)
            return
        }
        let kind = (obj["errorType"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        var message: String?
        switch obj["error"] {
        case let e as String where !e.isEmpty: message = e
        case nil, is NSNull, is String: message = nil
        case let other?: message = "\(other)"
        }
        if kind != nil || message != nil { error = MTPError(kind: kind ?? "ErrorGeneral", message: message ?? "") }
        let raw = obj["data"]
        data = raw is NSNull ? nil : raw
    }
}

/// Onde está a biblioteca: dentro do app (Resources/bin/<arch>), na pasta Vendor do pacote
/// (swift run) ou, por último, no OpenMTP instalado.
public enum KalamLocator {
    public static func libraryURL() -> URL? {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif
        // binaries.js: arm64 com macOS ≥ 26 usa a versão “seg5”.
        let seg5 = arch == "arm64" && ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
        let name = seg5 ? "kalam-seg5.dylib" : "kalam.dylib"
        var bases: [URL] = []
        if let env = ProcessInfo.processInfo.environment["POCKETPORT_KALAM_DIR"] { bases.append(URL(fileURLWithPath: env)) }
        if let res = Bundle.main.resourceURL { bases.append(res.appendingPathComponent("bin")) }
        let pkg = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        bases.append(pkg.appendingPathComponent("Vendor/kalam"))
        bases.append(URL(fileURLWithPath: "/Applications/OpenMTP.app/Contents/Resources/bin"))
        for b in bases {
            let u = b.appendingPathComponent(arch).appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }
}

/// Aparelho real pela Kalam. Todas as chamadas passam por uma fila serial (main.lockMtp recusa chamadas simultâneas).
public final class KalamBackend: MTPBackend, @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.pocketport.kalam", qos: .userInitiated)
    private var handle: UnsafeMutableRawPointer?
    private var fns: [String: UnsafeMutableRawPointer] = [:]
    private var openedBefore = false

    public init() {}

    private func load() throws {
        if handle != nil { return }
        guard let url = KalamLocator.libraryURL() else { throw MTPError.noLibrary }
        guard let h = dlopen(url.path, RTLD_NOW | RTLD_LOCAL) else {
            throw MTPError(kind: "LibraryLoad", message: String(cString: dlerror()))
        }
        for name in ["Initialize", "FetchDeviceInfo", "FetchStorages", "MakeDirectory", "FileExists", "DeleteFile",
                     "RenameFile", "Walk", "UploadFiles", "DownloadFiles", "Dispose"] {
            guard let f = dlsym(h, name) else { throw MTPError(kind: "LibraryLoad", message: "símbolo \(name)") }
            fns[name] = f
        }
        handle = h
    }

    /// Roda `body` na fila e espera o callback de fim.
    private func run(timeout: TimeInterval, progress: ((String) -> Void)? = nil,
                     _ body: @escaping () -> Void) async throws -> Any? {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Any?, Error>) in
            queue.async {
                do { try self.load() } catch { cont.resume(throwing: error); return }
                let sem = DispatchSemaphore(value: 0)
                var result = ""
                Router.shared.set(done: { s in result = s; sem.signal() }, progress: progress)
                body()
                let ok = sem.wait(timeout: .now() + timeout) == .success
                Router.shared.clear()
                guard ok else { cont.resume(throwing: MTPError.timeout); return }
                let r = Reply(result)
                if let e = r.error { cont.resume(throwing: e) } else { cont.resume(returning: r.data) }
            }
        }
    }

    private func call0(_ name: String, timeout: TimeInterval = 120) async throws -> Any? {
        try await run(timeout: timeout) { [self] in
            unsafeBitCast(fns[name]!, to: Fn0.self)(ptr(onDone))
        }
    }

    private func call1(_ name: String, _ input: [String: Any], timeout: TimeInterval = 300) async throws -> Any? {
        let json = (try? JSONSerialization.data(withJSONObject: input)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return try await run(timeout: timeout) { [self] in
            json.withCString { c in unsafeBitCast(fns[name]!, to: Fn1.self)(UnsafeMutablePointer(mutating: c), ptr(onDone)) }
        }
    }

    public func connect() async throws -> MTPConnection {
        // main._initialize troca o aparelho aberto sem fechar o anterior: fecha antes de tentar de novo.
        if openedBefore { _ = try? await call0("Dispose", timeout: 15) }
        openedBefore = true
        _ = try await call0("Initialize", timeout: 30)
        let info = try await ping()
        let st = try await storages()
        if st.isEmpty { throw MTPError(kind: "ErrorNoStorage") }
        return MTPConnection(info: info, storages: st)
    }

    public func ping() async throws -> DeviceInfo {
        let data = try await call0("FetchDeviceInfo", timeout: 15) as? [String: Any] ?? [:]
        let m = data["mtpDeviceInfo"] as? [String: Any] ?? data
        return DeviceInfo(manufacturer: (m["Manufacturer"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                          model: (m["Model"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                          serial: m["SerialNumber"] as? String ?? "")
    }

    public func storages() async throws -> [Storage] {
        let arr = try await call0("FetchStorages", timeout: 30) as? [[String: Any]] ?? []
        return arr.map { a in
            let info = a["Info"] as? [String: Any] ?? [:]
            let desc = (info["StorageDescription"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return Storage(id: UInt32(truncatingIfNeeded: num(a["Sid"])), name: desc ?? "Armazenamento interno",
                           freeBytes: num(info["FreeSpaceInBytes"]), capacityBytes: num(info["MaxCapability"]))
        }
    }

    public func list(storage: UInt32, path: String, skipHidden: Bool) async throws -> [RemoteEntry] {
        let arr = try await call1("Walk", ["storageId": storage, "fullPath": path, "recursive": false,
                                           "skipDisallowedFiles": false, "skipHiddenFiles": skipHidden]) as? [[String: Any]] ?? []
        return arr.map { a in
            let name = a["name"] as? String ?? ""
            var date: Date?
            switch a["dateAdded"] ?? a["modTime"] {
            case let s as String: date = MTPRules.phoneDate(s)
            case let n as NSNumber: date = Date(timeIntervalSince1970: n.doubleValue)
            default: date = nil
            }
            return RemoteEntry(name: name, path: a["fullPath"] as? String ?? MTPRules.join(path, name),
                               isFolder: a["isFolder"] as? Bool ?? false, size: num(a["size"]), modified: date)
        }
    }

    public func makeDirectory(storage: UInt32, path: String) async throws {
        _ = try await call1("MakeDirectory", ["storageId": storage, "fullPath": path])
    }

    public func rename(storage: UInt32, path: String, newName: String) async throws {
        _ = try await call1("RenameFile", ["storageId": storage, "fullPath": path, "newFileName": newName])
    }

    public func delete(storage: UInt32, paths: [String]) async throws {
        _ = try await call1("DeleteFile", ["storageId": storage, "files": paths])
    }

    public func transfer(_ direction: TransferDirection, storage: UInt32, sources: [String], destination: String,
                         progress: @escaping @Sendable (TransferProgress) -> Void) async throws {
        let input: [String: Any] = ["storageId": storage, "sources": sources, "destination": destination, "preprocessFiles": true]
        let json = (try? JSONSerialization.data(withJSONObject: input)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let name = direction == .toDevice ? "UploadFiles" : "DownloadFiles"
        _ = try await run(timeout: 60 * 60 * 24, progress: { s in
            let r = Reply(s)
            if let e = r.error { _ = e; Router.shared.fireDone(s); return }
            if let d = r.data as? [String: Any] { progress(Self.progress(d)) }
        }) { [self] in
            json.withCString { c in
                unsafeBitCast(fns[name]!, to: Fn3.self)(UnsafeMutablePointer(mutating: c), ptr(onPreprocess), ptr(onProgress), ptr(onDone))
            }
        }
    }

    public func disconnect() async {
        guard handle != nil else { return }
        _ = try? await call0("Dispose", timeout: 15)
        openedBefore = false
    }

    static func progress(_ d: [String: Any]) -> TransferProgress {
        var p = TransferProgress()
        let bulk = d["bulkFileSize"] as? [String: Any] ?? [:]
        let act = d["activeFileSize"] as? [String: Any] ?? [:]
        p.currentPath = d["fullPath"] as? String ?? ""
        p.speedMBps = Double(truncating: (d["speed"] as? NSNumber) ?? 0)
        p.elapsedMs = num(d["elapsedTime"])
        p.totalFiles = Int(num(d["totalFiles"]))
        p.filesSent = Int(num(d["filesSent"]))
        p.totalBytes = num(bulk["total"])
        p.sentBytes = num(bulk["sent"])
        p.activeTotalBytes = num(act["total"])
        p.activeSentBytes = num(act["sent"])
        return p
    }
}

private func num(_ v: Any?) -> Int64 {
    switch v {
    case let n as NSNumber: return n.int64Value
    case let s as String: return Int64(s) ?? Int64(Double(s) ?? 0)
    default: return 0
    }
}
