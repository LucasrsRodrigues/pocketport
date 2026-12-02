import Foundation

/// Regras herdadas do OpenMTP 3.3 (ficha técnica do protótipo: Craft Anything/openmtp/app/MECHANICS.md).
public enum MTPRules {
    /// go-mtpx.disallowedFiles: nunca enviados ao aparelho.
    public static let disallowedFiles: Set<String> = [".DS_Store", "[-----DS_Store.mtp.test----].txt"]

    /// 1 MB = 1 000 000 bytes (constantes de go-mtpx.transferRate).
    public static let bytesPerMB: Double = 1_000_000

    /// go-mtpx.extension: pastas não têm; “tar.gz” fica junto; senão a última parte.
    public static func fileExtension(_ name: String, isFolder: Bool) -> String {
        if isFolder { return "" }
        let base = name.split(separator: "/").last.map(String.init) ?? name
        let parts = base.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        switch parts.count {
        case 0, 1: return ""
        case 2: return parts[1]
        default:
            let n = parts.count
            return parts[n - 2] == "tar" ? "\(parts[n - 2]).\(parts[n - 1])" : parts[n - 1]
        }
    }

    /// Ocultos: primeiro caractere é “.” (go-mtpx.proccessWalk).
    public static func isHidden(_ name: String) -> Bool { name.hasPrefix(".") }

    /// Data do Walk: layout Go "2006-01-02T15:04:05.000Z", lida como UTC.
    public static func phoneDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        for layout in ["yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'"] {
            f.dateFormat = layout
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    public static func join(_ dir: String, _ name: String) -> String {
        dir.hasSuffix("/") ? dir + name : dir + "/" + name
    }

    public static func parent(_ path: String) -> String {
        var t = path
        while t.count > 1 && t.hasSuffix("/") { t.removeLast() }
        guard let i = t.lastIndex(of: "/") else { return "/" }
        return i == t.startIndex ? "/" : String(t[..<i])
    }

    public static func lastComponent(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Nome em uso: recusado, salvo quando só muda maiúsculas/minúsculas do próprio item (FileExplorer.jsx).
    public static func nameConflicts(_ newName: String, existing: [String], renaming original: String? = nil) -> Bool {
        let lower = newName.lowercased()
        return existing.contains { $0.lowercased() == lower && $0.lowercased() != original?.lowercased() }
    }

    /// “nome 2.ext”, “nome 3.ext”… como o Finder em “Manter os dois”.
    public static func uniqueName(_ name: String, taken: Set<String>) -> String {
        let lowerTaken = Set(taken.map { $0.lowercased() })
        if !lowerTaken.contains(name.lowercased()) { return name }
        let ext = fileExtension(name, isFolder: false)
        let stem = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
            if !lowerTaken.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }
}

/// Texto amigável para cada erro (helpers/processBufferOutput.js reescrito com o próximo passo).
public struct FriendlyError: Sendable, Equatable {
    public var title: String
    public var detail: String

    public init(_ error: MTPError, deviceName: String = "o aparelho") {
        let d = deviceName
        switch error.kind {
        case "ErrorMtpDetectFailed": (title, detail) = ("Nenhum aparelho encontrado", "Ligue o cabo USB, desbloqueie a tela e escolha “Transferência de arquivos”.")
        case "ErrorDeviceLocked": (title, detail) = ("Desbloqueie \(d)", "O Android só libera os arquivos com a tela desbloqueada.")
        case "ErrorAllowStorageAccess": (title, detail) = ("Permita o acesso em \(d)", "Toque em “Permitir” no aviso que apareceu na tela.")
        case "ErrorMultipleDevice": (title, detail) = ("Mais de um aparelho no cabo", "Deixe só um aparelho conectado ao Mac.")
        case "ErrorDeviceSetup": (title, detail) = ("Outro app está usando \(d)", "Feche o Android File Transfer, o Smart Switch ou o OpenMTP e tente de novo.")
        case "ErrorMtpLockExists": (title, detail) = ("Uma coisa de cada vez", "\(d.capitalizedFirst) ainda está terminando a operação anterior.")
        case "ErrorDeviceInfo", "ErrorDeviceChanged": (title, detail) = ("\(d.capitalizedFirst) foi desconectado", "Ligue o cabo de novo; ele aparece sozinho.")
        case "ErrorStorageInfo", "ErrorNoStorage": (title, detail) = ("Armazenamento inacessível", "Desbloqueie \(d) e confirme o modo “Transferência de arquivos”.")
        case "ErrorStorageFull": (title, detail) = ("\(d.capitalizedFirst) está sem espaço", "Libere espaço e tente de novo.")
        case "ErrorListDirectory": (title, detail) = ("Não deu para abrir esta pasta", "Tente de novo em alguns segundos.")
        case "ErrorFileNotFound": (title, detail) = ("Arquivo não encontrado", "Ele pode ter sido movido ou apagado.")
        case "ErrorFilePermission": (title, detail) = ("Operação não permitida", "\(d.capitalizedFirst) não deixa alterar este item.")
        case "ErrorLocalFileRead": (title, detail) = ("Arquivo inacessível no Mac", "Veja se o arquivo ainda existe e se você tem permissão.")
        case "ErrorInvalidPath": (title, detail) = ("Caminho inválido", "Escolha outra pasta.")
        case "ErrorFileTransfer", "ErrorFileObjectRead", "ErrorSendObject": (title, detail) = ("A cópia falhou", "Confira o cabo e tente de novo.")
        case "NoLibrary": (title, detail) = ("Componente USB não encontrado", "Reinstale o Pocketport.")
        case "LibraryLoad": (title, detail) = ("Componente USB não carregou", "Reinstale o Pocketport.")
        default: (title, detail) = ("Algo deu errado com \(d)", "Desligue o cabo, ligue de novo e tente outra vez.")
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
