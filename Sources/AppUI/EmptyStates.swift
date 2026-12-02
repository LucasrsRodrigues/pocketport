import AppKit
import Core
import DesignSystem
import MTPKit
import SwiftUI

/// Figma 01 — primeiro uso / nada no cabo. Passos para Android e para Kindle.
struct ConnectView: View {
    @AppStorage(Pref.connectTab) private var tab = "android"

    var body: some View {
        VStack(spacing: DS.Space.l) {
            Spacer()
            ZStack {
                Circle().fill(DS.selectedSoft).frame(width: 88, height: 88)
                Image(systemName: tab == "kindle" ? "text.book.closed" : "cable.connector")
                    .font(.system(size: 34, weight: .medium)).foregroundStyle(DS.accent)
                    .symbolEffect(.pulse, options: .repeating)
            }
            VStack(spacing: DS.Space.xs) {
                Text("Ligue o aparelho no cabo USB").font(.title2.weight(.semibold))
                Text("Ele aparece aqui sozinho. Não precisa clicar em nada.").foregroundStyle(.secondary)
            }
            Picker("", selection: $tab) {
                Text("Android").tag("android")
                Text("Kindle").tag("kindle")
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            VStack(alignment: .leading, spacing: DS.Space.m) {
                if tab == "kindle" {
                    StepRow(1, "Ligue o Kindle no Mac com o cabo USB.")
                    StepRow(2, "Se a tela pedir, desbloqueie o Kindle.")
                    StepRow(3, "Kindles antigos aparecem como disco na barra lateral, em Aparelhos.")
                } else {
                    StepRow(1, "Ligue o celular no Mac com o cabo USB.")
                    StepRow(2, "Desbloqueie a tela do celular.")
                    StepRow(3, "Na notificação “USB”, escolha “Transferência de arquivos”.")
                }
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(DS.Space.l)
            .background(DS.Fill.secondary, in: RoundedRectangle(cornerRadius: DS.Radius.xl))
            HStack(spacing: DS.Space.xs) {
                ProgressView().controlSize(.mini)
                Text("Procurando aparelhos…").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Background.content)
        .animation(DS.Motion.base, value: tab)
    }
}

/// Figma 06a — no cabo, mas bloqueado ou sem permitir acesso.
struct LockedView: View {
    let error: MTPError
    @Environment(AppModel.self) private var app

    var body: some View {
        let f = FriendlyError(error, deviceName: app.deviceName)
        VStack(spacing: DS.Space.l) {
            Spacer()
            IconBubble("lock.fill", tint: DS.Status.warning, soft: DS.Status.warningSoft)
            VStack(spacing: DS.Space.xs) {
                Text(f.title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                Text(f.detail).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            }
            VStack(alignment: .leading, spacing: DS.Space.m) {
                StepRow(1, "Desbloqueie a tela do aparelho.")
                StepRow(2, "Se aparecer “Permitir acesso aos dados?”, toque em Permitir.")
                StepRow(3, "No Android, escolha “Transferência de arquivos” na notificação USB.")
            }
            .frame(maxWidth: 360, alignment: .leading)
            .padding(DS.Space.l)
            .background(DS.Fill.secondary, in: RoundedRectangle(cornerRadius: DS.Radius.xl))
            HStack(spacing: DS.Space.xs) {
                ProgressView().controlSize(.mini)
                Text("Tentando de novo a cada 2 segundos…").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Background.content)
    }
}

/// Erro que não se resolve sozinho (biblioteca ausente, outro app segurando o aparelho…).
struct FailedView: View {
    let error: MTPError
    @Environment(AppModel.self) private var app

    var body: some View {
        let f = FriendlyError(error, deviceName: app.deviceName)
        ContentUnavailableView {
            Label { Text(f.title) } icon: { IconBubble("exclamationmark.triangle.fill", tint: DS.Status.danger, soft: DS.Status.dangerSoft) }
        } description: {
            Text(f.detail)
        } actions: {
            Button("Tentar de novo") { Task { await app.devices.retry() } }.buttonStyle(.borderedProminent)
        }
        .background(DS.Background.content)
    }
}

/// Figma 06b — Kindle antigo montado como disco.
struct DiskModeView: View {
    let disk: KindleDisk
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: DS.Space.l) {
            Spacer()
            IconBubble("externaldrive.fill", tint: DS.Device.kindle, soft: DS.Status.warningSoft)
            VStack(spacing: DS.Space.xs) {
                Text("\(disk.name) apareceu como disco").font(.title2.weight(.semibold))
                Text("Kindles antigos não usam MTP: aparecem no Finder como um pendrive. Dá para usar aqui do mesmo jeito.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 400)
            }
            HStack(spacing: DS.Space.s) {
                Button("Abrir aqui") { app.openDiskHere(disk) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                Button("Abrir no Finder") { NSWorkspace.shared.open(disk.url) }
                Button("Ejetar") { Task { await app.eject() } }
            }
            Text("Livros vão na pasta documents.").font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Background.content)
    }
}

/// Figma 05 — dica do Kindle acima do painel (fecha e não volta).
struct KindleTip: View {
    @AppStorage(Pref.kindleTipHidden) private var hidden = false

    var body: some View {
        if !hidden {
            HStack(alignment: .top, spacing: DS.Space.s) {
                Image(systemName: "lightbulb.fill").foregroundStyle(DS.Device.kindle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Livros vão em documents").font(.callout.weight(.semibold))
                    Text("O Kindle lê MOBI, AZW3, PDF e TXT. EPUB só entra pelo “Enviar para o Kindle” da Amazon.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button { withAnimation(DS.Motion.base) { hidden = true } } label: { Image(systemName: "xmark").font(.caption) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("Não mostrar de novo")
            }
            .padding(DS.Space.m)
            .background(DS.Status.warningSoft)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Figma 04 — já existe no destino.
struct ConflictSheet: View {
    let request: ConflictRequest
    @Environment(AppModel.self) private var app
    @State private var applyToAll = false

    var body: some View {
        let first = request.pending[0]
        let item = request.job.items[first.index]
        VStack(alignment: .leading, spacing: DS.Space.l) {
            HStack(alignment: .top, spacing: DS.Space.m) {
                IconBubble("doc.on.doc.fill", tint: DS.Status.warning, soft: DS.Status.warningSoft).scaleEffect(0.75).frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("“\(item.name)” já existe em \(request.destinationName)")
                        .font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text("Escolha o que fazer com o arquivo que já está lá.").foregroundStyle(.secondary)
                }
            }
            HStack(spacing: DS.Space.m) {
                card("Já está lá", first.existing.size, first.existing.modified, first.existing.isFolder)
                Image(systemName: "arrow.left").foregroundStyle(.secondary)
                card("Novo", item.size, nil, item.isFolder)
            }
            if request.pending.count > 1 {
                Toggle("Fazer o mesmo para os outros \(request.pending.count - 1)", isOn: $applyToAll)
            }
            HStack {
                Button("Cancelar cópia", role: .cancel) { app.cancelConflict() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Pular") { app.resolve(.skip, applyToAll: applyToAll) }
                Button("Manter os dois") { app.resolve(.keepBoth, applyToAll: applyToAll) }
                Button("Substituir") { app.resolve(.replace, applyToAll: applyToAll) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Space.xl)
        .frame(width: 520)
    }

    private func card(_ label: String, _ size: Int64, _ date: Date?, _ folder: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(folder ? "Pasta" : Format.bytes(size)).font(.callout.weight(.medium))
            Text(date.map { Format.date($0) } ?? "Agora").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Space.m)
        .background(DS.Fill.secondary, in: RoundedRectangle(cornerRadius: DS.Radius.l))
    }
}
