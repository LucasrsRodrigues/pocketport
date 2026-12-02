import AppKit
import Core
import DesignSystem
import MTPKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Itens arrastados de um painel para o outro (declarado no Info.plist).
    static let pocketportItems = UTType(exportedAs: "app.pocketport.items")
}

/// O que vai dentro do arraste entre painéis.
struct PaneDrag: Codable {
    var side: String
    var paths: [String]
}

@MainActor
enum DragSupport {
    /// Um arraste a partir de uma linha: leva a seleção inteira se a linha estiver selecionada.
    static func provider(for item: FileItem, in pane: PaneModel) -> NSItemProvider {
        let paths = pane.selection.contains(item.id) ? Array(pane.selection) : [item.path]
        let provider: NSItemProvider
        if pane.side == .mac || pane.location.isDisk {
            // Do Mac: arquivo de verdade, vale também para o Finder e outros apps.
            provider = NSItemProvider(contentsOf: URL(fileURLWithPath: item.path)) ?? NSItemProvider()
        } else {
            provider = NSItemProvider()
        }
        provider.suggestedName = item.name
        let payload = (try? JSONEncoder().encode(PaneDrag(side: pane.side.rawValue, paths: paths))) ?? Data()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.pocketportItems.identifier, visibility: .ownProcess) { done in
            done(payload, nil)
            return nil
        }
        return provider
    }

    /// Solta no painel `dst`: vindo do outro painel ou do Finder.
    static func drop(_ providers: [NSItemProvider], on dst: PaneModel, app: AppModel) -> Bool {
        if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.pocketportItems.identifier) }) {
            _ = p.loadDataRepresentation(forTypeIdentifier: UTType.pocketportItems.identifier) { data, _ in
                guard let data, let drag = try? JSONDecoder().decode(PaneDrag.self, from: data) else { return }
                Task { @MainActor in
                    guard drag.side != dst.side.rawValue else { return }
                    let src = app.pane(dst.side == .mac ? .device : .mac)
                    let wanted = Set(drag.paths)
                    app.copy(src.items.filter { wanted.contains($0.path) }, from: src, to: dst)
                }
            }
            return true
        }
        let urls = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !urls.isEmpty, dst.side == .device else { return false }
        let box = URLBox()
        let group = DispatchGroup()
        for p in urls {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { box.append(url) }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            MainActor.assumeIsolated { app.copyFromFinder(box.urls, to: dst) }
        }
        return true
    }
}

private final class URLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [URL] = []
    func append(_ u: URL) { lock.lock(); list.append(u); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return list }
}

extension Location {
    var isDisk: Bool { if case .disk = self { return true }; return false }
}

extension AppModel {
    /// Arquivos soltos do Finder no painel do aparelho.
    func copyFromFinder(_ urls: [URL], to dst: PaneModel) {
        let items: [FileItem] = urls.compactMap { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            return FileItem(name: u.lastPathComponent, path: u.path, isFolder: v?.isDirectory ?? false,
                            size: Int64(v?.fileSize ?? 0), modified: v?.contentModificationDate)
        }
        copy(items, from: mac, to: dst)
    }
}

// MARK: - Ícones

extension FileItem {
    var symbol: String {
        switch category {
        case .folder: "folder.fill"
        case .image: "photo"
        case .video: "film"
        case .audio: "music.note"
        case .book: "book.closed"
        case .document: fileExtension == "pdf" ? "doc.richtext" : "doc.text"
        case .archive: "doc.zipper"
        case .other: "doc"
        }
    }

    var tint: Color {
        switch category {
        case .folder: Color(hex: 0x1E9BF0)
        case .image: Color(hex: 0x34C759)
        case .video: Color(hex: 0xAF52DE)
        case .audio: Color(hex: 0xFF2D55)
        case .book: DS.Device.kindle
        case .document: Color(hex: 0x8E8E93)
        case .archive: Color(hex: 0xA2845E)
        case .other: Color(hex: 0x8E8E93)
        }
    }
}

extension DeviceKind {
    var symbol: String {
        switch self {
        case .android: "candybarphone"
        case .kindle: "text.book.closed"
        case .other: "externaldrive"
        }
    }

    var tint: Color {
        switch self {
        case .android: DS.Device.android
        case .kindle: DS.Device.kindle
        case .other: DS.Device.other
        }
    }
}

struct FileIcon: View {
    let item: FileItem
    var size: CGFloat = 16
    var body: some View {
        Image(systemName: item.symbol)
            .font(.system(size: size))
            .foregroundStyle(item.tint)
            .frame(width: size + 4)
    }
}
