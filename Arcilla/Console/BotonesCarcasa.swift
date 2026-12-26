import SwiftUI

/// Los botones que una consola de verdad no tiene (acelerar, sonido, menú, ZL…), dibujados a juego con cada carcasa (CaseButtons en Android).
/// Cada carcasa trae varios estilos para elegir.
///
/// Los dibujos salen de arte/scripts/mkbotones.py de emesoto: una hoja por carcasa, con una fila por estilo.
struct BotonesCarcasa: Equatable {
    /// `PLAIN` no lleva símbolo: es para el C-Stick
    enum Pieza: String { case SPEED, SWAP, MUTE, MENU, PLAIN, ZL, ZR }

    /// `encendido`: algo en uso, como acelerar. `tachado`: algo quitado, como el sonido
    enum Estado { case normal, encendido, tachado }

    let tema: String
    /// Empieza en 1
    let estilo: Int
    /// En la consola básica, los de la app son de lo mismo: los hace `BotonesBase`
    var basica: PinturaCarcasa?

    /// Los oscuros de siempre, iguales en todas las carcasas
    static let sencillos = 0

    private struct Hoja: Decodable {
        let styles: Int
        let side: Int
        let keys: [String]
    }

    private struct Hojas: Decodable {
        let gap: Int
        let wide: [Int]
        let frame: Int
        let cases: [String: Hoja]
    }

    private static let hojas: Hojas? = {
        guard let url = Bundle.main.url(forResource: "botones", withExtension: "json", subdirectory: "Botones"),
              let datos = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Hojas.self, from: datos)
    }()

    private static let cache = NSCache<NSString, UIImage>()

    /// Las carcasas que traen botones
    static var temas: [String] { hojas.map { Array($0.cases.keys) } ?? [] }

    /// La hoja de una carcasa: es lo que las demás funciones llaman tema. La Clásica solo es turquesa en 3DS; en las otras consolas
    /// es gris o negra, y tiene otra.
    static func hoja(_ carcasa: String, _ consola: Consola) -> String {
        carcasa == "clasica" && consola != .tres ? "clasicagris" : carcasa
    }

    /// Lo que se puede elegir en una carcasa. Vacío si no trae botones.
    static func opciones(_ tema: String) -> [Int] {
        guard let hoja = hojas?.cases[tema] else { return [] }
        return Array(1...hoja.styles) + [sencillos]
    }

    static func nombre(_ opcion: Int) -> String {
        switch opcion {
        case sencillos: "Sencillos"
        case 1: "A juego"
        case 2: "Temáticos"
        case 3: "Estilo 3"
        default: "Estilo 4"
        }
    }

    // MARK: Lo elegido

    /// Sin puntos: @AppStorage no se entera de los cambios en las claves que los llevan
    static func clave(_ tema: String) -> String { "botonesCarcasa_\(tema)" }

    /// Cambia cada vez que se elige otro, para que lo que se está viendo se dibuje de nuevo
    static let claveCambios = "botonesCarcasaCambios"

    static func elegir(_ opcion: Int, _ tema: String) {
        let ajustes = UserDefaults.standard
        ajustes.set(opcion, forKey: clave(tema))
        ajustes.set(ajustes.integer(forKey: claveCambios) + 1, forKey: claveCambios)
    }

    static func elegido(_ tema: String) -> Int {
        let guardado = UserDefaults.standard.object(forKey: clave(tema)) as? Int ?? 1
        return opciones(tema).contains(guardado) ? guardado : 1
    }

    /// nil si la carcasa no trae botones o si se prefieren los sencillos
    static func de(_ tema: String, opcion: Int? = nil) -> BotonesCarcasa? {
        let estilo: Int = opcion ?? elegido(tema)
        guard estilo != sencillos, opciones(tema).contains(estilo) else { return nil }
        return BotonesCarcasa(tema: tema, estilo: estilo)
    }

    // MARK: Dibujos

    @MainActor
    func imagen(_ pieza: Pieza) -> UIImage? {
        if let basica { return BotonesBase.deApp(pieza, basica) }
        let clave = "\(tema)/\(estilo)/\(pieza.rawValue)" as NSString
        if let hecha = Self.cache.object(forKey: clave) { return hecha }
        guard let hojas = Self.hojas, let hoja = hojas.cases[tema], let sitio = Self.sitio(pieza, hoja, hojas, fila: estilo - 1),
              let entera = Arte.imagen(tema, carpeta: "Botones")?.cgImage, let trozo = entera.cropping(to: sitio) else { return nil }
        let imagen = UIImage(cgImage: trozo)
        Self.cache.setObject(imagen, forKey: clave)
        return imagen
    }

    static func marco(_ cual: MarcoBoton) -> UIImage? {
        let clave = "marco/\(cual.rawValue)" as NSString
        if let hecha = cache.object(forKey: clave) { return hecha }
        guard let hojas, hojas.wide.count == 2, let entera = Arte.imagen("marco", carpeta: "Botones")?.cgImage else { return nil }
        let paso: Int = hojas.frame + hojas.gap
        let largas: Int = MarcoBoton.huecoLargo.rawValue
        let i: Int = cual.rawValue
        let sitio: CGRect
        if i < largas {
            sitio = CGRect(x: i * paso, y: 0, width: hojas.frame, height: hojas.frame)
        } else {
            let x: Int = largas * paso + (i - largas) * (hojas.wide[0] + hojas.gap)
            sitio = CGRect(x: x, y: 0, width: hojas.wide[0], height: hojas.wide[1])
        }
        guard let trozo = entera.cropping(to: sitio) else { return nil }
        let imagen = UIImage(cgImage: trozo)
        cache.setObject(imagen, forKey: clave)
        return imagen
    }

    private static func sitio(_ pieza: Pieza, _ hoja: Hoja, _ hojas: Hojas, fila: Int) -> CGRect? {
        guard let i = hoja.keys.firstIndex(of: pieza.rawValue), hojas.wide.count == 2 else { return nil }
        let paso: Int = hoja.side + hojas.gap
        let y: Int = fila * paso
        guard pieza == .ZL || pieza == .ZR else { return CGRect(x: i * paso, y: y, width: hoja.side, height: hoja.side) }
        let redondos: Int = hoja.keys.filter { $0 != "ZL" && $0 != "ZR" }.count
        let x: Int = redondos * paso + (i - redondos) * (hojas.wide[0] + hojas.gap)
        return CGRect(x: x, y: y, width: hojas.wide[0], height: hojas.wide[1])
    }
}

private struct ClaveBotonesCarcasa: EnvironmentKey {
    static let defaultValue: BotonesCarcasa? = nil
}

extension EnvironmentValues {
    /// nil sin carcasa, o si se han elegido los sencillos
    var botonesCarcasa: BotonesCarcasa? {
        get { self[ClaveBotonesCarcasa.self] }
        set { self[ClaveBotonesCarcasa.self] = newValue }
    }
}

/// Lo que es igual en todas las carcasas: el hueco de cada botón y lo que se ve en él. Su sitio en la hoja es su orden.
enum MarcoBoton: Int {
    /// `sombra`: la que le cae encima al hundirse. `luz`: el hueco de algo encendido. `plato`: el del C-Stick
    case hueco, sombra, luz, plato, huecoLargo, sombraLarga

    var imagen: UIImage? { BotonesCarcasa.marco(self) }
}

/// Uno de esos botones en su hueco, que se hunde al pulsarlo. Encendido se queda a medio hundir y con luz, y tachado lleva una raya roja.
struct DibujoBotonCarcasa: View {
    let imagen: UIImage
    var largo = false
    var estado: BotonesCarcasa.Estado = .normal
    var pulsado = false
    @Environment(\.botonHundido) private var hundido
    @Environment(\.botonesCarcasa) private var botones

    /// De 0 a 1
    private var hondo: CGFloat { pulsado || hundido ? 1 : estado == .encendido ? 0.6 : 0 }

    var body: some View {
        GeometryReader { g in
            // El marco sobresale un poco: dentro de su sitio, el botón se vería demasiado pequeño
            let fuera: CGFloat = g.size.height * 0.08
            let ancho: CGFloat = g.size.width + fuera * 2
            let alto: CGFloat = g.size.height + fuera * 2
            let hueco: CGFloat = alto * 0.085
            let hundirse: CGFloat = alto * 0.04 * hondo
            let margen: CGFloat = hueco + hundirse
            ZStack {
                if botones?.basica != nil, let suyo = largo ? BotonesBase.huecoLargoDeApp : BotonesBase.huecoDeApp {
                    Image(uiImage: suyo).resizable().interpolation(.high)
                } else {
                    pieza(largo ? .huecoLargo : .hueco)
                }
                ZStack {
                    Image(uiImage: imagen).resizable().interpolation(.high)
                        .brightness(estado == .tachado ? -0.16 : 0)
                    if estado == .tachado {
                        raya(Tinta.ink, alto * 0.13, alto)
                        raya(Color(hex: 0xFF5A4D), alto * 0.075, alto)
                    }
                }
                .frame(width: ancho - margen * 2, height: alto - margen * 2)
                .offset(y: alto * 0.012 * hondo)
                pieza(largo ? .sombraLarga : .sombra).opacity(Double(hondo))
                if estado == .encendido { pieza(.luz) }
            }
            .frame(width: ancho, height: alto)
            .offset(x: -fuera, y: -fuera)
        }
        // Baja de golpe y vuelve más despacio
        .animation(.easeOut(duration: hondo > 0 ? 0.045 : 0.13), value: hondo)
    }

    @ViewBuilder private func pieza(_ cual: MarcoBoton) -> some View {
        if let dibujo = cual.imagen { Image(uiImage: dibujo).resizable().interpolation(.high) }
    }

    private func raya(_ color: Color, _ grosor: CGFloat, _ alto: CGFloat) -> some View {
        Capsule().fill(color)
            .frame(width: alto * 0.56 + grosor, height: grosor)
            .rotationEffect(.degrees(-45))
    }
}

/// Para los que son un `Button`: le dice a su dibujo cuándo está pulsado.
struct EstiloQueSeHunde: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.botonHundido, configuration.isPressed)
    }
}

/// Lo que hacen los sencillos, que no tienen hueco en el que hundirse.
struct AtenuarAlPulsar: ViewModifier {
    @Environment(\.botonHundido) private var hundido

    func body(content: Content) -> some View { content.opacity(hundido ? 0.7 : 1) }
}

private struct ClaveBotonHundido: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var botonHundido: Bool {
        get { self[ClaveBotonHundido.self] }
        set { self[ClaveBotonHundido.self] = newValue }
    }
}
