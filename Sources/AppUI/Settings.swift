import Foundation

/// Chaves do UserDefaults (Ajustes, Figma 07).
public enum Pref {
    public static let appearance = "appearance"            // "auto" | "light" | "dark"
    public static let macOnLeft = "macOnLeft"              // Bool, padrão true
    public static let viewMode = "viewMode"                // "list" | "grid"
    public static let showHidden = "showHidden"            // Bool, padrão false
    public static let foldersFirst = "foldersFirst"        // Bool, padrão true
    public static let openOnPlug = "openOnPlug"            // Bool, padrão true (item na barra de menu)
    public static let notifyWhenDone = "notifyWhenDone"    // Bool, padrão true
    public static let conflictPolicy = "conflictPolicy"    // "ask" | "replace" | "keepBoth" | "skip"
    public static let connectTab = "connectTab"            // "android" | "kindle" (Figma 01)
    public static let kindleTipHidden = "kindleTipHidden"  // Bool
    public static let showMenuBar = "showMenuBar"          // Bool, padrão true

    public static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            appearance: "auto", macOnLeft: true, viewMode: "list", showHidden: false, foldersFirst: true,
            openOnPlug: true, notifyWhenDone: true, conflictPolicy: "ask", connectTab: "android", kindleTipHidden: false, showMenuBar: true,
        ])
    }

    static var d: UserDefaults { .standard }
    static var showHiddenValue: Bool { d.bool(forKey: showHidden) }
    static var foldersFirstValue: Bool { d.bool(forKey: foldersFirst) }
}

public enum ConflictPolicy: String, CaseIterable, Sendable {
    case ask, replace, keepBoth, skip

    public var label: String {
        switch self {
        case .ask: "Perguntar"
        case .replace: "Substituir"
        case .keepBoth: "Manter os dois"
        case .skip: "Pular"
        }
    }
}
