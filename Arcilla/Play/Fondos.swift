import SwiftUI

/// Dibujos del fondo de la consola cuando se juega sin carcasa (ShellPattern y ConsoleFramePainter.kt en Android).
enum DibujoFondo: String, CaseIterable, Identifiable {
    case lisa, hexagonos, topografico, facetas, cubos, olas, hojas, galaxia

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .lisa: T("Lisa")
        case .hexagonos: T("Hexágonos")
        case .topografico: T("Topográfico")
        case .facetas: T("Facetas")
        case .cubos: T("Cubos")
        case .olas: T("Olas")
        case .hojas: T("Hojas")
        case .galaxia: T("Galaxia")
        }
    }

    /// Su lámina. Los demás no tienen dibujo o los pinta `FondoConsola`.
    var lamina: String? {
        switch self {
        case .lisa, .hexagonos: nil
        case .topografico: "pattern-topographic"
        case .facetas: "pattern-facets"
        case .cubos: "pattern-cubes"
        case .olas: "pattern-waves"
        case .hojas: "pattern-leaves"
        case .galaxia: "pattern-galaxy"
        }
    }
}

/// Las láminas de los dibujos y de los materiales: grises, donde el gris medio deja el color como está, y cubren la consola entera.
/// Se preparan con arte/scripts/mkdibujos.py, en el repositorio de Android (PatternSheets.kt es lo mismo allí). Las de los colores mezclados,
/// que salen de mkcolores.py, van a color y ocupan el sitio del color liso.
@MainActor
enum Laminas {
    private static let leidas: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 4
        return cache
    }()

    /// Vienen de pie. Tumbadas se trasponen, sin girarlas, para que la luz siga viniendo de arriba a la izquierda.
    static func imagen(_ nombre: String, tumbada: Bool) -> UIImage? {
        let clave = "\(nombre)|\(tumbada)" as NSString
        if let leida = leidas.object(forKey: clave) { return leida }
        guard let url = Arte.url(nombre, carpeta: "Carcasas/base"), let original = UIImage(contentsOfFile: url.path) else { return nil }
        let hecha = tumbada ? traspuesta(original) ?? original : original
        leidas.setObject(hecha, forKey: clave)
        return hecha
    }

    private static func traspuesta(_ original: UIImage) -> UIImage? {
        guard let cg = original.cgImage else { return nil }
        let ancho = cg.height
        let alto = cg.width
        guard let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // Aquí la altura se cuenta desde abajo: la esquina de arriba a la izquierda se queda en su sitio
        ctx.concatenate(CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: CGFloat(ancho), ty: CGFloat(alto)))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx.makeImage().map { UIImage(cgImage: $0) }
    }

    /// Lo que ocupa la lámina para cubrir ese tamaño, centrada.
    static func sitio(_ lamina: CGSize, en tamano: CGSize, aumento: CGFloat) -> CGRect {
        let escala = max(tamano.width / lamina.width, tamano.height / lamina.height) * aumento
        let w = lamina.width * escala
        let h = lamina.height * escala
        return CGRect(x: (tamano.width - w) / 2, y: (tamano.height - h) / 2, width: w, height: h)
    }

    private static var pequenas: [String: UIImage] = [:]

    /// Un color mezclado en pequeño, para la lista de colores.
    static func muestra(_ nombre: String) -> UIImage? {
        if let hecha = pequenas[nombre] { return hecha }
        guard let url = Arte.url(nombre, carpeta: "Carcasas/base"),
              let hecha = UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 192, height: 288)) else { return nil }
        pequenas[nombre] = hecha
        return hecha
    }

    /// Las muestras, que van aumentadas, la enseñan siempre de pie
    static func vaTumbada(_ tamano: CGSize, aumento: CGFloat) -> Bool { tamano.width > tamano.height && aumento == 1 }
}

/// Números al azar que salen siempre iguales con la misma semilla (así el dibujo no se mueve).
private struct Azar {
    private var estado: UInt64

    init(_ semilla: UInt64) { estado = semilla &* 0x9E3779B97F4A7C15 | 1 }

    mutating func siguiente() -> UInt64 {
        estado ^= estado << 13
        estado ^= estado >> 7
        estado ^= estado << 17
        return estado
    }

    mutating func decimal() -> CGFloat { CGFloat(siguiente() >> 11) / CGFloat(1 << 53) }
    mutating func entero(_ hasta: Int) -> Int { Int(siguiente() % UInt64(max(hasta, 1))) }
    mutating func siOno() -> Bool { siguiente() & 1 == 0 }
}

/// Las fotos que el usuario pone de fondo (Application Support/emusoto/fondo-<versión>.jpg), una por consola.
enum FotoFondo {
    /// Cambia cada vez que se elige una foto nueva; 0 = sin foto
    static let clave = "fotoFondo"
    private static let leidas: NSCache<NSNumber, UIImage> = {
        let cache = NSCache<NSNumber, UIImage>()
        cache.countLimit = 4
        return cache
    }()

    private static var carpeta: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("emusoto")
    }

    private static func archivo(_ version: Double) -> URL { carpeta.appendingPathComponent("fondo-\(Int(version)).jpg") }

    static func imagen(_ version: Double) -> UIImage? {
        guard version > 0 else { return nil }
        let clave = NSNumber(value: version)
        if let leida = leidas.object(forKey: clave) { return leida }
        // Cuando había una sola para todas, se llamaba fondo.jpg
        guard let imagen = UIImage(contentsOfFile: archivo(version).path)
                ?? UIImage(contentsOfFile: carpeta.appendingPathComponent("fondo.jpg").path) else { return nil }
        leidas.setObject(imagen, forKey: clave)
        return imagen
    }

    /// Guarda la foto elegida, reducida para que no ocupe memoria de más. Devuelve su versión.
    static func guardar(_ datos: Data) -> Double? {
        guard let original = UIImage(data: datos) else { return nil }
        let lado: CGFloat = 1600
        let escala = min(1, lado / max(original.size.width, original.size.height))
        let tamano = CGSize(width: original.size.width * escala, height: original.size.height * escala)
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let reducida = UIGraphicsImageRenderer(size: tamano, format: formato).image { _ in
            original.draw(in: CGRect(origin: .zero, size: tamano))
        }
        let version = Date().timeIntervalSince1970.rounded()
        guard let jpg = reducida.jpegData(compressionQuality: 0.85) else { return nil }
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        return (try? jpg.write(to: archivo(version), options: .atomic)) != nil ? version : nil
    }
}

/// La consola sin carcasa: su color, el dibujo elegido y el marco oscuro alrededor de cada pantalla.
struct FondoConsola: View {
    let color: ColorCarcasa
    let dibujo: DibujoFondo
    /// Cuánto más grande que de costumbre es el dibujo, para las muestras
    var aumento: CGFloat = 1
    /// Pantallas (en puntos de la vista); se dejan huecas
    var pantallas: [CGRect] = []
    /// Foto propia: tapa el color y el dibujo
    var foto: UIImage?

    var body: some View {
        Canvas { ctx, tamano in
            let todo = CGRect(origin: .zero, size: tamano)
            ctx.fill(Path(todo), with: .color(Color(hex: color.base)))
            if let foto {
                // La foto cubre toda la consola, centrada
                let escala = max(tamano.width / foto.size.width, tamano.height / foto.size.height)
                let w = foto.size.width * escala
                let h = foto.size.height * escala
                ctx.draw(Image(uiImage: foto), in: CGRect(x: (tamano.width - w) / 2, y: (tamano.height - h) / 2, width: w, height: h))
            } else {
                if let nombre = color.lamina, let mezcla = Laminas.imagen(nombre, tumbada: Laminas.vaTumbada(tamano, aumento: aumento)) {
                    ctx.draw(Image(uiImage: mezcla), in: Laminas.sitio(mezcla.size, en: tamano, aumento: aumento))
                }
                pintar(dibujo, en: &ctx, tamano: tamano)
            }
            // Marco de las pantallas, con la luz en el borde de abajo
            for p in pantallas where p.width > 0 {
                let marco = p.insetBy(dx: -6, dy: -6)
                let forma = Path(roundedRect: marco, cornerRadius: 10)
                ctx.stroke(forma.offsetBy(dx: 0, dy: 2), with: .color(Color(hex: color.claro)), lineWidth: 2)
                ctx.fill(forma, with: .color(Tinta.screenDark))
            }
        }
        .allowsHitTesting(false)
    }

    private func tono(_ hex: UInt32, _ alfa: Double) -> GraphicsContext.Shading {
        .color(Color(hex: hex).opacity(alfa))
    }

    private func pintar(_ dibujo: DibujoFondo, en ctx: inout GraphicsContext, tamano: CGSize) {
        let w = tamano.width
        let h = tamano.height
        let claro = color.claro
        let oscuro = color.oscuro
        switch dibujo {
        case .lisa:
            break

        case .hexagonos:
            var azar = Azar(3)
            let lado: CGFloat = 17
            let pasoX = lado * 1.732
            let pasoY = lado * 1.5
            var hexagono = Path()
            for i in 0..<6 {
                let angulo = (60.0 * Double(i) + 30) * .pi / 180
                let p = CGPoint(x: lado * 0.88 * cos(angulo), y: lado * 0.88 * sin(angulo))
                if i == 0 { hexagono.move(to: p) } else { hexagono.addLine(to: p) }
            }
            hexagono.closeSubpath()
            var fila = 0
            while CGFloat(fila) * pasoY < h + lado {
                var x: CGFloat = fila % 2 == 0 ? 0 : pasoX / 2
                while x < w + lado {
                    let relleno: GraphicsContext.Shading
                    switch azar.entero(6) {
                    case 0: relleno = tono(claro, 0.69)
                    case 1, 2: relleno = tono(oscuro, 0.5)
                    default: relleno = tono(oscuro, 0.22)
                    }
                    ctx.fill(hexagono.offsetBy(dx: x, dy: CGFloat(fila) * pasoY), with: relleno)
                    x += pasoX
                }
                fila += 1
            }

        case .topografico, .facetas, .cubos, .olas, .hojas, .galaxia:
            guard let nombre = dibujo.lamina,
                  let lamina = Laminas.imagen(nombre, tumbada: Laminas.vaTumbada(tamano, aumento: aumento)) else { break }
            var encima = ctx
            encima.blendMode = .overlay
            encima.draw(Image(uiImage: lamina), in: Laminas.sitio(lamina.size, en: tamano, aumento: aumento))
        }
    }
}
