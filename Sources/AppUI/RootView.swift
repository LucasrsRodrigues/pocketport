import AppKit
import Core
import DesignSystem
import MTPKit
import SwiftUI

/// Janela principal (Figma 02): barra lateral + dois painéis com o trilho de cópia no meio.
public struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(Pref.macOnLeft) private var macOnLeft = true
    @AppStorage(Pref.viewMode) private var viewMode = "list"

    public init() {}

    public var body: some View {
        @Bindable var app = app
        @Bindable var focusedPane = app.focusedPane
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            HStack(spacing: 0) {
                side(macOnLeft ? .mac : .device)
                TransferRail(leftSide: macOnLeft ? .mac : .device)
                side(macOnLeft ? .device : .mac)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if app.queue.active != nil {
                    TransferBar().transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                if let t = app.toast {
                    ToastView(toast: t)
                        .padding(.bottom, app.queue.active != nil ? 72 : DS.Space.l)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .id(t.id)
                }
            }
            .animation(DS.Motion.arrive, value: app.toast)
            .animation(DS.Motion.base, value: app.queue.active == nil)
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Visualização", selection: $viewMode) {
                    Image(systemName: "list.bullet").tag("list").help("Lista")
                    Image(systemName: "square.grid.2x2").tag("grid").help("Ícones")
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .searchable(text: $focusedPane.filter, placement: .toolbar, prompt: searchPrompt)
        .sheet(item: $app.conflict) { req in ConflictSheet(request: req) }
        .alert("Apagar do aparelho?", isPresented: Binding(get: { app.deleteRequest != nil }, set: { if !$0 { app.deleteRequest = nil } })) {
            Button("Apagar", role: .destructive) { Task { await app.confirmDelete() } }
            Button("Cancelar", role: .cancel) { app.deleteRequest = nil }
        } message: {
            let n = app.deleteRequest?.count ?? 0
            Text(n == 1 ? "“\(app.deleteRequest?.first?.displayName ?? "")” será apagado. O aparelho não tem Lixeira: não dá para desfazer."
                        : "\(n) itens serão apagados. O aparelho não tem Lixeira: não dá para desfazer.")
        }
        .modifier(NameAlerts())
        .task { if app.autoStart { app.start() } }
    }

    private var searchPrompt: String {
        app.focused == .mac ? "Buscar em Este Mac" : "Buscar em \(app.deviceName)"
    }

    @ViewBuilder private func side(_ s: Side) -> some View {
        Group {
            if s == .mac {
                PaneView(pane: app.mac)
            } else {
                DeviceSide()
            }
        }
        .frame(minWidth: 320, maxWidth: .infinity)
        .overlay(alignment: .top) {
            // Linha de foco: mostra de qual lado vêm ⌘↑, ⇧⌘C e a busca.
            Rectangle().fill(app.focused == s ? DS.accent : .clear).frame(height: 2)
        }
    }
}

/// O lado do aparelho: painel, ou o estado vazio certo (Figma 01, 06a, 06b).
struct DeviceSide: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let disk = app.selectedDisk, !app.device.location.isDisk {
            DiskModeView(disk: disk)
        } else if app.device.location != .none {
            VStack(spacing: 0) {
                if app.deviceKind == .kindle { KindleTip() }
                PaneView(pane: app.device)
            }
        } else {
            switch app.devices.state {
            case .searching, .connected: ConnectView()
            case let .locked(e): LockedView(error: e)
            case let .failed(e): FailedView(error: e)
            }
        }
    }
}

// MARK: - Trilho de cópia

/// Coluna fina entre os painéis com as setas “copiar para lá” (Figma 02).
struct TransferRail: View {
    let leftSide: Side
    @Environment(AppModel.self) private var app

    var body: some View {
        let rightSide: Side = leftSide == .mac ? .device : .mac
        VStack(spacing: DS.Space.s) {
            Spacer()
            railButton("arrow.right", from: leftSide, help: help(to: rightSide))
            railButton("arrow.left", from: rightSide, help: help(to: leftSide))
            Spacer()
        }
        .frame(width: 44)
        .background(DS.Background.toolbar)
        .overlay(alignment: .leading) { Divider() }
        .overlay(alignment: .trailing) { Divider() }
    }

    private func help(to s: Side) -> String {
        s == .device ? "Copiar seleção para \(app.deviceName) (⇧⌘C)" : "Copiar seleção para este Mac (⇧⌘C)"
    }

    private func railButton(_ symbol: String, from: Side, help: String) -> some View {
        let enabled = app.canCopy(from: from)
        return Button { app.copySelection(from: from) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .foregroundStyle(enabled ? Color.white : Color.secondary)
                .background(enabled ? AnyShapeStyle(DS.accent) : AnyShapeStyle(DS.Fill.secondary), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
        .animation(DS.Motion.fast, value: enabled)
    }
}

// MARK: - Barra de cópia (Figma 03)

struct TransferBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let a = app.queue.active {
            HStack(spacing: DS.Space.m) {
                ProgressView(value: a.fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.cancelling ? "Cancelando depois de “\(a.currentName)”…"
                                      : "Copiando \(a.index) de \(a.count) · \(a.currentName)")
                        .font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Text(detail(a)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: DS.Space.m)
                ProgressView(value: a.fraction).frame(width: 160)
                Button("Cancelar") { app.queue.cancel() }
                    .disabled(a.cancelling)
            }
            .padding(.horizontal, DS.Space.l)
            .frame(height: 56)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    private func detail(_ a: ActiveTransfer) -> String {
        var parts = ["Para \(a.destinationLabel)"]
        if a.totalBytes > 0 { parts.append("\(Format.bytes(a.sentBytes)) de \(Format.bytes(a.totalBytes))") }
        if a.speedMBps > 0 { parts.append(Format.speed(a.speedMBps)) }
        if a.remainingSeconds.isFinite { parts.append(Format.remaining(a.remainingSeconds)) }
        if a.queued > 0 { parts.append("+\(a.queued) na fila") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Aviso (Figma 07 “Toast”)

struct ToastView: View {
    let toast: Toast
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Image(systemName: icon).font(.title3).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title).font(.callout.weight(.semibold))
                if !toast.detail.isEmpty { Text(toast.detail).font(.footnote).foregroundStyle(.secondary) }
            }
            if let url = toast.reveal {
                Button("Mostrar") { NSWorkspace.shared.open(url) }.controlSize(.small)
            }
            Button { app.toast = nil } label: { Image(systemName: "xmark").font(.caption) }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.xl))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.xl).strokeBorder(DS.separator.opacity(0.6)))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .frame(maxWidth: 520)
    }

    private var icon: String {
        switch toast.style {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .error: "xmark.octagon.fill"
        }
    }

    private var tint: Color {
        switch toast.style {
        case .success: DS.Status.success
        case .warning: DS.Status.warning
        case .error: DS.Status.danger
        }
    }
}

// MARK: - Nome (renomear / nova pasta)

struct NameAlerts: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var text = ""

    func body(content: Content) -> some View {
        content
            .alert("Renomear", isPresented: Binding(get: { app.renaming != nil }, set: { if !$0 { app.renaming = nil } })) {
                TextField("Nome", text: $text)
                Button("Renomear") {
                    if let item = app.renaming { let side = app.focused; let t = text; Task { await app.rename(item, in: side, to: t) } }
                    app.renaming = nil
                }
                .keyboardShortcut(.defaultAction)
                Button("Cancelar", role: .cancel) { app.renaming = nil }
            }
            .alert("Nova pasta", isPresented: Binding(get: { app.newFolderSide != nil }, set: { if !$0 { app.newFolderSide = nil } })) {
                TextField("Nome", text: $text)
                Button("Criar") {
                    if let side = app.newFolderSide { let t = text; Task { await app.makeFolder(in: side, name: t) } }
                    app.newFolderSide = nil
                }
                .keyboardShortcut(.defaultAction)
                Button("Cancelar", role: .cancel) { app.newFolderSide = nil }
            } message: {
                Text(app.newFolderSide == .device ? "Em \(app.deviceName)" : "Neste Mac")
            }
            .onChange(of: app.renaming) { _, item in if let item { text = item.name } }
            .onChange(of: app.newFolderSide) { _, s in if s != nil { text = "Nova pasta" } }
    }
}
