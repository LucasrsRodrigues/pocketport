import AppKit
import SwiftUI

// Tokens do Figma (Pocketport, página 07 — coleções Color e Dimension).
// Regra da família port: o que tem equivalente no sistema usa o sistema (texto, separador,
// destaque), para acompanhar acessibilidade e a cor de destaque do usuário. O resto vem do Figma.

/// Cor com variante clara e escura, resolvida pelo `colorScheme` do ambiente.
public struct DSColor: ShapeStyle, Sendable {
    let light: Color
    let dark: Color

    init(_ light: UInt32, _ lightAlpha: Double = 1, dark: UInt32, _ darkAlpha: Double = 1) {
        self.light = Color(hex: light, alpha: lightAlpha)
        self.dark = Color(hex: dark, alpha: darkAlpha)
    }

    public func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        (environment.colorScheme == .dark ? dark : light).resolve(in: environment)
    }
}

extension Color {
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

public enum DS {
    public enum Background {
        public static let window = DSColor(0xFFFFFF, dark: 0x1E1E1E)
        public static let content = DSColor(0xFFFFFF, dark: 0x1E1E1E)
        public static let elevated = DSColor(0xFFFFFF, dark: 0x2C2C2E)
        public static let toolbar = DSColor(0xF6F6F8, dark: 0x262628)
    }

    public enum Fill {
        public static let primary = DSColor(0x787880, 0.12, dark: 0x787880, 0.36)
        public static let secondary = DSColor(0x787880, 0.08, dark: 0x787880, 0.25)
        public static let zebra = DSColor(0xF5F5F7, dark: 0x242426)
    }

    public static let separator = Color(nsColor: .separatorColor)
    public static let accent = Color.accentColor

    public enum Status {
        public static let success = Color(hex: 0x30D158)
        public static let warning = Color(hex: 0xFF9F0A)
        public static let danger = Color(hex: 0xFF453A)
        public static let successSoft = DSColor(0x30D158, 0.14, dark: 0x30D158, 0.20)
        public static let warningSoft = DSColor(0xFF9F0A, 0.15, dark: 0xFF9F0A, 0.20)
        public static let dangerSoft = DSColor(0xFF453A, 0.12, dark: 0xFF453A, 0.20)
    }

    /// Cor de identificação do aparelho (só no ícone, nunca como destaque da interface).
    public enum Device {
        public static let android = Color(hex: 0x34A853)
        public static let kindle = Color(hex: 0xF59E0B)
        public static let other = Color(hex: 0x8E8E93)
    }

    public static let selectedSoft = Color.accentColor.opacity(0.14)

    public enum Space {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
    }

    public enum Radius {
        public static let s: CGFloat = 6
        public static let m: CGFloat = 8
        public static let l: CGFloat = 10
        public static let xl: CGFloat = 12
    }

    /// Movimento (Figma 05/08): fast 120 ms, base 180 ms, slow 250 ms, spring de chegada.
    public enum Motion {
        public static let fast = Animation.easeOut(duration: 0.12)
        public static let base = Animation.easeOut(duration: 0.18)
        public static let slow = Animation.easeInOut(duration: 0.25)
        public static let arrive = Animation.spring(response: 0.35, dampingFraction: 0.9)
    }
}
