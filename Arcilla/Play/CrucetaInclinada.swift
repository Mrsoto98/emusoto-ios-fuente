import SwiftUI

// Una cruceta es una sola pieza sobre un eje: al pulsar un lado, ese lado baja y se aleja, y el contrario sube (DpadTilt.kt en Android).

/// La cruceta o la palanca de una carcasa. Todo en puntos de su zona de toque.
struct CrucetaDibujada {
    let imagen: UIImage
    /// El dibujo entero
    let lienzo: CGRect
    let cruz: CruzCarcasa
    /// De dónde sacar lo que hay alrededor de la cruz, si en `imagen` están solo los botones
    var entera: UIImage?
}

/// El contorno de la cruz.
struct FormaCruz: Shape {
    let cruz: CruzCarcasa
    /// Para dejar fuera lo que la rodea en el dibujo
    var margen: CGFloat = 0

    func path(in _: CGRect) -> Path {
        let largo = max(0, cruz.largo - margen)
        let ancho = max(0, cruz.ancho - margen)
        let esquina = CGSize(width: ancho * 0.3, height: ancho * 0.3)
        let tumbado = CGRect(x: cruz.x - largo, y: cruz.y - ancho, width: largo * 2, height: ancho * 2)
        let derecho = CGRect(x: cruz.x - ancho, y: cruz.y - largo, width: ancho * 2, height: largo * 2)
        return Path(roundedRect: tumbado, cornerSize: esquina).union(Path(roundedRect: derecho, cornerSize: esquina))
    }
}

/// La cruceta recortada de la carcasa, encima de la que está dibujada: solo se ve mientras está inclinada.
struct CrucetaInclinada: View, Animatable {
    let d: CrucetaDibujada
    /// De -1 a 1 en cada sentido
    var hacia: CGSize
    /// Las capas de su canto
    private static let canto = 8

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        let cuanto = min(1, hypot(hacia.width, hacia.height))
        let puesto = min(1, cuanto * 3)
        let largo = d.cruz.largo
        let forma = FormaCruz(cruz: d.cruz, margen: largo * 0.03)
        let centro = CGPoint(x: d.cruz.x, y: d.cruz.y)
        // Lo de debajo es más grande que la zona de toque: en un overlay no la agranda ni la mueve
        Color.clear.overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if cuanto > 0.01, let suelo = SueloCruceta.de(d) {
                    let lado = largo * SueloCruceta.alcance * 2
                    Image(uiImage: suelo.superficie).resizable()
                        .frame(width: lado, height: lado)
                        .offset(x: centro.x - lado / 2, y: centro.y - lado / 2)
                        .opacity(puesto)
                    // La sombra sale más por el lado que sube
                    Image(uiImage: suelo.sombra).resizable()
                        .frame(width: lado, height: lado)
                        .offset(x: centro.x - lado / 2 - hacia.width * largo * 0.07,
                                y: centro.y - lado / 2 - hacia.height * largo * 0.07 + largo * 0.035)
                        .opacity(0.59 * puesto)
                    // Su grosor: desde la carcasa, donde casi no se mueve, hasta la cara
                    ForEach(0..<Self.canto, id: \.self) { i in
                        let altura = CGFloat(i) / CGFloat(Self.canto)
                        forma.fill(suelo.tono(0.42 + 0.25 * Double(altura)))
                            .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: largo, altura: 0.25 + 0.75 * altura))
                    }
                }
                Color.clear
                    .overlay(alignment: .topLeading) {
                        Image(uiImage: d.imagen).resizable()
                            .frame(width: d.lienzo.width, height: d.lienzo.height)
                            .offset(x: d.lienzo.minX, y: d.lienzo.minY)
                    }
                    .overlay { LuzCruceta(hacia: hacia, centro: centro, largo: largo) }
                    .clipShape(forma)
                    .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: largo))
            }
        }
        .opacity(cuanto > 0.01 ? 1 : 0)
        .allowsHitTesting(false)
    }
}

/// Cualquier otra cruceta, que se ve siempre. `largo`: del centro a la punta.
struct Inclinada<Contenido: View>: View, Animatable {
    var hacia: CGSize
    let centro: CGPoint
    let largo: CGFloat
    let contenido: Contenido

    init(hacia: CGSize, centro: CGPoint, largo: CGFloat, @ViewBuilder contenido: () -> Contenido) {
        self.hacia = hacia
        self.centro = centro
        self.largo = largo
        self.contenido = contenido()
    }

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        contenido
            .overlay { LuzCruceta(hacia: hacia, centro: centro, largo: largo).mask { contenido } }
            .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: largo))
    }
}

/// El lado que baja se oscurece, y al que sube le da más la luz.
struct LuzCruceta: View {
    let hacia: CGSize
    let centro: CGPoint
    let largo: CGFloat

    var body: some View {
        GeometryReader { g in
            let cuanto = hypot(hacia.width, hacia.height)
            if cuanto > 0.01, g.size.width > 0, g.size.height > 0 {
                let dx = hacia.width / cuanto * largo
                let dy = hacia.height / cuanto * largo
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.15), location: 0), .init(color: .white.opacity(0), location: 0.45),
                    .init(color: .black.opacity(0), location: 0.45), .init(color: .black.opacity(0.3), location: 1),
                ], startPoint: UnitPoint(x: (centro.x - dx) / g.size.width, y: (centro.y - dy) / g.size.height),
                   endPoint: UnitPoint(x: (centro.x + dx) / g.size.width, y: (centro.y + dy) / g.size.height))
                    .opacity(min(1, cuanto))
            }
        }
    }
}

enum Inclinacion {
    /// Cuánto más pequeño se ve el lado que baja, y más grande el que sube
    private static let fondo: CGFloat = 0.09

    /// Visto de frente, lo que está más lejos se ve más pequeño: cada punto va al centro más su distancia dividida entre su profundidad.
    /// `altura`: 1 para la cara, y menos para lo que tiene debajo.
    static func proyeccion(_ hacia: CGSize, centro: CGPoint, largo: CGFloat, altura: CGFloat = 1) -> ProjectionTransform {
        var t = ProjectionTransform()
        guard largo > 0 else { return t }
        let ax = hacia.width * fondo * altura / largo
        let ay = hacia.height * fondo * altura / largo
        let w = 1 - ax * centro.x - ay * centro.y
        t.m11 = 1 + centro.x * ax
        t.m21 = centro.x * ay
        t.m31 = centro.x * w - centro.x
        t.m12 = centro.y * ax
        t.m22 = 1 + centro.y * ay
        t.m32 = centro.y * w - centro.y
        t.m13 = ax
        t.m23 = ay
        t.m33 = w
        return t
    }
}

/// Lo que hay debajo de la cruceta, o de la palanca, de una carcasa, que el dibujo no trae: lo de alrededor continuado hacia dentro, sin el filo ni la
/// sombra que tiene pintados, y una sombra nueva. Son imágenes pequeñas y suaves, que se ponen más grandes.
@MainActor
final class SueloCruceta {
    let superficie: UIImage
    let sombra: UIImage
    /// El color de la cruceta
    private let color: (r: Double, g: Double, b: Double)

    /// La mitad de lo que ocupa, en largos de sus brazos
    static let alcance: CGFloat = 1.3
    private static let lado = 104
    /// Lo que ocupan el filo y la sombra pintados
    private static let filo: Float = 0.08
    /// Uno para la palanca y otro para la cruceta, que pueden moverse a la vez
    private static var ultimos: [Bool: (imagen: UIImage, cruz: CruzCarcasa, suelo: SueloCruceta)] = [:]

    /// El color de la cruceta, más oscuro.
    func tono(_ k: Double) -> Color { Color(red: color.r / 255 * k, green: color.g / 255 * k, blue: color.b / 255 * k) }

    static func de(_ d: CrucetaDibujada) -> SueloCruceta? {
        let imagen = d.entera ?? d.imagen
        guard d.lienzo.width > 0, d.lienzo.height > 0, d.cruz.largo > 0 else { return nil }
        // En partes del dibujo, que no cambian al mover la cruceta
        let cruz = CruzCarcasa(x: (d.cruz.x - d.lienzo.minX) / d.lienzo.width, y: (d.cruz.y - d.lienzo.minY) / d.lienzo.height,
                               largo: d.cruz.largo / d.lienzo.width, ancho: d.cruz.ancho / d.lienzo.width, redonda: d.cruz.redonda)
        if let u = ultimos[cruz.redonda], u.imagen === imagen, abs(u.cruz.x - cruz.x) + abs(u.cruz.y - cruz.y) + abs(u.cruz.largo - cruz.largo) < 0.0001 { return u.suelo }
        guard let suelo = SueloCruceta(imagen, cruz) else { return nil }
        ultimos[cruz.redonda] = (imagen, cruz, suelo)
        return suelo
    }

    private init?(_ imagen: UIImage, _ cruz: CruzCarcasa) {
        guard let cg = imagen.cgImage else { return nil }
        let n = Self.lado
        let largo = cruz.largo * CGFloat(cg.width)
        let mitad: CGFloat = largo * Self.alcance
        let sitio = CGRect(x: cruz.x * CGFloat(cg.width) - mitad, y: cruz.y * CGFloat(cg.height) - mitad, width: mitad * 2, height: mitad * 2)
        guard var pixeles = Self.leer(cg, sitio) else { return nil }

        // A cuánto está cada punto del contorno de la pieza, en largos. Dentro es negativo
        let ancho = Float(cruz.ancho / cruz.largo)
        let dentro: Float = cruz.redonda ? 0.3 : ancho * 0.35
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
            let x: Float = abs(px) * alcance
            let y: Float = abs(py) * alcance
            lejos[i] = cruz.redonda ? hypot(x, y) - 1 : min(Self.aCaja(x, y, 1, ancho), Self.aCaja(x, y, ancho, 1))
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
        var negro = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            // Con el alfa ya multiplicado, como lo pide CGContext
            let a: Float = 1 - Self.suave(Self.filo / 2, Self.filo, lejos[i])
            for canal in 0..<3 { pixeles[i * 4 + canal] = UInt8(Float(pixeles[i * 4 + canal]) * a) }
            pixeles[i * 4 + 3] = UInt8(255 * a)
            let sombra: Float = 1 - Self.suave(-0.08, 0.1, lejos[i])
            negro[i * 4 + 3] = UInt8(255 * sombra)
        }
        guard let superficie = Self.imagen(pixeles), let sombra = Self.imagen(negro) else { return nil }
        self.superficie = superficie
        self.sombra = sombra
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

    private static func aCaja(_ x: Float, _ y: Float, _ medioAncho: Float, _ medioAlto: Float) -> Float {
        let dx = x - medioAncho
        let dy = y - medioAlto
        return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0)
    }

    private static func suave(_ desde: Float, _ hasta: Float, _ v: Float) -> Float {
        let t = min(1, max(0, (v - desde) / (hasta - desde)))
        return t * t * (3 - 2 * t)
    }
}
