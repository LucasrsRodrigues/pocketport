import Foundation
import MTPKit

/// Linha de um painel, venha do Mac ou do aparelho. `id` é o caminho completo.
public struct FileItem: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public var name: String
    /// Nome mostrado (no Mac: nome localizado do Finder, “Imagens” em vez de “Pictures”).
    public var displayName: String
    public var path: String
    public var isFolder: Bool
    public var size: Int64
    public var modified: Date?

    public init(name: String, displayName: String? = nil, path: String, isFolder: Bool, size: Int64, modified: Date?) {
        self.name = name
        self.displayName = displayName ?? name
        self.path = path
        self.isFolder = isFolder
        self.size = size
        self.modified = modified
    }

    public init(_ e: RemoteEntry) {
        self.init(name: e.name, path: e.path, isFolder: e.isFolder, size: e.size, modified: e.modified)
    }

    public var fileExtension: String { MTPRules.fileExtension(name, isFolder: isFolder).lowercased() }

    public var category: Category { Category(ext: fileExtension, isFolder: isFolder) }

    public enum Category: Sendable {
        case folder, image, video, audio, book, document, archive, other

        init(ext: String, isFolder: Bool) {
            if isFolder { self = .folder; return }
            switch ext {
            case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "bmp", "tif", "tiff", "dng", "raw": self = .image
            case "mp4", "mov", "m4v", "mkv", "avi", "3gp", "webm": self = .video
            case "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus", "amr": self = .audio
            case "azw", "azw3", "mobi", "epub", "kfx", "prc": self = .book
            case "pdf", "txt", "doc", "docx", "rtf", "md", "pages", "odt", "xls", "xlsx", "csv", "ppt", "pptx", "key": self = .document
            case "zip", "rar", "7z", "gz", "tar.gz", "tgz", "bz2", "xz", "apk": self = .archive
            default: self = .other
            }
        }
    }
}

/// Ordenação como o OpenMTP: pastas primeiro (opcional), nome sem extensão em minúsculas,
/// pastas contam como 0 no tamanho, decrescente = ordena e inverte.
public enum SortKey: String, Sendable, CaseIterable { case name, size, modified }

public func sortItems(_ items: [FileItem], by key: SortKey, ascending: Bool, foldersFirst: Bool) -> [FileItem] {
    func nameKey(_ i: FileItem) -> String {
        if i.isFolder { return i.displayName.lowercased() }
        let ext = i.fileExtension
        let n = i.displayName.lowercased()
        return ext.isEmpty ? n : String(n.dropLast(ext.count + 1))
    }
    var sorted = items.sorted { a, b in
        switch key {
        case .name: return nameKey(a).localizedStandardCompare(nameKey(b)) == .orderedAscending
        case .size:
            let sa = a.isFolder ? 0 : a.size, sb = b.isFolder ? 0 : b.size
            return sa == sb ? nameKey(a) < nameKey(b) : sa < sb
        case .modified:
            let da = a.modified ?? .distantPast, db = b.modified ?? .distantPast
            return da == db ? nameKey(a) < nameKey(b) : da < db
        }
    }
    if !ascending { sorted.reverse() }
    if foldersFirst { sorted = sorted.filter(\.isFolder) + sorted.filter { !$0.isFolder } }
    return sorted
}

public enum Format {
    /// Tamanho como o Finder (base 1000, pt-BR): “4,2 MB”.
    public static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    /// “Hoje, 18:11”, “Ontem, 19:40” ou “28/11/2026 18:08”.
    public static func date(_ d: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let d else { return "—" }
        let t = d.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(d, inSameDayAs: now) { return "Hoje, \(t)" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(d, inSameDayAs: y) { return "Ontem, \(t)" }
        return d.formatted(date: .numeric, time: .shortened)
    }

    /// “2 min restantes”, “15 s restantes”.
    public static func remaining(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "" }
        if seconds < 60 { return "\(max(1, Int(seconds.rounded()))) s restantes" }
        if seconds < 3600 { return "\(Int((seconds / 60).rounded())) min restantes" }
        let h = Int(seconds / 3600), m = Int(seconds.truncatingRemainder(dividingBy: 3600) / 60)
        return m == 0 ? "\(h) h restantes" : "\(h) h \(m) min restantes"
    }

    public static func speed(_ mbps: Double) -> String {
        String(format: "%.2f MB/s", mbps).replacingOccurrences(of: ".", with: ",")
    }
}
