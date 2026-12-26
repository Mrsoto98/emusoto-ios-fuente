import SwiftUI

// Una cruceta es una sola pieza sobre un eje: al pulsar un lado, ese lado baja y se aleja, y el contrario sube (DpadTilt.kt en Android).

/// La cruceta o la palanca de una carcasa. Todo en puntos de su zona de toque.
struct CrucetaDibujada {
    let imagen: UIImage
    /// El dibujo entero
    let lienzo: CGRect
    let cruz: CruzCarcasa
    /// De dónde sacar lo que hay alrededor de la palanca, si en `imagen` están solo los botones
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

/// La cruceta de una carcasa, encima de la que está dibujada: se mueve la misma pieza que está pintada, con su borde y su luz, por dentro del contorno
/// que ya tiene. Lo de alrededor se queda como está, y donde la pieza se mete se ve su hueco.
/// En Android es DpadPainter: los números tienen que ser los mismos en las dos.
struct CrucetaInclinada: View, Animatable {
    let d: CrucetaDibujada
    /// De -1 a 1 en cada sentido
    var hacia: CGSize

    /// Lo que se deja fuera, que es el filo de la carcasa, en largos
    private static let filo: CGFloat = 0.03
    /// La luz que hay en el hueco
    private static let hueco: Double = 0.25
    /// Lo que ocupa la sombra de alrededor, en largos
    private static let alcance: CGFloat = 1.3

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        let cuanto: CGFloat = hypot(hacia.width, hacia.height)
        // Lo de debajo es más grande que la zona de toque: en un overlay no la agranda ni la mueve
        Color.clear.overlay(alignment: .topLeading) {
            if cuanto > 0.01 {
                let largo = d.cruz.largo
                let centro = CGPoint(x: d.cruz.x, y: d.cruz.y)
                let lado: CGFloat = largo * Self.alcance * 2
                let dentro = FormaCruz(cruz: d.cruz, margen: largo * Self.filo)
                ZStack(alignment: .topLeading) {
                    // El lado que sube está más lejos de la carcasa, y su sombra sale más
                    sombra(desde: 0.13, hasta: -0.02, lado: lado)
                        .mask { Desvanecido(hacia: hacia, centro: CGPoint(x: lado / 2, y: lado / 2), largo: largo, de: -0.72, a: 0.39, valores: (0.45, 0)) }
                        .offset(x: centro.x - lado / 2 - hacia.width * largo * 0.035, y: centro.y - lado / 2 - hacia.height * largo * 0.035 + largo * 0.02)
                    // Donde la pieza se mete, su borde va con ella
                    dibujo.colorMultiply(Color(white: Self.hueco))
                        .clipShape(FormaCruz(cruz: d.cruz))
                        .mask { Desvanecido(hacia: hacia, centro: centro, largo: largo, de: 0, a: 0.62, valores: (0, 1)) }
                    dibujo.colorMultiply(Color(white: Self.hueco))
                        .clipShape(dentro)
                    dibujo
                        // El borde de la carcasa le quita la luz al lado que está más bajo
                        .overlay(alignment: .topLeading) {
                            sombra(desde: -0.12, hasta: 0, lado: lado)
                                .mask { Desvanecido(hacia: hacia, centro: CGPoint(x: lado / 2, y: lado / 2), largo: largo, de: 0, a: 1, valores: (0, 0.42)) }
                                .offset(x: centro.x - lado / 2, y: centro.y - lado / 2)
                        }
                        .overlay { LuzCruceta(hacia: hacia, centro: centro, largo: largo) }
                        .clipShape(dentro)
                        .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: largo))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var dibujo: some View {
        Color.clear.overlay(alignment: .topLeading) {
            Image(uiImage: d.imagen).resizable()
                .frame(width: d.lienzo.width, height: d.lienzo.height)
                .offset(x: d.lienzo.minX, y: d.lienzo.minY)
        }
    }

    @ViewBuilder
    private func sombra(desde: Float, hasta: Float, lado: CGFloat) -> some View {
        let ancho = Float(d.cruz.ancho / max(d.cruz.largo, 1))
        if let hecha = SombraSuave.de("cruz|\(Int(ancho * 200))", alcance: Float(Self.alcance), desde: desde, hasta: hasta,
                                      distancia: { SombraSuave.aCruz($0, $1, ancho) }) {
            Image(uiImage: hecha).resizable().frame(width: lado, height: lado)
        }
    }
}

/// Negro que va de una opacidad a otra, del lado que sube (-1) al que baja (1).
private struct Desvanecido: View {
    let hacia: CGSize
    let centro: CGPoint
    let largo: CGFloat
    let de: CGFloat
    let a: CGFloat
    let valores: (Double, Double)

    var body: some View {
        GeometryReader { g in
            let cuanto: CGFloat = hypot(hacia.width, hacia.height)
            if cuanto > 0.01, g.size.width > 0, g.size.height > 0 {
                let dx: CGFloat = hacia.width / cuanto * largo
                let dy: CGFloat = hacia.height / cuanto * largo
                let fuerza = Double(min(1, cuanto))
                LinearGradient(colors: [.black.opacity(valores.0 * fuerza), .black.opacity(valores.1 * fuerza)],
                               startPoint: UnitPoint(x: (centro.x + dx * de) / g.size.width, y: (centro.y + dy * de) / g.size.height),
                               endPoint: UnitPoint(x: (centro.x + dx * a) / g.size.width, y: (centro.y + dy * a) / g.size.height))
            }
        }
    }
}

/// Sombras difuminadas a partir de la distancia a un contorno. Son suaves, así que se hacen pequeñas y se ponen más grandes (softShadow en Android).
@MainActor
enum SombraSuave {
    private static let hechas = NSCache<NSString, UIImage>()

    /// - alcance: la mitad de su ancho, en las unidades de `distancia`, que es negativa por dentro
    /// - proporcion: ancho entre alto
    static func de(_ nombre: String, alcance: Float, desde: Float, hasta: Float, proporcion: Float = 1, distancia: (Float, Float) -> Float) -> UIImage? {
        let clave = "\(nombre)|\(desde)|\(hasta)" as NSString
        if let hecha = hechas.object(forKey: clave) { return hecha }
        let ancho = 256
        let alto = max(8, Int(Float(ancho) / proporcion))
        var pixeles = [UInt8](repeating: 0, count: ancho * alto * 4)
        for i in 0..<(ancho * alto) {
            // Paso a paso y con sus tipos: a las expresiones largas Xcode se rinde y no compila
            let px: Float = (Float(i % ancho) + 0.5) / Float(ancho) * 2 - 1
            let py: Float = (Float(i / ancho) + 0.5) / Float(alto) * 2 - 1
            let lejos: Float = distancia(px * alcance, py * alcance / proporcion)
            let t: Float = min(1, max(0, (lejos - desde) / (hasta - desde)))
            let suave: Float = t * t * (3 - 2 * t)
            pixeles[i * 4 + 3] = UInt8(255 * suave)
        }
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let imagen = pixeles.withUnsafeMutableBytes { b -> UIImage? in
            CGContext(data: b.baseAddress, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)?.makeImage().map { UIImage(cgImage: $0) }
        }
        guard let imagen else { return nil }
        hechas.setObject(imagen, forKey: clave)
        return imagen
    }

    /// Hasta el contorno de una cruz de brazos de largo 1
    static func aCruz(_ x: Float, _ y: Float, _ ancho: Float) -> Float {
        // Con las mismas esquinas redondas que FormaCruz
        let esquina: Float = ancho * 0.3
        return min(aCaja(abs(x), abs(y), 1 - esquina, ancho - esquina), aCaja(abs(x), abs(y), ancho - esquina, 1 - esquina)) - esquina
    }

    private static func aCaja(_ x: Float, _ y: Float, _ medioAncho: Float, _ medioAlto: Float) -> Float {
        let dx: Float = x - medioAncho
        let dy: Float = y - medioAlto
        return hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0)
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
                let dx = hacia.width / cuanto * largo * 1.05
                let dy = hacia.height / cuanto * largo * 1.05
                LinearGradient(stops: [
                    .init(color: .white.opacity(0.07), location: 0), .init(color: .white.opacity(0), location: 0.45),
                    .init(color: .black.opacity(0), location: 0.45), .init(color: .black.opacity(0.22), location: 1),
                ], startPoint: UnitPoint(x: (centro.x - dx) / g.size.width, y: (centro.y - dy) / g.size.height),
                   endPoint: UnitPoint(x: (centro.x + dx) / g.size.width, y: (centro.y + dy) / g.size.height))
                    .opacity(min(1, cuanto))
            }
        }
    }
}

enum Inclinacion {
    /// Cuánto más pequeño se ve el lado que baja, y más grande el que sube
    static let fondo: CGFloat = 0.042
    /// Cuánto más pequeña se ve entera, porque el dedo la empuja toda
    static let hundida: CGFloat = 0.02

    /// Visto de frente, lo que está más lejos se ve más pequeño: cada punto va al centro más su distancia dividida entre su profundidad.
    static func proyeccion(_ hacia: CGSize, centro: CGPoint, largo: CGFloat, fondo: CGFloat = Inclinacion.fondo, hundida: CGFloat = Inclinacion.hundida) -> ProjectionTransform {
        var t = ProjectionTransform()
        guard largo > 0 else { return t }
        let ax: CGFloat = hacia.width * fondo / largo
        let ay: CGFloat = hacia.height * fondo / largo
        let w: CGFloat = 1 - ax * centro.x - ay * centro.y
        let escala: CGFloat = 1 - hundida * min(1, hypot(hacia.width, hacia.height))
        // Al encogerse, el centro se queda en su sitio
        let x: CGFloat = centro.x * (1 - escala)
        let y: CGFloat = centro.y * (1 - escala)
        t.m11 = escala * (1 + centro.x * ax) + x * ax
        t.m21 = escala * centro.x * ay + x * ay
        t.m31 = escala * (centro.x * w - centro.x) + x * w
        t.m12 = escala * centro.y * ax + y * ax
        t.m22 = escala * (1 + centro.y * ay) + y * ay
        t.m32 = escala * (centro.y * w - centro.y) + y * w
        t.m13 = ax
        t.m23 = ay
        t.m33 = w
        return t
    }
}
