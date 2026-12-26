import SwiftUI

// La tapa de una palanca se desliza y se inclina hacia donde se empuja, por encima de lo que tiene debajo (StickMotion.kt en Android).

/// La palanca recortada de la carcasa, encima de la que está dibujada: solo se ve mientras no está en el centro.
struct PalancaDibujada: View, Animatable {
    let d: CrucetaDibujada
    /// De -1 a 1 en cada sentido
    var hacia: CGSize

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        let cuanto = hypot(hacia.width, hacia.height)
        // Cerca del centro está encima de la dibujada, así que el cambio no se nota
        let puesto = min(1, cuanto * 8)
        let radio = d.cruz.largo
        let lado = radio * SueloPalanca.alcance * 2
        // Lo de debajo es más grande que la zona de toque: en un overlay no la agranda ni la mueve
        Color.clear.overlay(alignment: .topLeading) {
            if cuanto > 0.01, let suelo = SueloPalanca.de(d) {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: suelo.superficie).resizable()
                        .frame(width: lado, height: lado)
                        .offset(x: d.cruz.x - lado / 2, y: d.cruz.y - lado / 2)
                        .opacity(puesto)
                    CuerpoPalanca(hacia: hacia, centro: CGPoint(x: d.cruz.x, y: d.cruz.y), radio: radio, sombra: puesto, canto: { suelo.tono($0) }) {
                        Color.clear
                            .overlay(alignment: .topLeading) {
                                Image(uiImage: d.imagen).resizable()
                                    .frame(width: d.lienzo.width, height: d.lienzo.height)
                                    .offset(x: d.lienzo.minX, y: d.lienzo.minY)
                            }
                            .clipShape(TapaPalanca(centro: CGPoint(x: d.cruz.x, y: d.cruz.y), radio: radio))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Cualquier otra palanca, que se ve siempre. `contenido` la dibuja en el centro.
struct PalancaMovida<Contenido: View>: View, Animatable {
    var hacia: CGSize
    let centro: CGPoint
    let radio: CGFloat
    let canto: (Double) -> Color
    let contenido: Contenido

    init(hacia: CGSize, centro: CGPoint, radio: CGFloat, canto: @escaping (Double) -> Color, @ViewBuilder contenido: () -> Contenido) {
        self.hacia = hacia
        self.centro = centro
        self.radio = radio
        self.canto = canto
        self.contenido = contenido()
    }

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        CuerpoPalanca(hacia: hacia, centro: centro, radio: radio, sombra: 1, canto: canto) { contenido }
    }
}

/// La sombra, el canto y la tapa. `canto`: su color, más oscuro.
private struct CuerpoPalanca<Contenido: View>: View {
    let hacia: CGSize
    let centro: CGPoint
    let radio: CGFloat
    let sombra: Double
    let canto: (Double) -> Color
    let contenido: Contenido

    /// Lo que se mueve la tapa, en partes de su radio
    private let recorrido: CGFloat = 0.27
    private let capas = 6
    /// Se inclina más que una cruceta
    private let fondo: CGFloat = 0.09

    init(hacia: CGSize, centro: CGPoint, radio: CGFloat, sombra: Double, canto: @escaping (Double) -> Color, @ViewBuilder contenido: () -> Contenido) {
        self.hacia = hacia
        self.centro = centro
        self.radio = radio
        self.sombra = sombra
        self.canto = canto
        self.contenido = contenido()
    }

    var body: some View {
        let dx = hacia.width * radio * recorrido
        let dy = hacia.height * radio * recorrido
        let alcance = radio * 1.16
        ZStack(alignment: .topLeading) {
            Color.clear
            // Está por encima de la carcasa: su sombra cae más abajo y se mueve menos que la tapa
            Color.clear.overlay(alignment: .topLeading) {
                RadialGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .black.opacity(0), location: 1)],
                               center: .center, startRadius: 0, endRadius: alcance)
                    .frame(width: alcance * 2, height: alcance * 2)
                    .offset(x: centro.x + dx * 0.8 - alcance, y: centro.y + dy * 0.8 + radio * 0.09 - alcance)
                    .opacity(0.47 * sombra)
            }
            // Su canto: desde el eje, que casi no se mueve, hasta la tapa
            if hypot(hacia.width, hacia.height) > 0.01 {
                ForEach(0..<capas, id: \.self) { i in
                    let altura = CGFloat(i) / CGFloat(capas)
                    let parte = 0.72 + 0.28 * altura
                    TapaPalanca(centro: centro, radio: radio)
                        .fill(canto(0.45 + 0.25 * Double(altura)))
                        .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: radio, fondo: fondo * altura, hundida: 0))
                        .offset(x: dx * parte, y: dy * parte)
                }
            }
            contenido
                .overlay { LuzCruceta(hacia: hacia, centro: centro, largo: radio).mask { contenido } }
                .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: radio, fondo: fondo, hundida: 0))
                .offset(x: dx, y: dy)
        }
    }
}

/// El círculo de la tapa, sin el filo que la rodea en el dibujo.
private struct TapaPalanca: Shape {
    let centro: CGPoint
    let radio: CGFloat

    func path(in _: CGRect) -> Path {
        let r = radio * 0.98
        return Path(ellipseIn: CGRect(x: centro.x - r, y: centro.y - r, width: r * 2, height: r * 2))
    }
}

/// Lo que hay debajo de la palanca de una carcasa, que el dibujo no trae: lo de alrededor continuado hacia dentro, sin el filo ni la
/// sombra que tiene pintados. Es una imagen pequeña y suave, que se pone más grande.
@MainActor
final class SueloPalanca {
    let superficie: UIImage
    /// El color de la tapa
    private let color: (r: Double, g: Double, b: Double)

    /// La mitad de lo que ocupa, en radios
    static let alcance: CGFloat = 1.3
    private static let lado = 104
    /// Lo que ocupan el filo y la sombra pintados
    private static let filo: Float = 0.08
    private static var ultimo: (imagen: UIImage, cruz: CruzCarcasa, suelo: SueloPalanca)?

    /// El color de la tapa, más oscuro.
    func tono(_ k: Double) -> Color { Color(red: color.r / 255 * k, green: color.g / 255 * k, blue: color.b / 255 * k) }

    static func de(_ d: CrucetaDibujada) -> SueloPalanca? {
        let imagen = d.entera ?? d.imagen
        guard d.lienzo.width > 0, d.lienzo.height > 0, d.cruz.largo > 0 else { return nil }
        // En partes del dibujo, que no cambian al moverla
        let cruz = CruzCarcasa(x: (d.cruz.x - d.lienzo.minX) / d.lienzo.width, y: (d.cruz.y - d.lienzo.minY) / d.lienzo.height,
                               largo: d.cruz.largo / d.lienzo.width, ancho: d.cruz.ancho / d.lienzo.width, redonda: d.cruz.redonda)
        if let u = ultimo, u.imagen === imagen, abs(u.cruz.x - cruz.x) + abs(u.cruz.y - cruz.y) + abs(u.cruz.largo - cruz.largo) < 0.0001 { return u.suelo }
        guard let suelo = SueloPalanca(imagen, cruz) else { return nil }
        ultimo = (imagen, cruz, suelo)
        return suelo
    }

    private init?(_ imagen: UIImage, _ cruz: CruzCarcasa) {
        guard let cg = imagen.cgImage else { return nil }
        let n = Self.lado
        let largo = cruz.largo * CGFloat(cg.width)
        let mitad: CGFloat = largo * Self.alcance
        let sitio = CGRect(x: cruz.x * CGFloat(cg.width) - mitad, y: cruz.y * CGFloat(cg.height) - mitad, width: mitad * 2, height: mitad * 2)
        guard var pixeles = Self.leer(cg, sitio) else { return nil }

        // A cuánto está cada punto del contorno de la tapa, en radios. Dentro es negativo
        let dentro: Float = 0.3
        var lejos = [Float](repeating: 0, count: n * n)
        var fijo = [Bool](repeating: false, count: n * n)
        var suma = (r: 0.0, g: 0.0, b: 0.0)
        var cuantos = 0.0
        for i in 0..<(n * n) {
            // Paso a paso y con sus tipos: a las expresiones largas Xcode se rinde y no compila
            let medio = Float(n) / 2
            let alcance = Float(Self.alcance)
            let px: Float = (Float(i % n) + 0.5) / medio - 1
            let py: Float = (Float(i / n) + 0.5) / medio - 1
            lejos[i] = hypot(px, py) * alcance - 1
            fijo[i] = lejos[i] > Self.filo && pixeles[i * 4 + 3] > 200
            if lejos[i] < -dentro {
                suma.r += Double(pixeles[i * 4])
                suma.g += Double(pixeles[i * 4 + 1])
                suma.b += Double(pixeles[i * 4 + 2])
                cuantos += 1
            }
        }
        cuantos = max(1, cuantos)
        color = (suma.r / cuantos, suma.g / cuantos, suma.b / cuantos)

        for canal in 0..<3 {
            var valores = [Float](repeating: 0, count: n * n)
            for i in 0..<(n * n) { valores[i] = Float(pixeles[i * 4 + canal]) }
            Self.rellenar(&valores, fijo)
            for i in 0..<(n * n) { pixeles[i * 4 + canal] = UInt8(min(255, max(0, valores[i]))) }
        }
        for i in 0..<(n * n) {
            // Con el alfa ya multiplicado, como lo pide CGContext
            let a: Float = 1 - Self.suave(Self.filo / 2, Self.filo, lejos[i])
            for canal in 0..<3 { pixeles[i * 4 + canal] = UInt8(Float(pixeles[i * 4 + canal]) * a) }
            pixeles[i * 4 + 3] = UInt8(255 * a)
        }
        guard let superficie = Self.imagen(pixeles) else { return nil }
        self.superficie = superficie
    }

    private static let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    /// Un trozo del dibujo, en pequeño. La primera fila es la de arriba.
    private static func leer(_ cg: CGImage, _ sitio: CGRect) -> [UInt8]? {
        let n = lado
        var pixeles = [UInt8](repeating: 0, count: n * n * 4)
        let hecho = pixeles.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return false }
            c.interpolationQuality = .medium
            // CGContext cuenta desde abajo
            let k = CGFloat(n) / sitio.width
            let alto = CGFloat(cg.height)
            c.draw(cg, in: CGRect(x: -sitio.minX * k, y: CGFloat(n) - (alto - sitio.minY) * k, width: CGFloat(cg.width) * k, height: alto * k))
            return true
        }
        return hecho ? pixeles : nil
    }

    private static func imagen(_ pixeles: [UInt8]) -> UIImage? {
        var copia = pixeles
        let n = lado
        return copia.withUnsafeMutableBytes { b -> UIImage? in
            CGContext(data: b.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)?.makeImage().map { UIImage(cgImage: $0) }
        }
    }

    /// Cada punto que falta acaba pareciéndose a los de al lado.
    private static func rellenar(_ valores: inout [Float], _ fijo: [Bool]) {
        let n = lado
        var faltan: [Int] = []
        var suma: Float = 0
        for i in 0..<(n * n) {
            if fijo[i] { suma += valores[i] } else { faltan.append(i) }
        }
        let media = suma / Float(max(1, n * n - faltan.count))
        for i in faltan { valores[i] = media }
        let alReves = Array(faltan.reversed())
        for vuelta in 0..<60 {
            for i in (vuelta % 2 == 0 ? faltan : alReves) {
                let x = i % n
                let y = i / n
                let x0 = max(0, x - 1), x1 = min(n - 1, x + 1)
                let y0 = max(0, y - 1), y1 = min(n - 1, y + 1)
                let lados: Float = valores[y * n + x0] + valores[y * n + x1]
                let altos: Float = valores[y0 * n + x] + valores[y1 * n + x]
                valores[i] = (lados + altos) / 4
            }
        }
    }

    private static func suave(_ desde: Float, _ hasta: Float, _ v: Float) -> Float {
        let t = min(1, max(0, (v - desde) / (hasta - desde)))
        return t * t * (3 - 2 * t)
    }
}
