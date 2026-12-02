import AppKit
import Foundation
import MTPKit

/// Pastas do Mac (e de Kindles em modo disco). Nomes localizados como no Finder.
public enum LocalFileSystem {
    public static func list(_ url: URL, showHidden: Bool) throws -> [FileItem] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .localizedNameKey,
                                      .isPackageKey, .isHiddenKey]
        let urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                              options: showHidden ? [] : [.skipsHiddenFiles])
        return urls.compactMap { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            let name = u.lastPathComponent
            if !showHidden && (MTPRules.isHidden(name) || v?.isHidden == true) { return nil }
            let isDir = (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
            return FileItem(name: name, displayName: v?.localizedName ?? name, path: u.path, isFolder: isDir,
                            size: Int64(v?.fileSize ?? 0), modified: v?.contentModificationDate)
        }
    }

    /// Espaço livre e total do volume de `url`.
    public static func space(_ url: URL) -> (free: Int64, total: Int64)? {
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity else { return nil }
        return (free, Int64(total))
    }

    public static func makeFolder(in dir: URL, name: String) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false)
        return u
    }

    public static func rename(_ url: URL, to newName: String) throws -> URL {
        let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
        if url.path.lowercased() == dest.path.lowercased() {
            // Só maiúsculas/minúsculas: passa por um nome temporário (APFS não diferencia).
            let tmp = url.deletingLastPathComponent().appendingPathComponent(".pocketport-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: url, to: tmp)
            try FileManager.default.moveItem(at: tmp, to: dest)
        } else {
            try FileManager.default.moveItem(at: url, to: dest)
        }
        return dest
    }

    /// Apagar no Mac = Lixeira (diferente do OpenMTP, que apagava direto).
    public static func trash(_ urls: [URL]) throws {
        for u in urls { try FileManager.default.trashItem(at: u, resultingItemURL: nil) }
    }

    /// Nomes localizados de cada parte do caminho para as migalhas: [(nome, caminho)].
    public static func crumbs(_ url: URL, root: URL) -> [(String, String)] {
        var out: [(String, String)] = []
        var u = url.standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        while true {
            let name = (try? u.resourceValues(forKeys: [.localizedNameKey]).localizedName) ?? u.lastPathComponent
            out.insert((name, u.path), at: 0)
            if u.path == rootPath || u.path == "/" { break }
            u = u.deletingLastPathComponent()
        }
        return out
    }
}
