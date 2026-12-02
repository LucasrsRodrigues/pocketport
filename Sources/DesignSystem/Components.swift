import SwiftUI

/// Passo numerado (Figma 07 “Step Item”): círculo com o número + texto.
public struct StepRow: View {
    let number: Int
    let text: String
    public init(_ number: Int, _ text: String) { self.number = number; self.text = text }
    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            Text("\(number)")
                .font(.callout.weight(.semibold))
                .foregroundStyle(DS.accent)
                .frame(width: 22, height: 22)
                .background(DS.selectedSoft, in: Circle())
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Medidor de espaço livre (Figma 07 “Storage Meter”).
public struct StorageMeter: View {
    let free: Int64
    let total: Int64
    public init(free: Int64, total: Int64) { self.free = free; self.total = total }
    public var body: some View {
        HStack(spacing: DS.Space.s) {
            Text("\(ByteCountFormatter.string(fromByteCount: free, countStyle: .file)) livres")
                .font(.footnote).foregroundStyle(.secondary)
            if total > 0 {
                ProgressView(value: Double(total - free), total: Double(total))
                    .progressViewStyle(.linear)
                    .frame(width: 80)
                    .controlSize(.mini)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Selo pequeno (“Armazenamento interno”).
public struct Badge: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(DS.Fill.primary, in: RoundedRectangle(cornerRadius: 4))
    }
}

/// Círculo de ícone com fundo suave (estados vazios: cadeado, aviso…).
public struct IconBubble: View {
    let systemName: String
    let tint: Color
    let soft: DSColor
    public init(_ systemName: String, tint: Color, soft: DSColor) { self.systemName = systemName; self.tint = tint; self.soft = soft }
    public var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 28, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 64, height: 64)
            .background(soft, in: Circle())
    }
}
