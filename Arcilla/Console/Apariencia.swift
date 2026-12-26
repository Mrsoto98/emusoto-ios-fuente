import SwiftUI

/// Colores de la interfaz (los mismos que en Android, ClayUi.kt).
enum Tinta {
    static let ink = Color(hex: 0x2A2148)
    static let amber = Color(hex: 0xF6AB2F)
    static let cream = Color(hex: 0xF7EEDB)
    static let screenDark = Color(hex: 0x1B1630)
}

/// Los 12 colores de carcasa: base, oscuro y claro (plan §6.3).
struct ColorCarcasa: Identifiable, Hashable {
    let id: String
    let base: UInt32
    let oscuro: UInt32
    let claro: UInt32
    /// La lámina con sus colores mezclados (Laminas); en ellos `base` es el que los representa donde solo cabe uno. Los lisos no tienen
    var lamina: String?

    static let todos: [ColorCarcasa] = [
        .init(id: "LILAC", base: 0x8B74D6, oscuro: 0x5D4AA3, claro: 0xAB97EA),
        .init(id: "MINT", base: 0x3FB9AA, oscuro: 0x1F7F78, claro: 0x7FDCCF),
        .init(id: "CORAL", base: 0xEA7468, oscuro: 0xA8443F, claro: 0xF7A59B),
        .init(id: "NIGHT", base: 0x3D3563, oscuro: 0x262041, claro: 0x61568F),
        .init(id: "HONEY", base: 0xECA63A, oscuro: 0xA66D17, claro: 0xFBCF83),
        .init(id: "SKY", base: 0x5AA7E0, oscuro: 0x2F6FA3, claro: 0x97CBF2),
        .init(id: "ROSE", base: 0xE58BB5, oscuro: 0xA8507B, claro: 0xF6BAD5),
        .init(id: "LEAF", base: 0x85B650, oscuro: 0x507B27, claro: 0xB4DA86),
        .init(id: "SNOW", base: 0xE8DFCD, oscuro: 0x857A66, claro: 0xFFFBF2),
        .init(id: "CHERRY", base: 0xC4404F, oscuro: 0x7F2231, claro: 0xE57C86),
        // Los del icono de la app
        .init(id: "GREY", base: 0xC1C0C2, oscuro: 0x77767B, claro: 0xE4E3E6),
        .init(id: "COAL", base: 0x3A3A3F, oscuro: 0x1E1E22, claro: 0x66666D),
    ]

    /// Los que mezclan dos o tres colores (ConsoleShell.mixes en Android). Sus láminas salen de arte/scripts/mkcolores.py, allí.
    static let mezclas: [ColorCarcasa] = [
        mezclado("DUEL", 0xE8283C),
        mezclado("VENOM", 0x7A35D8),
        mezclado("BUBBLEGUM", 0xFF82BE),
        mezclado("BLACK_GOLD", 0xE2A832),
        mezclado("LIGHTNING", 0x1E86FF),
        mezclado("ICE", 0x5DB5F0),
        mezclado("NEON", 0xB536F0),
        mezclado("LAVA", 0xF2571C),
        mezclado("AURORA", 0x2FCF9C),
        mezclado("CHAMELEON", 0x12A5A8),
        mezclado("OCEAN", 0x10A6BC),
        mezclado("RETRO", 0xF0644B),
        mezclado("COTTON", 0xF573C4),
        mezclado("ABYSS", 0x2A62F0),
        mezclado("GLACIER", 0x3A8FE6),
        mezclado("ECLIPSE", 0xD648CC),
    ]

    static let lila = todos[0]

    /// Solo lo llevan escrito los mezclados
    var nombre: String {
        switch id {
        case "DUEL": T("Duelo")
        case "VENOM": T("Veneno")
        case "BUBBLEGUM": T("Chicle")
        case "BLACK_GOLD": T("Oro negro")
        case "LIGHTNING": T("Relámpago")
        case "ICE": T("Hielo")
        case "NEON": T("Neón")
        case "LAVA": T("Lava")
        case "AURORA": T("Aurora")
        case "CHAMELEON": T("Camaleón")
        case "OCEAN": T("Océano")
        case "RETRO": T("Retro")
        case "COTTON": T("Algodón")
        case "ABYSS": T("Abismo")
        case "GLACIER": T("Glaciar")
        case "ECLIPSE": T("Eclipse")
        default: ""
        }
    }

    private static func mezclado(_ id: String, _ color: UInt32) -> ColorCarcasa {
        let liso = propio(color)
        let archivo = "colour-" + id.lowercased().replacingOccurrences(of: "_", with: "-")
        return ColorCarcasa(id: id, base: color, oscuro: liso.oscuro, claro: liso.claro, lamina: archivo)
    }

    /// Uno que no está en la lista. Sus luces y sus sombras se calculan (ConsoleShell.custom en Android).
    static func propio(_ color: UInt32) -> ColorCarcasa {
        func mezcla(_ otro: UInt32, _ cuanto: Double) -> UInt32 {
            [16, 8, 0].reduce(UInt32(0)) { todo, lado in
                let a = Double((color >> UInt32(lado)) & 0xFF)
                let b = Double((otro >> UInt32(lado)) & 0xFF)
                return todo | UInt32(a + (b - a) * cuanto) << UInt32(lado)
            }
        }
        return ColorCarcasa(id: String(format: "#%06X", color), base: color, oscuro: mezcla(0x14102A, 0.42), claro: mezcla(0xFFFFFF, 0.36))
    }

    /// El guardado con ese nombre: uno de la lista o, si empieza por #, uno propio.
    static func de(_ id: String) -> ColorCarcasa {
        if id.hasPrefix("#"), id.count == 7, let color = UInt32(id.dropFirst(), radix: 16) { return propio(color) }
        return (todos + mezclas).first { $0.id == id } ?? .lila
    }
}

/// Lo que hace la mascota: la consola del icono, con brazos y piernas.
enum PosturaMascota: String {
    case wave, cheer, sleep, fix, doubt, play, thumb, run, sad, point

    /// Su dibujo, en gris. Con «_mask» detrás, lo que se tiñe
    var arte: String { "art_mascot_\(rawValue)" }
}

/// Los 4 estilos de arte de la interfaz.
enum EstiloArte: String, CaseIterable, Identifiable {
    case clay, paper, pixel, glossy

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .clay: T("Plastilina")
        case .paper: T("Papel")
        case .pixel: T("Píxel")
        case .glossy: T("Brillante")
        }
    }

    /// Altura del suelo del escenario, en fracción del alto (Onboarding.kt, ConsoleStyle.stage).
    var escenario: CGFloat {
        switch self {
        case .clay: 0.765
        case .paper: 0.745
        case .pixel: 0.825
        case .glossy: 0.765
        }
    }

    func pieza(_ nombre: String) -> String { "art_\(rawValue)_\(nombre)" }
    var escena: String { pieza("scene") }
}

extension Color {
    /// Sus componentes en sRGB, como 0xRRGGBB
    var hex: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func canal(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
        return canal(r) << 16 | canal(g) << 8 | canal(b)
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}
