import AppKit
import Core
import DesignSystem
import MTPKit
import SwiftUI

/// Cenas do app. O alvo do app (App/) só faz `MainScene()` no @main.
public struct MainScene: Scene {
    @State private var app: AppModel
    @AppStorage(Pref.showMenuBar) private var showMenuBar = true
    @AppStorage(Pref.appearance) private var appearance = "auto"

    @MainActor
    public init() {
        _app = State(initialValue: AppModel.shared)
    }

    public var body: some Scene {
        // Janela única: “Abrir Pocketport” traz a mesma janela em vez de criar outra.
        Window("Pocketport", id: "main") {
            RootView()
                .frame(minWidth: 920, minHeight: 560)
                .environment(app)
                .preferredColorScheme(scheme)
        }
        .defaultSize(width: 1240, height: 760)
        .windowToolbarStyle(.unified)
        .commands { PocketportCommands(app: app) }

        // A ligação só grava quando o valor muda (ligada direto ao @AppStorage a cena se
        // atualizava sem parar — bug de 100% de CPU visto no Shellport).
        MenuBarExtra(isInserted: Binding(get: { showMenuBar }, set: { if $0 != showMenuBar { showMenuBar = $0 } })) {
            MenuBarContent().environment(app)
        } label: {
            MenuBarLabel().environment(app)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(app)
                .preferredColorScheme(scheme)
        }
    }

    private var scheme: ColorScheme? {
        switch appearance {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}

/// Menus e atalhos (Figma 08, “Atalhos”).
struct PocketportCommands: Commands {
    let app: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nova pasta") { app.newFolderSide = app.focused }
                .keyboardShortcut("n", modifiers: [.shift, .command])
                .disabled(app.focusedPane.location == .none)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copiar para o outro lado") { app.copySelection(from: app.focused) }
                .keyboardShortcut("c", modifiers: [.shift, .command])
                .disabled(!app.canCopy(from: app.focused))
            Button("Renomear…") { app.renaming = app.focusedPane.selectedItems.first }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(app.focusedPane.selection.count != 1)
            Button(app.focused == .device ? "Apagar…" : "Mover para a Lixeira") { app.requestDelete(in: app.focused) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(app.focusedPane.selection.isEmpty)
        }
        CommandMenu("Ir") {
            Button("Pasta acima") { app.focusedPane.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(!app.focusedPane.canGoUp)
            Button("Voltar") { app.focusedPane.goBack() }
                .keyboardShortcut("[", modifiers: .command)
            Button("Avançar") { app.focusedPane.goForward() }
                .keyboardShortcut("]", modifiers: .command)
            Divider()
            Button("Trocar de lado") { app.focused = app.focused == .mac ? .device : .mac }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Início") { app.goMac(FileManager.default.homeDirectoryForCurrentUser) }
                .keyboardShortcut("h", modifiers: [.shift, .command])
            Button("Downloads") {
                if let u = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { app.goMac(u) }
            }
            .keyboardShortcut("l", modifiers: [.option, .command])
        }
        CommandGroup(after: .toolbar) {
            Button("Atualizar") { Task { await app.focusedPane.reload() } }
                .keyboardShortcut("r", modifiers: .command)
            Button(UserDefaults.standard.bool(forKey: Pref.showHidden) ? "Ocultar arquivos ocultos" : "Mostrar arquivos ocultos") {
                UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: Pref.showHidden), forKey: Pref.showHidden)
                Task { await app.mac.reload(); await app.device.reload() }
            }
            .keyboardShortcut(".", modifiers: [.shift, .command])
            Divider()
        }
        CommandMenu("Aparelho") {
            Button("Ejetar") { Task { await app.eject() } }
                .keyboardShortcut("e", modifiers: .command)
                .disabled((app.devices.connection == nil && app.selectedDisk == nil) || app.queue.isBusy)
            Button("Cancelar cópia") { app.queue.cancel() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(app.queue.active == nil)
        }
    }
}

// MARK: - Barra de menu (Figma 07 “Menu bar”)

struct MenuBarLabel: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let a = app.queue.active {
            Text("\(Int(a.fraction * 100))%").monospacedDigit()
        } else {
            Image(nsImage: PocketportMenuBarIcon.templateImage)
        }
    }
}

struct MenuBarContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: DS.Space.s) {
                PocketportIcon(size: 28)
                Text("Pocketport").font(.headline)
                Spacer()
            }
            Divider()
            if let c = app.devices.connection {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: c.info.kind.symbol).foregroundStyle(c.info.kind.tint)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.info.displayName).font(.callout.weight(.medium))
                        if let s = app.devices.storage {
                            Text("\(Format.bytes(s.freeBytes)) livres").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { Task { await app.eject() } } label: { Image(systemName: "eject.fill") }
                        .buttonStyle(.borderless).help("Ejetar").disabled(app.queue.isBusy)
                }
            } else if case .locked = app.devices.state {
                Label("Desbloqueie o aparelho", systemImage: "lock.fill").foregroundStyle(.secondary)
            } else {
                Label("Nenhum aparelho no cabo", systemImage: "cable.connector").foregroundStyle(.secondary)
            }
            if let a = app.queue.active {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Copiando \(a.index) de \(a.count)").font(.callout)
                    ProgressView(value: a.fraction)
                    Text(a.currentName).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Divider()
            Button("Abrir Pocketport") {
                openWindow(id: "main")
                NSApp.activate()
            }
            .keyboardShortcut(.defaultAction)
            HStack {
                SettingsLink { Text("Ajustes…") }
                Spacer()
                Button("Sair") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(DS.Space.l)
        .frame(width: 280)
    }
}

// MARK: - Ajustes (Figma 07)

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Geral", systemImage: "gearshape") }
            CopySettings().tabItem { Label("Cópia", systemImage: "doc.on.doc") }
            DeviceSettings().tabItem { Label("Aparelhos", systemImage: "candybarphone") }
        }
        .frame(width: 480)
        .scenePadding()
    }
}

struct GeneralSettings: View {
    @AppStorage(Pref.appearance) private var appearance = "auto"
    @AppStorage(Pref.macOnLeft) private var macOnLeft = true
    @AppStorage(Pref.showHidden) private var showHidden = false
    @AppStorage(Pref.foldersFirst) private var foldersFirst = true
    @AppStorage(Pref.showMenuBar) private var showMenuBar = true
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            Picker("Aparência", selection: $appearance) {
                Text("Automática").tag("auto")
                Text("Clara").tag("light")
                Text("Escura").tag("dark")
            }
            Picker("Este Mac fica", selection: $macOnLeft) {
                Text("À esquerda").tag(true)
                Text("À direita").tag(false)
            }
            .pickerStyle(.radioGroup)
            Toggle("Mostrar arquivos ocultos", isOn: $showHidden)
            Toggle("Pastas primeiro", isOn: $foldersFirst)
            Toggle("Mostrar na barra de menu", isOn: $showMenuBar)
        }
        .onChange(of: showHidden) { Task { await app.mac.reload(); await app.device.reload() } }
        .onChange(of: foldersFirst) { app.mac.resort(); app.device.resort() }
    }
}

struct CopySettings: View {
    @AppStorage(Pref.conflictPolicy) private var policy = "ask"
    @AppStorage(Pref.notifyWhenDone) private var notify = true

    var body: some View {
        Form {
            Picker("Quando o nome já existe", selection: $policy) {
                ForEach(ConflictPolicy.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
            Toggle("Avisar quando terminar (com o app em segundo plano)", isOn: $notify)
            Text("Arquivos .DS_Store e atalhos simbólicos nunca vão para o aparelho.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct DeviceSettings: View {
    @AppStorage(Pref.openOnPlug) private var openOnPlug = true
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            Toggle("Abrir o Pocketport quando um aparelho for ligado", isOn: $openOnPlug)
            LabeledContent("Aparelho agora") {
                Text(app.devices.connection?.info.displayName ?? "Nenhum").foregroundStyle(.secondary)
            }
            Text("O Android precisa estar em “Transferência de arquivos” na notificação USB. Feche o Android File Transfer e o OpenMTP: só um app pode falar com o aparelho de cada vez.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
