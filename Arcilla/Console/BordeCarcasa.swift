import UIKit

/// El borde de la carcasa: un tubo de cristal teñido en el filo del móvil, con los colores que la carcasa tiene al lado, un brillo fino y una
/// sombra que se mete hacia dentro. El dibujo sigue por debajo hasta el filo de la vista, y también los botones y el juego.
///
/// Es igual que CaseRim en Android: los números tienen que ser los mismos en los dos.
enum BordeCarcasa {
    /// Sin puntos: @AppStorage no se entera de los cambios en las claves que los llevan
    static func clave(_ tema: String) -> String { "marcoCarcasa_\(tema)" }

    /// Cambia cada vez que se pone o se quita, para que lo que se está viendo se dibuje de nuevo
    static let claveCambios = "marcoCarcasaCambios"

    /// La consola básica solo lo lleva si se pide
    static func puesto(_ tema: String) -> Bool { UserDefaults.standard.object(forKey: clave(tema)) as? Bool ?? (tema != Carcasas.basica) }

    static func poner(_ si: Bool, _ tema: String) {
        let ajustes = UserDefaults.standard
        ajustes.set(si, forKey: clave(tema))
        ajustes.set(ajustes.integer(forKey: claveCambios) + 1, forKey: claveCambios)
    }

    /// Lo que ocupa con su sombra, en píxeles del dibujo
    static let ancho = 54

    /// Lo que ocupa en los dibujos el borde que algunos traen pintado (Carcasas/borde)
    static let anchoPintado = 29

    /// Distancias al filo, en píxeles del dibujo, de los valores de abajo
    private static let sitios: [Float] = [0, 2, 5, 8, 10, 12, 14, 17, 20, 24, 30, 40, 54]
    /// Cuánto tapa el cristal lo que tiene debajo
    private static let cristal: [Float] = [0.86, 0.84, 0.80, 0.80, 0.80, 0.78, 0.74, 0.62, 0, 0, 0, 0, 0]
    /// La luz del cristal, que es del color de la carcasa
    private static let luz: [Float] = [0.16, 0.30, 0.40, 0.60, 0.98, 0.90, 0.55, 0.26, 0.18, 0.18, 0.18, 0.18, 0.18]
    /// El brillo, casi blanco
    private static let brillo: [Float] = [0, 0, 0, 0.22, 0.80, 0.52, 0.05, 0, 0, 0, 0, 0, 0]
    /// La sombra sobre el dibujo
    private static let sombra: [Float] = [0.70, 0.70, 0.70, 0.70, 0.70, 0.70, 0.70, 0.70, 0.62, 0.47, 0.29, 0.10, 0]

    /// A cuánto de las esquinas redondas, hacia fuera, se llega al color de la carcasa, en píxeles del dibujo, y su luz
    private static let lejos = 10
    private static let luzFuera: Float = 0.5

    /// Valores por cada píxel del dibujo en las tablas
    private static let pasos = 8
    /// Radio de las esquinas, en píxeles del dibujo, para cuando no se sabe el de la pantalla
    private static let esquinaDibujo: CGFloat = 48
    /// Lado de los cuadros en los que se toman los colores de la carcasa, en píxeles del dibujo
    private static let cuadro: CGFloat = 16

    private static let hechos: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 3
        return cache
    }()

    /// Radio de las esquinas de la pantalla, para que el borde vaya por ellas. iOS no lo dice: se sabe por el tamaño de cada iPhone.
    static func esquina(_ vista: CGSize) -> CGFloat {
        switch (min(vista.width, vista.height), max(vista.width, vista.height)) {
        case (402, 874), (440, 956), (420, 912): return 62
        case (393, 852), (430, 932): return 55
        case (428, 926): return 53
        case (390, 844): return 47
        case (375, 812), (414, 896): return 41
        case let (corto, largo): return largo > corto * 1.9 ? 47 : 0
        }
    }

    private static func radio(_ vista: CGSize, _ unidad: CGFloat) -> CGFloat {
        min(max(esquina(vista), esquinaDibujo * unidad), min(vista.width, vista.height) / 2)
    }

    /// El borde entero, del tamaño de la vista, para ponerlo encima de la carcasa.
    ///
    /// - Parameters:
    ///   - unidad: puntos por cada píxel del dibujo
    ///   - sitio: dónde va en la vista el fondo de la carcasa
    ///   - nombre: distinto para cada carcasa
    ///   - capas: las imágenes de las que toma sus colores, de abajo arriba. Solo se piden si no estaba hecho
    static func imagen(_ vista: CGSize, unidad: CGFloat, sitio: CGRect, nombre: String, capas: () -> [UIImage]) -> UIImage? {
        guard vista.width > 0, vista.height > 0, unidad > 0 else { return nil }
        let clave = "\(nombre)|\(vista)|\(sitio)" as NSString
        if let hecha = hechos.object(forKey: clave) { return hecha }
        let escala = UIGraphicsImageRendererFormat.preferred().scale
        let w = Int((vista.width * escala).rounded()), h = Int((vista.height * escala).rounded())
        let lado = max(1, Int((cuadro * unidad * escala).rounded()))
        guard w > 0, h > 0, let colores = Colores(ancho: w, alto: h, lado: lado, escala: escala, sitio: sitio, capas: capas()) else { return nil }

        let u = Float(unidad * escala)
        let radio = Float(Self.radio(vista, unidad) * escala)
        let banda = min(Int((Float(ancho) * u).rounded(.up)), w)
        let extremos = max(banda, Int(radio.rounded(.up)))
        let tapa = tabla(cristal), claro = tabla(luz), blanco = tabla(brillo), oscuro = tabla(sombra)
        var pixeles = [UInt8](repeating: 0, count: w * h * 4)
        pixeles.withUnsafeMutableBufferPointer { destino in
            func pintar(_ y: Int, _ columnas: Range<Int>) {
                let cy = Float(y) + 0.5
                let dy = min(cy, Float(h) - cy)
                for x in columnas {
                    let cx = Float(x) + 0.5
                    let dx = min(cx, Float(w) - cx)
                    let enEsquina = dx < radio && dy < radio
                    let d = enEsquina ? radio - hypotf(radio - dx, radio - dy) : min(dx, dy)
                    let sitio = max(0, d) / u
                    if sitio >= Float(ancho) { continue }
                    let i = (y * w + x) * 4
                    let paso = min(Int(sitio * Float(pasos)), ancho * pasos - 1)
                    // El brillo es más fuerte en los lados que en medio de las esquinas
                    var giro: Float = 1
                    if enEsquina {
                        let angulo: Float = atan2f(radio - dy, radio - dx) * 4 / Float.pi
                        giro = 0.62 + 0.38 * abs(angulo - 1)
                    }
                    let c: SIMD4<Float> = colores.en(cx, cy)
                    let gris: Float = (c.x + c.y + c.z) / 3
                    let mayor: Float = max(c.x, c.y, c.z)
                    // El mismo color, más vivo y tan claro como puede ser
                    let tope: Float = min(gris + (mayor - gris) * 1.65, 255) + 16
                    let nivel: Float = 0.72 + 0.28 * mayor / 255
                    // Fuera de las esquinas redondas el móvil lo tapa, pero en una captura se ve: el color de la carcasa, sin el juego
                    let fuera: Float = min(max(-d / (Float(lejos) * u), 0), 1)
                    let t: Float = tapa[paso] + (1 - tapa[paso]) * fuera
                    let clara: Float = claro[paso] + (luzFuera - claro[paso]) * fuera
                    let s: Float = oscuro[paso], b: Float = blanco[paso] * giro
                    for canal in 0..<3 {
                        let suyo: Float = c[canal]
                        let vivo: Float = gris + (suyo - gris) * 1.65
                        let tinte: Float = (min(max(vivo, 0), 255) + 16) / tope
                        let tenido: Float = 255 * tinte * clara * nivel
                        let brillante: Float = 255 * (tinte * 0.35 + 0.65)
                        var valor: Float = suyo * 0.20 * s
                        valor += (tenido - valor) * t
                        valor += (brillante - valor) * b
                        let puesto: Float = min(max(valor, 0), 255)
                        destino[i + canal] = UInt8(puesto.rounded())
                    }
                    let deja: Float = d < 0 ? 0 : (1 - s) * (1 - t) * (1 - b)
                    let alfa: Float = (1 - deja) * 255
                    destino[i + 3] = UInt8(alfa.rounded())
                    // Un color no puede pasar de lo que tapa
                    for canal in 0..<3 { destino[i + canal] = min(destino[i + canal], destino[i + 3]) }
                }
            }
            for y in 0..<h {
                if y < extremos || y >= h - extremos || banda * 2 >= w {
                    pintar(y, 0..<w)
                } else {
                    pintar(y, 0..<banda)
                    pintar(y, (w - banda)..<w)
                }
            }
        }
        guard let datos = CGDataProvider(data: Data(pixeles) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: datos,
                               decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let hecha = UIImage(cgImage: cg, scale: escala, orientation: .up)
        hechos.setObject(hecha, forKey: clave)
        return hecha
    }

    /// Los valores de `sitios` para cada octavo de píxel del dibujo.
    private static func tabla(_ valores: [Float]) -> [Float] {
        (0..<(ancho * pasos)).map { (paso: Int) -> Float in
            let sitio: Float = (Float(paso) + 0.5) / Float(pasos)
            let i = sitios.firstIndex { $0 > sitio } ?? sitios.count - 1
            let antes: Float = valores[i - 1], despues: Float = valores[i]
            let parte: Float = (sitio - sitios[i - 1]) / (sitios[i] - sitios[i - 1])
            return antes + (despues - antes) * parte
        }
    }

    /// Los colores de la carcasa alrededor de cada punto, muy difuminados.
    private struct Colores {
        private let lado: Float
        private let columnas: Int
        private let filas: Int
        private let valores: [SIMD4<Float>]

        /// `ancho`, `alto` y `lado`, en píxeles de la pantalla
        init?(ancho: Int, alto: Int, lado: Int, escala: CGFloat, sitio: CGRect, capas: [UIImage]) {
            let columnas = (ancho + lado - 1) / lado, filas = (alto + lado - 1) / lado
            self.lado = Float(lado)
            self.columnas = columnas
            self.filas = filas
            // Se dibuja en pequeño: cada píxel es un cuadro. Donde no hay carcasa (los huecos de las pantallas) queda transparente y no cuenta
            var bytes = [UInt8](repeating: 0, count: columnas * filas * 4)
            let hecho = bytes.withUnsafeMutableBytes { memoria -> Bool in
                guard let c = CGContext(data: memoria.baseAddress, width: columnas, height: filas, bitsPerComponent: 8, bytesPerRow: columnas * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.interpolationQuality = .high
                c.translateBy(x: 0, y: CGFloat(filas))
                c.scaleBy(x: escala / CGFloat(lado), y: -escala / CGFloat(lado))
                UIGraphicsPushContext(c)
                capas.forEach { $0.draw(in: sitio) }
                UIGraphicsPopContext()
                return true
            }
            guard hecho else { return nil }
            // Paso a paso y con sus tipos: en una sola expresión, Xcode se rinde y no compila
            var leidos = [SIMD4<Float>](repeating: .zero, count: columnas * filas)
            for i in leidos.indices {
                let j = i * 4
                let rojo = Float(bytes[j]), verde = Float(bytes[j + 1]), azul = Float(bytes[j + 2])
                let tapa = Float(bytes[j + 3]) / 255
                leidos[i] = SIMD4<Float>(rojo, verde, azul, tapa)
            }
            // Dos veces, cada cuadro con los dos que tiene a cada lado
            for _ in 0..<2 {
                let antes = leidos
                for fila in 0..<filas {
                    for columna in 0..<columnas {
                        var suma = SIMD4<Float>.zero
                        let y0 = max(0, fila - 2), y1 = min(filas - 1, fila + 2)
                        let x0 = max(0, columna - 2), x1 = min(columnas - 1, columna + 2)
                        for y in y0...y1 {
                            for x in x0...x1 { suma += antes[y * columnas + x] }
                        }
                        leidos[fila * columnas + columna] = suma
                    }
                }
            }
            for i in leidos.indices {
                let peso: Float = max(leidos[i].w, 0.01)
                leidos[i] /= peso
            }
            valores = leidos
        }

        func en(_ x: Float, _ y: Float) -> SIMD4<Float> {
            let columna: Float = min(max(x / lado - 0.5, 0), Float(columnas - 1))
            let fila: Float = min(max(y / lado - 0.5, 0), Float(filas - 1))
            let i = Int(columna), a = Int(fila)
            let d = min(i + 1, columnas - 1), b = min(a + 1, filas - 1)
            let fx = columna - Float(i), fy = fila - Float(a)
            let ai: SIMD4<Float> = valores[a * columnas + i], ad: SIMD4<Float> = valores[a * columnas + d]
            let bi: SIMD4<Float> = valores[b * columnas + i], bd: SIMD4<Float> = valores[b * columnas + d]
            let arriba: SIMD4<Float> = mezcla(ai, ad, fx)
            let abajo: SIMD4<Float> = mezcla(bi, bd, fx)
            return mezcla(arriba, abajo, fy)
        }

        private func mezcla(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ parte: Float) -> SIMD4<Float> {
            let cambio: SIMD4<Float> = b - a
            return a + cambio * parte
        }
    }
}
