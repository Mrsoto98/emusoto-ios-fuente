import SwiftUI

/// Los colores de los cartuchos (CartridgeColor en Android).
struct ColorCartucho: Equatable, Sendable {
    let cara: UInt32
    let tono: Double

    static let todos: [ColorCartucho] = [
        .init(cara: 0xEE6A5F, tono: 5), .init(cara: 0xF6AB2F, tono: 38), .init(cara: 0x7DBB5C, tono: 100), .init(cara: 0x35C4B4, tono: 173),
        .init(cara: 0x5AA5E6, tono: 208), .init(cara: 0x8B74D6, tono: 255), .init(cara: 0xE57FB0, tono: 330),
    ]

    /// Siempre el mismo para cada juego
    static func de(nombre: String) -> ColorCartucho {
        todos[nombre.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 1_000_003 } % todos.count]
    }

    /// El que más se parece al color vivo más corriente de la portada. nil si no tiene ninguno
    static func de(_ imagen: ImagenJuego) -> ColorCartucho? {
        var votos = [Double](repeating: 0, count: todos.count)
        for y in stride(from: 0, to: imagen.alto, by: max(1, imagen.alto / 32)) {
            for x in stride(from: 0, to: imagen.ancho, by: max(1, imagen.ancho / 32)) {
                let c = imagen.color(x, y)
                let (r, g, b) = (Double(c >> 16 & 0xFF) / 255, Double(c >> 8 & 0xFF) / 255, Double(c & 0xFF) / 255)
                let alto = max(r, g, b), rango = alto - min(r, g, b)
                guard alto >= 0.2, rango / alto >= 0.25 else { continue }
                var tono = alto == r ? (g - b) / rango : (alto == g ? (b - r) / rango + 2 : (r - g) / rango + 4)
                tono = (tono * 60 + 360).truncatingRemainder(dividingBy: 360)
                let mejor = todos.indices.min { lejos(todos[$0].tono, tono) < lejos(todos[$1].tono, tono) } ?? 0
                votos[mejor] += rango
            }
        }
        guard let mejor = votos.indices.max(by: { votos[$0] < votos[$1] }), votos[mejor] > 0 else { return nil }
        return todos[mejor]
    }

    private static func lejos(_ a: Double, _ b: Double) -> Double { min(abs(a - b), 360 - abs(a - b)) }

    /// Mezclado con otro color: 0 es este y 1 el otro
    func mezcla(_ otro: UInt32, _ parte: Double) -> Color {
        func canal(_ salto: UInt32) -> Double { (Double(cara >> salto & 0xFF) * (1 - parte) + Double(otro >> salto & 0xFF) * parte) / 255 }
        return Color(.sRGB, red: canal(16), green: canal(8), blue: canal(0), opacity: 1)
    }
}

/// Un cartucho del estilo elegido con la portada en su etiqueta (Cartridge en Android).
struct Cartucho: View {
    let imagen: UIImage?
    let consola: Consola
    /// Lo que pone si no hay portada. nil: el nombre de la consola
    var etiqueta: String?
    let color: ColorCartucho
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue

    var body: some View {
        let estilo = EstiloArte(rawValue: estiloId) ?? .clay
        let z = estilo.etiquetaCartucho
        GeometryReader { g in
            let ancho = g.size.width * (z[2] - z[0]), alto = g.size.height * (z[3] - z[1])
            ZStack(alignment: .topLeading) {
                if let dibujo = Arte.tenida(estilo.pieza("cartridge"), color: color.cara) {
                    Image(uiImage: dibujo).resizable().frame(width: g.size.width, height: g.size.height)
                }
                ZStack {
                    color.mezcla(0xFFFFFF, 0.78)
                    if let imagen {
                        Image(uiImage: imagen).resizable().interpolation(imagen.suavizado).scaledToFit().padding(5)
                    } else if consola != .ds {
                        Text(etiqueta ?? consola.etiqueta)
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundStyle(color.mezcla(0x2A2148, 0.35))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    } else {
                        // Una cruceta
                        let u = min(ancho, alto) / 5
                        RoundedRectangle(cornerRadius: u * 0.3).fill(Color(hex: color.cara)).frame(width: u, height: u * 3)
                        RoundedRectangle(cornerRadius: u * 0.3).fill(Color(hex: color.cara)).frame(width: u * 3, height: u)
                    }
                }
                .frame(width: ancho, height: alto)
                .clipShape(RoundedRectangle(cornerRadius: estilo.esquina / 2))
                .offset(x: g.size.width * z[0], y: g.size.height * z[1])
            }
        }
        .aspectRatio(0.95, contentMode: .fit)
    }
}

extension UIImage {
    /// Las portadas descargadas son mucho más grandes que los iconos de los juegos y sin suavizar salen con dientes.
    var suavizado: Image.Interpolation { size.width > 128 ? .medium : .none }
}
