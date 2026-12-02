// swift-tools-version: 6.0
import PackageDescription

// Camadas (dependência só para baixo):
//   App/ (projeto Xcode, @main) → AppUI (SwiftUI) → Core (aparelhos, pastas do Mac, fila de cópia) → MTPKit
//   AppUI → DesignSystem (tokens, componentes e marca do Figma)
// MTPKit fala com a biblioteca USB do OpenMTP (kalam.dylib, Go) carregada com dlopen.
let package = Package(
    name: "pocketport",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MTPKit", targets: ["MTPKit"]),
        .library(name: "Core", targets: ["Core"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "AppUI", targets: ["AppUI"]),
    ],
    targets: [
        .target(name: "MTPKit"),
        .target(name: "Core", dependencies: ["MTPKit"]),
        .target(name: "DesignSystem"),
        .target(name: "AppUI", dependencies: ["Core", "MTPKit", "DesignSystem"]),
        // Ferramenta de desenvolvimento: gera o ícone do app, o banner do README e o fundo do .dmg (Figma, página 03).
        .executableTarget(name: "Brand", dependencies: ["DesignSystem"]),
        // Ferramenta de desenvolvimento: renderiza telas em PNG (claro/escuro) com aparelhos de mentira.
        .executableTarget(name: "Snapshots", dependencies: ["AppUI", "Core", "MTPKit", "DesignSystem"]),
        .testTarget(name: "MTPKitTests", dependencies: ["MTPKit"]),
        .testTarget(name: "CoreTests", dependencies: ["Core", "MTPKit"]),
    ]
)
