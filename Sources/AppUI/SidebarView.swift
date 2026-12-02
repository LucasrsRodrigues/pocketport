import AppKit
import Core
import DesignSystem
import MTPKit
import SwiftUI

/// Barra lateral (Figma 02): Aparelhos (com ⏏) e lugares do Mac.
struct SidebarView: View {
    @Environment(AppModel.self) private var app

    private static let places: [(String, String, FileManager.SearchPathDirectory?)] = [
        ("Início", "house", nil),
        ("Mesa", "menubar.dock.rectangle", .desktopDirectory),
        ("Documentos", "doc", .documentDirectory),
        ("Downloads", "arrow.down.circle", .downloadsDirectory),
        ("Imagens", "photo", .picturesDirectory),
        ("Filmes", "film", .moviesDirectory),
        ("Música", "music.note", .musicDirectory),
    ]

    var body: some View {
        List {
            Section("Aparelhos") {
                if let c = app.devices.connection {
                    deviceRow(c.info.displayName, kind: c.info.kind, detail: app.devices.storage.map { "\(Format.bytes($0.freeBytes)) livres" },
                              selected: app.selectedDisk == nil && app.focused == .device, eject: { Task { await app.eject() } }) { app.showDevice() }
                } else if case .locked = app.devices.state {
                    HStack {
                        Label("Aparelho bloqueado", systemImage: "lock.fill").foregroundStyle(.secondary)
                    }
                } else if app.devices.kindleDisks.isEmpty {
                    HStack(spacing: DS.Space.s) {
                        ProgressView().controlSize(.mini)
                        Text("Procurando…").foregroundStyle(.secondary)
                    }
                }
                ForEach(app.devices.kindleDisks) { d in
                    deviceRow(d.name, kind: .kindle, detail: "Disco", selected: app.selectedDisk == d, eject: { app.select(d); Task { await app.eject() } }) { app.select(d) }
                }
            }
            Section("Este Mac") {
                ForEach(Self.places, id: \.0) { name, symbol, dir in
                    let url = dir.flatMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }
                        ?? FileManager.default.homeDirectoryForCurrentUser
                    let current: Bool = { if case let .mac(u) = app.mac.location { return u.standardizedFileURL == url.standardizedFileURL }; return false }()
                    Button { app.goMac(url) } label: {
                        Label(name, systemImage: symbol)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(current ? RoundedRectangle(cornerRadius: DS.Radius.s).fill(DS.selectedSoft).padding(.horizontal, 8) : nil)
                }
            }
        }
        .listStyle(.sidebar)
        .animation(DS.Motion.arrive, value: app.devices.connection?.info.displayName)
    }

    private func deviceRow(_ name: String, kind: DeviceKind, detail: String?, selected: Bool, eject: @escaping () -> Void, action: @escaping () -> Void) -> some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: kind.symbol).foregroundStyle(kind.tint).frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).lineLimit(1)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button(action: eject) { Image(systemName: "eject.fill").font(.caption) }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .help("Ejetar (⌘E)")
                .disabled(app.queue.isBusy)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .listRowBackground(selected ? RoundedRectangle(cornerRadius: DS.Radius.s).fill(DS.selectedSoft).padding(.horizontal, 8) : nil)
        .transition(.move(edge: .leading).combined(with: .opacity))
    }
}
