import SwiftUI
import UIKit

/// De qué está hecha la consola básica (CaseMaterial en Android). El de plástico es el del propio dibujo.
enum MaterialCarcasa: String, CaseIterable, Identifiable {
    case plastic, clay, paper, pixel, glossy

    static let clave = "materialConsola"
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .plastic: T("Plástico")
        case .clay: T("Plastilina")
        case .paper: T("Papel")
        case .pixel: T("Píxel")
        case .glossy: T("Brillante")
        }
    }

    /// Textura que se pone encima del color: el gris medio lo deja como está
    var textura: String? { self == .plastic ? nil : "material-\(rawValue)" }
}

/// Colores de X, Y, A y B en la consola básica (ButtonPalette en Android).
enum PaletaBotones: String, CaseIterable, Identifiable {
    case candy, arcade, shell, cream, dark, plum

    static let clave = "paletaBotones"
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .candy: T("Dulce")
        case .arcade: T("Arcade")
        case .shell: T("Consola")
        case .cream: T("Crema")
        case .dark: T("Noche")
        case .plum: T("Ciruela")
        }
    }

    func caras(_ color: ColorCarcasa) -> [UInt32] {
        switch self {
        case .candy: [0x35C4B4, 0xB6A4F2, 0xF2746A, 0xF6AB2F]
        case .arcade: [0x5E9BE6, 0x7CC25C, 0xE8635E, 0xF2CB3A]
        case .shell: Array(repeating: color.base, count: 4)
        case .cream: Array(repeating: 0xF0E0BE, count: 4)
        case .dark: Array(repeating: 0x4A4366, count: 4)
        case .plum: Array(repeating: 0x871A68, count: 4)
        }
    }
}

/// Todo lo que cambia el aspecto de la consola básica (CasePaint en Android).
struct PinturaCarcasa: Hashable {
    var color: ColorCarcasa
    var paleta: PaletaBotones = .candy
    var material: MaterialCarcasa = .plastic
    var dibujo: DibujoFondo = .lisa
    var estilo: EstiloArte = .clay
    /// Versión de la foto propia (FotoFondo); 0 = sin foto
    var foto: Double = 0

    fileprivate var clave: String {
        "\(color.id)|\(paleta.rawValue)|\(material.rawValue)|\(dibujo.rawValue)|\(estilo.rawValue)|\(foto)"
    }
}

/// La consola básica: una carcasa dibujada en gris, con el aspecto del icono, que se tiñe con los colores elegidos.
/// Su arte se prepara con arte/scripts/mkbase.py, en el repositorio de Android (BaseConsole.kt es lo mismo allí).
@MainActor
enum ConsolaBasica {
    /// Brillo del plástico en los dibujos: es el que pasa a ser el color elegido
    private static let plastico: Float = 193
    private static let plasticoMascota: Float = 200
    /// Rojo de los botones redondos en los dibujos
    private static let cara: Float = 132
    /// Píxeles del dibujo por cada punto de los dibujos de fondo
    private static let densidad: CGFloat = 2.6

    /// Las grandes ocupan unos 6 MB cada una
    private static let grandes: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 5
        return cache
    }()

    private static let pequenas: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 60
        return cache
    }()

    /// La carcasa pintada. Con `soloBotones` se queda sin plástico, para los botones que se han movido.
    static func carcasa(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa, soloBotones: Bool = false) -> UIImage? {
        let clave = "\(dibujo.archivo)|\(soloBotones)|\(pintura.clave)" as NSString
        if let hecha = grandes.object(forKey: clave) { return hecha }
        guard let hecha = pintar(dibujo, pintura, ancho: Int(dibujo.ancho), soloBotones: soloBotones) else { return nil }
        grandes.setObject(hecha, forKey: clave)
        return hecha
    }

    /// La carcasa pintada en pequeño, para las muestras. El ancho va en puntos.
    static func miniatura(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa, ancho: CGFloat) -> UIImage? {
        let pixeles = min(Int(ancho * UIScreen.main.scale), Int(dibujo.ancho))
        let clave = "\(dibujo.archivo)|\(pixeles)|\(pintura.clave)" as NSString
        if let hecha = pequenas.object(forKey: clave) { return hecha }
        guard let hecha = pintar(dibujo, pintura, ancho: pixeles, soloBotones: false) else { return nil }
        pequenas.setObject(hecha, forKey: clave)
        return hecha
    }

    /// El plástico liso, para donde el dibujo no llega.
    static func placa(tumbado: Bool, _ pintura: PinturaCarcasa) -> UIImage? {
        lisa(tumbado ? "base-horizontal" : "base-vertical", pintura)
    }

    /// El mismo dibujo sin sus botones ni sus pantallas, para cuando se mueve algo.
    static func fondo(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa) -> UIImage? { lisa(dibujo.archivo, pintura) }

    private static func lisa(_ nombre: String, _ pintura: PinturaCarcasa) -> UIImage? {
        let clave = "fondo/\(nombre)|\(pintura.clave)" as NSString
        if let hecha = grandes.object(forKey: clave) { return hecha }
        guard let original = cargar(nombre, "Carcasas/fondo"),
              var lienzo = Pixeles(original, ancho: original.width, alto: original.height),
              let capa = crearCapa(ancho: lienzo.ancho, alto: lienzo.alto, pintura, densidad: densidad) else { return nil }
        lienzo.tenir(con: capa, mascara: nil, plastico: plastico)
        guard let hecha = lienzo.imagen else { return nil }
        grandes.setObject(hecha, forKey: clave)
        return hecha
    }

    /// Una muestra del material con el color elegido.
    static func muestra(_ pintura: PinturaCarcasa) -> UIImage? {
        let clave = "muestra|\(pintura.clave)" as NSString
        if let hecha = pequenas.object(forKey: clave) { return hecha }
        guard let hecha = crearCapa(ancho: 216, alto: 138, pintura, densidad: densidad)?.imagen else { return nil }
        pequenas.setObject(hecha, forKey: clave)
        return hecha
    }

    /// La mascota con el plástico del color de la consola.
    static func mascota(_ postura: PosturaMascota, color: ColorCarcasa) -> UIImage? {
        let clave = "mascota|\(postura.rawValue)|\(color.id)" as NSString
        if let hecha = pequenas.object(forKey: clave) { return hecha }
        guard let original = cargar(postura.arte, "Estilos"), let suya = cargar("\(postura.arte)_mask", "Estilos"),
              var lienzo = Pixeles(original, ancho: original.width, alto: original.height),
              let mascara = Pixeles(suya, ancho: lienzo.ancho, alto: lienzo.alto),
              let capa = Pixeles(liso: color.base, ancho: lienzo.ancho, alto: lienzo.alto) else { return nil }
        lienzo.tenir(con: capa, mascara: mascara, plastico: plasticoMascota)
        guard let hecha = lienzo.imagen else { return nil }
        pequenas.setObject(hecha, forKey: clave)
        return hecha
    }

    // MARK: Pintar

    private static func pintar(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa, ancho: Int, soloBotones: Bool) -> UIImage? {
        let k = CGFloat(ancho) / dibujo.ancho
        let alto = Int((dibujo.alto * k).rounded())
        guard ancho > 0, alto > 0,
              let original = cargar(dibujo.archivo, "Carcasas"), let suya = cargar(dibujo.familia, "Carcasas/base"),
              var lienzo = Pixeles(original, ancho: ancho, alto: alto),
              let mascara = Pixeles(suya, ancho: ancho, alto: alto),
              let capa = crearCapa(ancho: ancho, alto: alto, pintura, densidad: densidad * k) else { return nil }
        lienzo.tenir(con: capa, mascara: mascara, plastico: plastico)
        for (tecla, color) in zip([TeclaCarcasa.X, .Y, .A, .B], pintura.paleta.caras(pintura.color)) {
            guard let sitio = dibujo.teclas[tecla] else { continue }
            let alcance = sitio.rx * 1.15
            let zona = CGRect(x: (sitio.x - alcance) * k, y: (sitio.y - alcance) * k, width: alcance * 2 * k, height: alcance * 2 * k)
            lienzo.tenirBoton(color, en: zona, mascara: mascara, rojo: cara)
        }
        if soloBotones { lienzo.quitarPlastico(mascara) }
        return lienzo.imagen
    }

    /// El color, el dibujo o la foto que toma el plástico, con la textura del material y sin sus luces ni sombras.
    private static func crearCapa(ancho: Int, alto: Int, _ pintura: PinturaCarcasa, densidad: CGFloat) -> Pixeles? {
        guard var capa = Pixeles(liso: pintura.color.base, ancho: ancho, alto: alto) else { return nil }
        let todo = CGRect(x: 0, y: 0, width: ancho, height: alto)
        let foto = FotoFondo.imagen(pintura.foto)
        if pintura.dibujo != .lisa || foto != nil {
            let fondo = FondoConsola(color: pintura.color, dibujo: pintura.dibujo, estilo: pintura.estilo, foto: foto)
                .frame(width: CGFloat(ancho) / densidad, height: CGFloat(alto) / densidad)
            let pintor = ImageRenderer(content: fondo)
            pintor.scale = densidad
            if let cg = pintor.cgImage { capa.dibujar { $0.draw(cg, in: todo) } }
        }
        if let nombre = pintura.material.textura, let textura = cargar(nombre, "Carcasas/base") {
            capa.dibujar { ctx in
                ctx.setBlendMode(.overlay)
                if pintura.material == .glossy {
                    // Sus reflejos cruzan la consola entera
                    ctx.draw(textura, in: todo)
                } else {
                    let k = densidad / Self.densidad
                    ctx.draw(textura, in: CGRect(x: 0, y: 0, width: CGFloat(textura.width) * k, height: CGFloat(textura.height) * k), byTiling: true)
                }
            }
        }
        return capa
    }

    /// Sin guardarla: solo hace falta mientras se pinta.
    private static func cargar(_ nombre: String, _ carpeta: String) -> CGImage? {
        guard let url = Arte.url(nombre, carpeta: carpeta) else { return nil }
        return UIImage(contentsOfFile: url.path)?.cgImage
    }
}

/// Una imagen abierta para cambiarla píxel a píxel: RGBA, con el color ya multiplicado por la opacidad.
private struct Pixeles {
    let ancho: Int
    let alto: Int
    private var datos: [UInt8]

    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    init?(_ imagen: CGImage, ancho: Int, alto: Int) {
        self.ancho = ancho
        self.alto = alto
        datos = [UInt8](repeating: 0, count: ancho * alto * 4)
        guard dibujar({ $0.draw(imagen, in: CGRect(x: 0, y: 0, width: ancho, height: alto)) }) else { return nil }
    }

    init?(liso color: UInt32, ancho: Int, alto: Int) {
        self.ancho = ancho
        self.alto = alto
        datos = [UInt8](repeating: 255, count: ancho * alto * 4)
        for i in 0..<(ancho * alto) {
            datos[i * 4] = UInt8(color >> 16 & 0xFF)
            datos[i * 4 + 1] = UInt8(color >> 8 & 0xFF)
            datos[i * 4 + 2] = UInt8(color & 0xFF)
        }
    }

    @discardableResult
    mutating func dibujar(_ pintar: (CGContext) -> Void) -> Bool {
        let (w, h) = (ancho, alto)
        return datos.withUnsafeMutableBytes { memoria in
            guard let ctx = CGContext(data: memoria.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: Self.srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            pintar(ctx)
            return true
        }
    }

    var imagen: UIImage? {
        guard let proveedor = CGDataProvider(data: Data(datos) as CFData),
              let cg = CGImage(width: ancho, height: alto, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: ancho * 4, space: Self.srgb,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: proveedor,
                               decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Las sombras oscurecen el color nuevo y las luces lo llevan hacia el blanco.
    private static func canal(_ original: Float, _ color: Float, sombra: Float, brillo: Float, cuanto: Float) -> Float {
        let oscuro = color * min(sombra, 1)
        let claro = oscuro + (255 - oscuro) * min(max((sombra - 1) * brillo, 0), 1)
        return original + (claro - original) * cuanto
    }

    private static func aByte(_ v: Float) -> UInt8 { UInt8(min(max(v + 0.5, 0), 255)) }

    /// - mascara: cuánto tiene cada píxel de plástico (en el rojo). Sin ella, todo es plástico.
    mutating func tenir(con capa: Pixeles, mascara: Pixeles?, plastico: Float) {
        let total = ancho * alto * 4
        datos.withUnsafeMutableBufferPointer { memoria in
            let d = memoria
            capa.datos.withUnsafeBufferPointer { c in
                func recorrer(_ m: UnsafeBufferPointer<UInt8>?) {
                    for i in stride(from: 0, to: total, by: 4) {
                        let cuanto = m.map { Float($0[i]) / 255 } ?? 1
                        let opaco = Float(d[i + 3]) / 255
                        if cuanto == 0 || opaco == 0 { continue }
                        let r = Float(d[i]) / opaco
                        let g = Float(d[i + 1]) / opaco
                        let b = Float(d[i + 2]) / opaco
                        let sombra = (r * 0.30 + g * 0.59 + b * 0.11) / plastico
                        d[i] = Self.aByte(Self.canal(r, Float(c[i]), sombra: sombra, brillo: 1.6, cuanto: cuanto) * opaco)
                        d[i + 1] = Self.aByte(Self.canal(g, Float(c[i + 1]), sombra: sombra, brillo: 1.6, cuanto: cuanto) * opaco)
                        d[i + 2] = Self.aByte(Self.canal(b, Float(c[i + 2]), sombra: sombra, brillo: 1.6, cuanto: cuanto) * opaco)
                    }
                }
                if let mascara { mascara.datos.withUnsafeBufferPointer { recorrer($0) } } else { recorrer(nil) }
            }
        }
    }

    /// Un botón redondo: en la máscara, el verde es su plástico y el azul su letra.
    mutating func tenirBoton(_ color: UInt32, en zona: CGRect, mascara: Pixeles, rojo: Float) {
        let nuevo = [Float(color >> 16 & 0xFF), Float(color >> 8 & 0xFF), Float(color & 0xFF)]
        // Las letras son blancas, y en los colores más claros no se leerían
        let claro = nuevo[0] * 0.30 + nuevo[1] * 0.59 + nuevo[2] * 0.11 > 158
        let letra: [Float] = claro ? [0x2A, 0x21, 0x48] : [255, 255, 255]
        let desdeX = max(Int(zona.minX), 0), hastaX = min(Int(zona.maxX), ancho - 1)
        let desdeY = max(Int(zona.minY), 0), hastaY = min(Int(zona.maxY), alto - 1)
        guard desdeX <= hastaX, desdeY <= hastaY else { return }
        for y in desdeY...hastaY {
            for x in desdeX...hastaX {
                // Los otros botones pueden estar así de cerca
                let dx = CGFloat(x) - zona.midX, dy = CGFloat(y) - zona.midY
                if (dx * dx + dy * dy) * 4 > zona.width * zona.width * 0.83 { continue }
                let i = (y * ancho + x) * 4
                let cuanto = Float(mascara.datos[i + 1]) / 255
                if cuanto == 0 { continue }
                let tinta = Float(mascara.datos[i + 2]) / 255
                let sombra = Float(datos[i]) / rojo
                for c in 0..<3 {
                    let original = Float(datos[i + c])
                    let liso = Self.canal(original, nuevo[c], sombra: sombra, brillo: 0.9, cuanto: 1)
                    let escrito = liso + (letra[c] - liso) * tinta
                    datos[i + c] = Self.aByte(original + (escrito - original) * cuanto)
                }
            }
        }
    }

    /// Deja solo los botones.
    mutating func quitarPlastico(_ mascara: Pixeles) {
        for i in stride(from: 0, to: datos.count, by: 4) {
            let queda = Float(255 - mascara.datos[i]) / 255
            if queda == 1 { continue }
            for c in 0..<4 { datos[i + c] = Self.aByte(Float(datos[i + c]) * queda) }
        }
    }
}
