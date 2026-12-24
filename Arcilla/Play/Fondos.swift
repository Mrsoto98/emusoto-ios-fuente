import SwiftUI

/// Dibujos del fondo de la consola cuando se juega sin carcasa (ShellPattern y ConsoleFramePainter.kt en Android).
enum DibujoFondo: String, CaseIterable, Identifiable {
    case lisa, relieve, rayas, confeti, hexagonos, circuito, camuflaje, carbono

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .lisa: T("Lisa")
        case .relieve: T("Relieve")
        case .rayas: T("Rayas")
        case .confeti: T("Confeti")
        case .hexagonos: T("Hexágonos")
        case .circuito: T("Circuito")
        case .camuflaje: T("Camuflaje")
        case .carbono: T("Carbono")
        }
    }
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
    let estilo: EstiloArte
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

        case .relieve:
            // El estante del estilo, teñido del color de la consola y repetido en espejo
            guard let arte = Arte.tenida(estilo.pieza("shelf"), color: color.base) else { break }
            let escala = max(w, h) / max(arte.size.width, arte.size.height)
            let aw = arte.size.width * escala
            let ah = arte.size.height * escala
            let imagen = ctx.resolve(Image(uiImage: arte))
            var fila = 0
            var y: CGFloat = 0
            while y < h {
                var columna = 0
                var x: CGFloat = 0
                while x < w {
                    var copia = ctx
                    copia.translateBy(x: x + (columna % 2 == 1 ? aw : 0), y: y + (fila % 2 == 1 ? ah : 0))
                    copia.scaleBy(x: columna % 2 == 1 ? -1 : 1, y: fila % 2 == 1 ? -1 : 1)
                    copia.draw(imagen, in: CGRect(x: 0, y: 0, width: aw, height: ah))
                    x += aw
                    columna += 1
                }
                y += ah
                fila += 1
            }

        case .rayas:
            var x = -h
            var rayas = Path()
            while x < w + h {
                rayas.move(to: CGPoint(x: x, y: h))
                rayas.addLine(to: CGPoint(x: x + h, y: 0))
                x += 38
            }
            ctx.stroke(rayas, with: tono(claro, 0.4), lineWidth: 13)

        case .confeti:
            var azar = Azar(7)
            let colores: [UInt32] = [claro, oscuro, 0xF7EEDB, claro]
            let celda: CGFloat = 24
            var y: CGFloat = 0
            while y < h {
                var x: CGFloat = 0
                while x < w {
                    let c = colores[azar.entero(colores.count)]
                    let cx = x + azar.decimal() * celda
                    let cy = y + azar.decimal() * celda
                    let r = 1.6 + azar.decimal() * 2.4
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(Color(hex: c)))
                    x += celda
                }
                y += celda
            }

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

        case .circuito:
            var azar = Azar(11)
            let celda: CGFloat = 16
            let pistas = Int(w * h / (celda * celda) / 9)
            for _ in 0..<pistas {
                var x = CGFloat(azar.entero(Int(w / celda) + 1)) * celda
                var y = CGFloat(azar.entero(Int(h / celda) + 1)) * celda
                let relleno = azar.entero(4) == 0 ? tono(claro, 1) : tono(oscuro, 0.63)
                let dx: CGFloat = azar.siOno() ? 1 : -1
                let dy: CGFloat = azar.siOno() ? 1 : -1
                var linea = Path()
                var puntos = Path(ellipseIn: CGRect(x: x - 3.6, y: y - 3.6, width: 7.2, height: 7.2))
                linea.move(to: CGPoint(x: x, y: y))
                for paso in 0..<3 {
                    let largo = CGFloat(1 + azar.entero(3)) * celda
                    if paso <= 1 { x += dx * largo }
                    if paso >= 1 { y += dy * largo }
                    linea.addLine(to: CGPoint(x: x, y: y))
                }
                puntos.addEllipse(in: CGRect(x: x - 3.6, y: y - 3.6, width: 7.2, height: 7.2))
                ctx.stroke(linea, with: relleno, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                ctx.fill(puntos, with: relleno)
            }

        case .camuflaje:
            var azar = Azar(5)
            let colores = [tono(oscuro, 0.69), tono(claro, 0.63), tono(oscuro, 0.38)]
            let manchas = max(Int(w * h / 2600), 12)
            for _ in 0..<manchas {
                let x = azar.decimal() * w
                let y = azar.decimal() * h
                let relleno = colores[azar.entero(colores.count)]
                var mancha = Path()
                for _ in 0..<4 {
                    let r = 9 + azar.decimal() * 17
                    let izq = x + (azar.decimal() - 0.5) * 56 - r * 1.5
                    let arriba = y + (azar.decimal() - 0.5) * 26 - r * 0.8
                    let der = x + (azar.decimal() - 0.5) * 20 + r * 1.5
                    let abajo = y + (azar.decimal() - 0.5) * 10 + r * 0.8
                    mancha.addEllipse(in: CGRect(x: izq, y: arriba, width: max(der - izq, 1), height: max(abajo - arriba, 1)))
                }
                // Los óvalos de una mancha se unen en una sola forma
                ctx.fill(mancha, with: relleno, style: FillStyle(eoFill: false))
            }

        case .carbono:
            let celda: CGFloat = 7
            var encima = Path()
            var debajo = Path()
            var brillo = Path()
            var fila = 0
            while CGFloat(fila) * celda < h {
                var columna = 0
                while CGFloat(columna) * celda < w {
                    // Dos hilos de tela que pasan uno por encima del otro
                    let r = CGRect(x: CGFloat(columna) * celda, y: CGFloat(fila) * celda, width: celda, height: celda)
                    if (columna + fila) % 4 < 2 {
                        encima.addRect(r)
                        brillo.addRect(CGRect(x: r.minX, y: r.minY, width: celda, height: celda * 0.35))
                    } else {
                        debajo.addRect(r)
                    }
                    columna += 1
                }
                fila += 1
            }
            ctx.fill(encima, with: tono(oscuro, 0.66))
            ctx.fill(debajo, with: tono(oscuro, 0.25))
            ctx.fill(brillo, with: tono(claro, 0.22))
        }
    }
}
