import AppKit
import Core
import DesignSystem
import MTPKit
import SwiftUI
import UniformTypeIdentifiers

/// Um painel de arquivos (Figma 02): cabeçalho, migalhas, lista ou grade, barra de status.
struct PaneView: View {
    @Bindable var pane: PaneModel
    @Environment(AppModel.self) private var app
    @AppStorage(Pref.viewMode) private var viewMode = "list"
    @State private var dropTargeted = false

    private var isFocused: Bool { app.focused == pane.side }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(pane: pane)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: DS.Radius.l)
                            .strokeBorder(DS.accent, lineWidth: 2)
                            .background(DS.selectedSoft.opacity(0.5), in: RoundedRectangle(cornerRadius: DS.Radius.l))
                            .padding(4)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .animation(DS.Motion.fast, value: dropTargeted)
                .onDrop(of: [.pocketportItems, .fileURL], isTargeted: $dropTargeted) { providers in
                    DragSupport.drop(providers, on: pane, app: app)
                }
            Divider()
            PaneStatusBar(pane: pane)
        }
        .background(DS.Background.content)
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { app.focused = pane.side })
    }

    @ViewBuilder private var content: some View {
        if let e = pane.error {
            ContentUnavailableView {
                Label(e.title, systemImage: "exclamationmark.triangle")
            } description: {
                Text(e.detail)
            } actions: {
                Button("Tentar de novo") { Task { await pane.reload() } }
            }
        } else if pane.items.isEmpty && !pane.loading {
            ContentUnavailableView {
                Label("Pasta vazia", systemImage: "folder")
            } description: {
                Text("Arraste arquivos para cá.")
            }
        } else if !pane.filter.isEmpty && pane.visibleItems.isEmpty {
            ContentUnavailableView.search(text: pane.filter)
        } else if viewMode == "grid" {
            FileGrid(pane: pane)
        } else {
            FileTable(pane: pane)
        }
    }
}

// MARK: - Cabeçalho

struct PaneHeader: View {
    @Bindable var pane: PaneModel
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) { bar }
    }

    @ViewBuilder private var bar: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: pane.side == .mac ? "laptopcomputer" : app.deviceKind.symbol)
                .foregroundStyle(pane.side == .mac ? Color.secondary : app.deviceKind.tint)
            Text(app.label(for: pane)).font(.headline).lineLimit(1)
            if pane.side == .device { storageMenu }
            Spacer(minLength: DS.Space.s)
            HStack(spacing: 2) {
                Button { pane.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!pane.canGoBack).help("Voltar")
                Button { pane.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!pane.canGoForward).help("Avançar")
                Button { app.newFolderSide = pane.side } label: { Image(systemName: "folder.badge.plus") }
                    .help("Nova pasta (⇧⌘N)")
                Button { Task { await pane.reload() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Atualizar (⌘R)")
            }
            .buttonStyle(.borderless)
            .disabled(pane.location == .none)
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 36)
        .background(DS.Background.toolbar)
        if pane.location != .none {
            Divider()
            PathCrumbs(pane: pane)
        }
    }

    @ViewBuilder private var storageMenu: some View {
        if let c = app.devices.connection, c.storages.count > 1 {
            Menu {
                ForEach(c.storages) { s in
                    Button {
                        app.devices.storageID = s.id
                    } label: {
                        if s.id == app.devices.storage?.id { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
                    }
                }
            } label: {
                Badge(app.devices.storage?.name ?? "")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .fixedSize()
        } else if let s = app.devices.storage, app.selectedDisk == nil {
            Badge(s.name)
        }
    }
}

/// Migalhas do caminho (Figma 07 “Path Crumb”). Clicar volta àquela pasta; aceita arrastar.
struct PathCrumbs: View {
    @Bindable var pane: PaneModel
    @Environment(AppModel.self) private var app

    var body: some View {
        let crumbs = pane.crumbs(rootLabel: app.label(for: pane))
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(crumbs.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                    Button(c.0) { pane.go(c.1) }
                        .buttonStyle(.plain)
                        .font(.callout.weight(i == crumbs.count - 1 ? .semibold : .regular))
                        .foregroundStyle(i == crumbs.count - 1 ? .primary : .secondary)
                        .padding(.horizontal, 4).padding(.vertical, 2)
                }
            }
            .padding(.horizontal, DS.Space.m)
        }
        .frame(height: 28)
    }
}

// MARK: - Lista

struct FileTable: View {
    @Bindable var pane: PaneModel
    @Environment(AppModel.self) private var app
    @State private var order = [KeyPathComparator(\FileItem.name)]

    var body: some View {
        Table(of: FileItem.self, selection: $pane.selection, sortOrder: $order) {
            TableColumn("Nome", value: \.name) { item in
                HStack(spacing: DS.Space.s) {
                    FileIcon(item: item)
                    Text(item.displayName).lineLimit(1).truncationMode(.middle)
                }
                .opacity(pane.incoming.contains(item.name) ? 0.45 : 1)
            }
            .width(min: 160, ideal: 220)
            TableColumn("Modificado", value: \.modifiedSortKey) { item in
                Text(Format.date(item.modified)).foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 120)
            TableColumn("Tamanho", value: \.size) { item in
                Text(item.isFolder ? "—" : Format.bytes(item.size)).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 64, ideal: 72)
        } rows: {
            ForEach(pane.visibleItems) { item in
                TableRow(item).itemProvider { DragSupport.provider(for: item, in: pane) }
            }
        }
        .alternatingRowBackgrounds(.enabled)
        .contextMenu(forSelectionType: String.self) { ids in
            FileContextMenu(pane: pane, ids: ids)
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first, let item = pane.items.first(where: { $0.id == id }) { pane.open(item) }
            else { for id in ids { if let i = pane.items.first(where: { $0.id == id }), !i.isFolder { pane.open(i) } } }
        }
        .onChange(of: order) { _, new in
            guard let first = new.first else { return }
            pane.ascending = first.order == .forward
            switch first.keyPath {
            case \FileItem.size: pane.sortKey = .size
            case \FileItem.modifiedSortKey: pane.sortKey = .modified
            default: pane.sortKey = .name
            }
        }
        .onKeyPress(.return) {
            guard pane.selection.count == 1, let i = pane.selectedItems.first else { return .ignored }
            pane.open(i)
            return .handled
        }
    }
}

extension FileItem {
    var modifiedSortKey: Date { modified ?? .distantPast }
    var kindLabel: String {
        if isFolder { return "Pasta" }
        let ext = fileExtension
        return ext.isEmpty ? "Arquivo" : ext.uppercased()
    }
}

// MARK: - Grade

struct FileGrid: View {
    @Bindable var pane: PaneModel
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 120), spacing: DS.Space.m)], spacing: DS.Space.m) {
                ForEach(pane.visibleItems) { item in
                    let selected = pane.selection.contains(item.id)
                    VStack(spacing: DS.Space.xs) {
                        FileIcon(item: item, size: 40).frame(height: 48)
                        Text(item.displayName)
                            .font(.callout).lineLimit(2).multilineTextAlignment(.center).truncationMode(.middle)
                            .padding(.horizontal, 4)
                            .foregroundStyle(selected ? Color.white : .primary)
                            .background(selected ? DS.accent : .clear, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .padding(DS.Space.s)
                    .frame(maxWidth: .infinity)
                    .background(selected ? DS.selectedSoft : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.m))
                    .opacity(pane.incoming.contains(item.name) ? 0.45 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { pane.open(item) }
                    .simultaneousGesture(TapGesture().modifiers(.command).onEnded {
                        if selected { pane.selection.remove(item.id) } else { pane.selection.insert(item.id) }
                    })
                    .onTapGesture { pane.selection = [item.id]; app.focused = pane.side }
                    .onDrag { DragSupport.provider(for: item, in: pane) }
                    .contextMenu { FileContextMenu(pane: pane, ids: selected ? pane.selection : [item.id]) }
                }
            }
            .padding(DS.Space.m)
        }
        .contentShape(Rectangle())
        .onTapGesture { pane.selection = [] }
    }
}

// MARK: - Menu de contexto

struct FileContextMenu: View {
    let pane: PaneModel
    let ids: Set<String>
    @Environment(AppModel.self) private var app

    var body: some View {
        let items = pane.items.filter { ids.contains($0.id) }
        let other: Side = pane.side == .mac ? .device : .mac
        if items.isEmpty {
            Button("Nova pasta") { app.newFolderSide = pane.side }
            Button("Atualizar") { Task { await pane.reload() } }
        } else {
            Button("Abrir") { items.forEach { pane.open($0) } }
            Button(other == .device ? "Copiar para \(app.deviceName)" : "Copiar para este Mac") {
                pane.selection = ids
                app.copySelection(from: pane.side)
            }
            .disabled(app.pane(other).location == .none)
            Divider()
            Button("Renomear…") { app.renaming = items[0]; app.focused = pane.side }
                .disabled(items.count != 1)
            if pane.side == .mac || pane.location.isDisk {
                Button("Mostrar no Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(items.map { URL(fileURLWithPath: $0.path) })
                }
            }
            Divider()
            Button(pane.location.isDevice ? "Apagar…" : "Mover para a Lixeira", role: .destructive) {
                pane.selection = ids
                app.requestDelete(in: pane.side)
            }
        }
    }
}

// MARK: - Barra de status

struct PaneStatusBar: View {
    let pane: PaneModel
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: DS.Space.s) {
            if pane.loading { ProgressView().controlSize(.mini) }
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            Spacer()
            if let (free, total) = space { StorageMeter(free: free, total: total) }
        }
        .padding(.horizontal, DS.Space.m)
        .frame(height: 26)
        .background(DS.Background.toolbar)
    }

    private var summary: String {
        let n = pane.visibleItems.count
        let sel = pane.selection.count
        let base = n == 1 ? "1 item" : "\(n) itens"
        guard sel > 0 else { return base }
        let bytes = pane.selectedItems.reduce(Int64(0)) { $0 + ($1.isFolder ? 0 : $1.size) }
        return "\(sel) de \(n) selecionados" + (bytes > 0 ? " · \(Format.bytes(bytes))" : "")
    }

    private var space: (Int64, Int64)? {
        switch pane.location {
        case .none: return nil
        case let .mac(u), let .disk(u, _): return LocalFileSystem.space(u).map { ($0.free, $0.total) }
        case .device: return app.devices.storage.map { ($0.freeBytes, $0.capacityBytes) }
        }
    }
}
