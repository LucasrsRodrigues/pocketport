import Foundation

/// Que tipo de aparelho está do outro lado do cabo. Decide ícone, cor, textos e pasta inicial.
public enum DeviceKind: String, Sendable, Codable, CaseIterable {
    case android
    case kindle
    /// Outro aparelho MTP (tocador de música, relógio…).
    case other

    /// Kindle quando o fabricante é a Amazon (FetchDeviceInfo → Manufacturer).
    public static func from(manufacturer: String, model: String) -> DeviceKind {
        let text = "\(manufacturer) \(model)".lowercased()
        if text.contains("amazon") || text.contains("kindle") { return .kindle }
        if text.isEmpty { return .other }
        return .android
    }
}

public struct DeviceInfo: Sendable, Equatable {
    public var manufacturer: String
    public var model: String
    public var serial: String
    public var kind: DeviceKind

    public init(manufacturer: String, model: String, serial: String = "", kind: DeviceKind? = nil) {
        self.manufacturer = manufacturer
        self.model = model
        self.serial = serial
        self.kind = kind ?? DeviceKind.from(manufacturer: manufacturer, model: model)
    }

    /// Nome para a interface: o modelo, sem repetir o fabricante quando ele já vem junto.
    public var displayName: String {
        let m = model.trimmingCharacters(in: .whitespaces)
        let f = manufacturer.trimmingCharacters(in: .whitespaces)
        if m.isEmpty { return f.isEmpty ? kind.fallbackName : f }
        if kind == .kindle, !m.lowercased().contains("kindle") { return "Kindle \(m)" }
        if f.isEmpty || m.lowercased().hasPrefix(f.lowercased()) { return m }
        return m
    }
}

extension DeviceKind {
    public var fallbackName: String {
        switch self {
        case .android: "Celular Android"
        case .kindle: "Kindle"
        case .other: "Aparelho"
        }
    }
}

public struct Storage: Sendable, Equatable, Identifiable, Hashable {
    public var id: UInt32
    public var name: String
    public var freeBytes: Int64
    public var capacityBytes: Int64

    public init(id: UInt32, name: String, freeBytes: Int64, capacityBytes: Int64) {
        self.id = id
        self.name = name
        self.freeBytes = freeBytes
        self.capacityBytes = capacityBytes
    }
}

/// Item de uma pasta do aparelho (Walk).
public struct RemoteEntry: Sendable, Equatable, Hashable {
    public var name: String
    public var path: String
    public var isFolder: Bool
    public var size: Int64
    public var modified: Date?

    public init(name: String, path: String, isFolder: Bool, size: Int64, modified: Date?) {
        self.name = name
        self.path = path
        self.isFolder = isFolder
        self.size = size
        self.modified = modified
    }
}

public enum TransferDirection: Sendable, Equatable {
    /// Mac → aparelho (UploadFiles).
    case toDevice
    /// Aparelho → Mac (DownloadFiles).
    case toMac
}

/// Progresso como a Kalam manda (FileExplorerKalamDataSource.js: transferFiles).
public struct TransferProgress: Sendable, Equatable {
    public var currentPath: String = ""
    /// MB/s com 1 MB = 1 000 000 bytes (go-mtpx.transferRate).
    public var speedMBps: Double = 0
    public var elapsedMs: Int64 = 0
    public var totalFiles: Int = 0
    public var filesSent: Int = 0
    public var totalBytes: Int64 = 0
    public var sentBytes: Int64 = 0
    public var activeTotalBytes: Int64 = 0
    public var activeSentBytes: Int64 = 0

    public init() {}

    /// 0…1 do lote; usa o arquivo atual quando a Kalam não mandou o total.
    public var fraction: Double {
        if totalBytes > 0 { return min(1, Double(sentBytes) / Double(totalBytes)) }
        if activeTotalBytes > 0 { return min(1, Double(activeSentBytes) / Double(activeTotalBytes)) }
        return 0
    }
}

/// Erro da Kalam: `errorType` (um dos 20 de enums/mtpError.js) + mensagem crua.
public struct MTPError: Error, Sendable, Equatable {
    public var kind: String
    public var message: String

    public init(kind: String, message: String = "") {
        self.kind = kind
        self.message = message
    }

    public static let noLibrary = MTPError(kind: "NoLibrary")
    public static let timeout = MTPError(kind: "ErrorGeneral", message: "O aparelho não respondeu a tempo.")

    /// Estados em que o aparelho está no cabo mas não libera os arquivos (Figma 06a).
    public var isLocked: Bool {
        ["ErrorDeviceLocked", "ErrorAllowStorageAccess", "ErrorStorageInfo", "ErrorNoStorage"].contains(kind)
    }

    /// Nenhum aparelho MTP no cabo: estado normal de “procurando”, não é erro para mostrar.
    public var isNoDevice: Bool {
        kind == "ErrorMtpDetectFailed" || kind == "ErrorDeviceChanged" || kind == "ErrorDeviceInfo"
    }
}
