import AppKit
import Core
import Foundation
import MTPKit
import Observation

public enum Side: String, Sendable { case mac, device }

/// Onde um painel está.
public enum Location: Equatable, Sendable {
    case none
    case mac(URL)
    case device(storage: UInt32, path: String)
    /// Kindle antigo em modo disco (Figma 06b “Abrir aqui”), com a raiz do volume.
    case disk(URL, root: URL)

    var isDevice: Bool { if case .device = self { return true }; return false }
}

/// Um painel de arquivos (Figma 02): lugar, itens, seleção, ordenação e histórico.
@MainActor
@Observable
public final class PaneModel {
    public let side: Side
    public private(set) var location: Location = .none
    public private(set) var items: [FileItem] = []
    public var selection: Set<String> = []
    public var filter = ""
    public var sortKey: SortKey = .name { didSet { resort() } }
    public var ascending = true { didSet { resort() } }
    public private(set) var loading = false
    public private(set) var error: FriendlyError?
    /// Itens sendo copiados para cá (aparecem esmaecidos — Figma 03).
    public var incoming: [String] = []

    @ObservationIgnored private var back: [Location] = []
    @ObservationIgnored private var forward: [Location] = []
    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private var loadToken = UUID()

    init(side: Side) { self.side = side }

    public var visibleItems: [FileItem] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        return items.filter { $0.displayName.localizedCaseInsensitiveContains(q) }
    }

    public var selectedItems: [FileItem] { items.filter { selection.contains($0.id) } }
    public var canGoBack: Bool { !back.isEmpty }
    public var canGoForward: Bool { !forward.isEmpty }

    /// Caminho da pasta atual (Mac: caminho POSIX; aparelho: caminho MTP).
    public var currentPath: String? {
        switch location {
        case .none: nil
        case let .mac(u), let .disk(u, _): u.path
        case let .device(_, p): p
        }
    }

    public var canGoUp: Bool {
        switch location {
        case .none: false
        case let .mac(u): u.path != "/"
        case let .disk(u, root): u.standardizedFileURL.path != root.standardizedFileURL.path
        case let .device(_, p): p != "/"
        }
    }

    public func go(_ l: Location, record: Bool = true) {
        if record, location != .none, l != location { back.append(location); forward.removeAll() }
        location = l
        selection = []
        filter = ""
        Task { await reload() }
    }

    /// Troca de lugar sem histórico (aparelho saiu, outro armazenamento).
    public func reset(_ l: Location) {
        back.removeAll(); forward.removeAll()
        location = l
        items = []
        selection = []
        error = nil
        if l != .none { Task { await reload() } }
    }

    public func goBack() { guard let l = back.popLast() else { return }; forward.append(location); location = l; selection = []; Task { await reload() } }
    public func goForward() { guard let l = forward.popLast() else { return }; back.append(location); location = l; selection = []; Task { await reload() } }

    public func goUp() {
        guard canGoUp else { return }
        let child = currentPath
        switch location {
        case let .mac(u): go(.mac(u.deletingLastPathComponent()))
        case let .disk(u, root): go(.disk(u.deletingLastPathComponent(), root: root))
        case let .device(s, p): go(.device(storage: s, path: MTPRules.parent(p)))
        case .none: break
        }
        // Seleciona a pasta de onde viemos, como o Finder.
        if let child { selection = [child] }
    }

    public func open(_ item: FileItem) {
        if item.isFolder {
            switch location {
            case .mac: go(.mac(URL(fileURLWithPath: item.path)))
            case let .disk(_, root): go(.disk(URL(fileURLWithPath: item.path), root: root))
            case let .device(s, _): go(.device(storage: s, path: item.path))
            case .none: break
            }
        } else {
            app?.openFile(item, from: self)
        }
    }

    public func reload() async {
        let token = UUID()
        loadToken = token
        loading = true
        defer { if loadToken == token { loading = false } }
        let hidden = Pref.showHiddenValue
        do {
            var list: [FileItem]
            switch location {
            case .none: list = []
            case let .mac(u), let .disk(u, _):
                list = try LocalFileSystem.list(u, showHidden: hidden)
            case let .device(s, p):
                guard let backend = app?.devices.backend else { return }
                list = try await backend.list(storage: s, path: p, skipHidden: !hidden).map(FileItem.init)
            }
            guard loadToken == token else { return }
            items = sortItems(list, by: sortKey, ascending: ascending, foldersFirst: Pref.foldersFirstValue)
            selection = selection.filter { id in items.contains { $0.id == id } }
            error = nil
        } catch let e as MTPError {
            guard loadToken == token else { return }
            error = FriendlyError(e, deviceName: app?.deviceName ?? "o aparelho")
            if e.isLocked || e.isNoDevice { Task { await app?.devices.verify() } }
        } catch {
            guard loadToken == token else { return }
            self.error = FriendlyError(MTPError(kind: "ErrorListDirectory", message: error.localizedDescription))
        }
    }

    func resort() {
        items = sortItems(items, by: sortKey, ascending: ascending, foldersFirst: Pref.foldersFirstValue)
    }

    /// Migalhas: (rótulo, lugar). A primeira é a raiz do painel.
    public func crumbs(rootLabel: String) -> [(String, Location)] {
        switch location {
        case .none: return []
        case let .mac(u):
            return LocalFileSystem.crumbs(u, root: FileManager.default.homeDirectoryForCurrentUser).map { ($0.0, .mac(URL(fileURLWithPath: $0.1))) }
        case let .disk(u, root):
            return LocalFileSystem.crumbs(u, root: root).enumerated().map { i, c in (i == 0 ? rootLabel : c.0, .disk(URL(fileURLWithPath: c.1), root: root)) }
        case let .device(s, p):
            var out: [(String, Location)] = [(rootLabel, .device(storage: s, path: "/"))]
            var acc = ""
            for part in p.split(separator: "/") {
                acc += "/" + part
                out.append((String(part), .device(storage: s, path: acc)))
            }
            return out
        }
    }

    /// Nomes na pasta atual (para nome em uso e “Manter os dois”).
    var names: [String] { items.map(\.name) }
}
