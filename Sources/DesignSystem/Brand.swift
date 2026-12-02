import AppKit
import SwiftUI

// Marca do Pocketport (Figma, página 03, componente Brand/Pocketport App Icon): a escotilha da
// família port com o celular e as setas de ida e volta em lima. Medidas do Figma numa tela de 1024.

private let emerald = Color(hex: 0x10B981)
private let forest = Color(hex: 0x047857)
private let abyss = Color(hex: 0x022C22)
private let lime = Color(hex: 0xBEF264)

/// Ícone do app desenhado em vetor. `size` é o lado do quadro (1024 no Figma).
public struct PocketportIcon: View {
    let size: CGFloat
    public init(size: CGFloat = 1024) { self.size = size }

    public var body: some View {
        let k = size / 1024
        ZStack(alignment: .topLeading) {
            // Squircle na grade de ícones do macOS (824 com margem de 100).
            RoundedRectangle(cornerRadius: 185 * k, style: .continuous)
                .fill(LinearGradient(colors: [emerald, abyss], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 824 * k, height: 824 * k)
                .shadow(color: .black.opacity(0.3), radius: 14 * k, y: 12 * k)
                .offset(x: 100 * k, y: 100 * k)
            // Anel metálico.
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0xF8FAFC), Color(hex: 0x94A3B8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 600 * k, height: 600 * k)
                .offset(x: 212 * k, y: 212 * k)
            // Oito parafusos.
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * .pi / 4 - .pi / 2
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: 0xCBD5E1), Color(hex: 0x475569)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34 * k, height: 34 * k)
                    .offset(x: (512 + 267.5 * cos(a) - 17) * k, y: (512 + 267.5 * sin(a) - 17) * k)
            }
            // Vidro escuro.
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0x064E3B), Color(hex: 0x01140F)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(Color(hex: 0x0F172A), lineWidth: 6 * k))
                .frame(width: 470 * k, height: 470 * k)
                .offset(x: 277 * k, y: 277 * k)
            // Glifo: celular + setas (traço 26).
            PocketGlyph()
                .stroke(lime, style: StrokeStyle(lineWidth: 26 * k, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
            // Reflexo no vidro.
            Ellipse()
                .fill(Color.white.opacity(0.06))
                .frame(width: 300 * k, height: 150 * k)
                .rotationEffect(.degrees(-25))
                .offset(x: 330 * k, y: 300 * k)
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }
}

/// Glifo no quadro 1024 (mesmo SVG do Figma).
struct PocketGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 1024
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.addRoundedRect(in: CGRect(origin: p(540, 402), size: CGSize(width: 122 * s, height: 214 * s)),
                            cornerSize: CGSize(width: 28 * s, height: 28 * s))
        path.move(to: p(588, 576)); path.addLine(to: p(614, 576))
        path.move(to: p(360, 468)); path.addLine(to: p(492, 468))
        path.move(to: p(452, 428)); path.addLine(to: p(492, 468)); path.addLine(to: p(452, 508))
        path.move(to: p(492, 556)); path.addLine(to: p(360, 556))
        path.move(to: p(400, 516)); path.addLine(to: p(360, 556)); path.addLine(to: p(400, 596))
        return path
    }
}

/// Ícone de template da barra de menu (18 pt): celular + setas. Use `.foregroundStyle(.primary)`.
public struct PocketportMenuBarIcon: View {
    public init() {}
    public var body: some View {
        Image(nsImage: PocketportMenuBarIcon.templateImage)
            .renderingMode(.template)
            .frame(width: 18, height: 18)
    }

    /// Imagem de template (preto + alpha) para o rótulo do MenuBarExtra; o macOS inverte no modo escuro.
    @MainActor public static let templateImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let phone = NSBezierPath(roundedRect: NSRect(x: 10, y: 2.5, width: 6, height: 13), xRadius: 1.6, yRadius: 1.6)
            phone.lineWidth = 1.5
            phone.stroke()
            let lines = NSBezierPath()
            lines.lineWidth = 1.5
            lines.lineCapStyle = .round
            lines.lineJoinStyle = .round
            lines.move(to: NSPoint(x: 12.4, y: 13)); lines.line(to: NSPoint(x: 13.6, y: 13))
            lines.move(to: NSPoint(x: 1.5, y: 6.5)); lines.line(to: NSPoint(x: 7.5, y: 6.5))
            lines.move(to: NSPoint(x: 5.5, y: 4.5)); lines.line(to: NSPoint(x: 7.5, y: 6.5)); lines.line(to: NSPoint(x: 5.5, y: 8.5))
            lines.move(to: NSPoint(x: 7.5, y: 11.5)); lines.line(to: NSPoint(x: 1.5, y: 11.5))
            lines.move(to: NSPoint(x: 3.5, y: 9.5)); lines.line(to: NSPoint(x: 1.5, y: 11.5)); lines.line(to: NSPoint(x: 3.5, y: 13.5))
            lines.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Pocketport"
        return image
    }()
}

/// Banner do README (1280×640, Figma “README Banner”).
public struct PocketportBanner: View {
    public init() {}
    public var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(colors: [abyss, forest], startPoint: .leading, endPoint: .trailing)
            HStack(spacing: 0) {
                PocketportIcon(size: 1024 * 0.4)
                    .padding(.leading, 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pocketport").font(.system(size: 88, weight: .bold)).tracking(-1.5).foregroundStyle(.white)
                    Text("Arquivos do celular e do Kindle no Mac").font(.system(size: 34)).foregroundStyle(Color(hex: 0xD1FAE5)).padding(.top, 8)
                    Text("Nativo · Arrastar e soltar · Android e Kindle")
                        .font(.system(size: 22, weight: .medium)).foregroundStyle(lime).padding(.top, 30)
                }
                .padding(.leading, 40)
            }
        }
        .frame(width: 1280, height: 640)
    }
}

/// Fundo da janela do .dmg (660×400). Os ícones ficam em (165,190) e (495,190), posicionados pelo release.sh.
public struct PocketportDMGBackground: View {
    public init() {}
    public var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [abyss, forest], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text("Arraste o Pocketport para Aplicativos")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 660).offset(y: 44)
            Path { p in
                p.move(to: CGPoint(x: 269, y: 190)); p.addLine(to: CGPoint(x: 389, y: 190))
                p.move(to: CGPoint(x: 369, y: 172)); p.addLine(to: CGPoint(x: 391, y: 190)); p.addLine(to: CGPoint(x: 369, y: 208))
            }
            .stroke(lime, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            Text("Na primeira abertura: Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0xD1FAE5))
                .frame(width: 660).offset(y: 336)
            LinearGradient(colors: [emerald, lime], startPoint: .leading, endPoint: .trailing)
                .frame(width: 660, height: 6).offset(y: 394)
        }
        .frame(width: 660, height: 400, alignment: .topLeading)
    }
}
