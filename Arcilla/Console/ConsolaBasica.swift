import SwiftUI
import UIKit

/// De qué está hecha la consola básica (CaseMaterial en Android). El de plástico es el del propio dibujo.
enum MaterialCarcasa: String, CaseIterable, Identifiable {
    case plastic, glossy, clear, metal, leather

    static let clave = "materialConsola"
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .plastic: T("Plástico")
        case .glossy: T("Brillante")
        case .clear: T("Transparente")
        case .metal: T("Metal")
        case .leather: T("Cuero")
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

    /// El de la cruceta y los demás botones, si no es el de siempre
    fileprivate var mandos: UInt32? { self == .dark ? 0x4A4366 : nil }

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

/// De qué están hechos los botones de la consola básica (ButtonKind en Android). Ver `BotonesBase`.
enum TipoBotones: String, CaseIterable, Identifiable {
    case rubber, classic, concave, resin, metal, carbon, wood, brass

    static let clave = "tipoBotones"
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .rubber: T("Goma")
        case .classic: T("Brillante")
        case .concave: T("Cóncavo")
        case .resin: T("Resina")
        case .metal: T("Metal")
        case .carbon: T("Carbono")
        case .wood: T("Madera")
        case .brass: T("Latón")
        }
    }

    /// Final del nombre de la imagen con sus piezas
    fileprivate var archivo: String {
        switch self {
        case .rubber: "goma"
        case .classic: "clasico"
        case .concave: "concavo"
        case .resin: "resina"
        case .metal: "metal"
        case .carbon: "carbono"
        case .wood: "madera"
        case .brass: "laton"
        }
    }

    /// El color de los que no se tiñen
    var colorPropio: UInt32? {
        switch self {
        case .wood: 0x784628
        case .brass: 0xBE9646
        default: nil
        }
    }

    /// El de la cruceta y los que no tienen color en la paleta
    fileprivate var mandos: UInt32 { self == .metal ? 0xA6A8AE : 0x3E3E44 }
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
    var botones: TipoBotones = .rubber

    fileprivate var clave: String {
        "\(color.id)|\(paleta.rawValue)|\(material.rawValue)|\(dibujo.rawValue)|\(estilo.rawValue)|\(foto)|\(botones.rawValue)"
    }
}

/// La consola básica: una carcasa dibujada en gris, con el aspecto del icono, que se tiñe con los colores elegidos.
/// Su arte se prepara con arte/scripts/mkbasegb.py y mkbaseds.py, en el repositorio de Android (BaseConsole.kt es lo mismo allí). Los dibujos
/// vienen sin botones, que los pone `BotonesBase`.
@MainActor
enum ConsolaBasica {
    /// Brillo del plástico en los dibujos: es el que pasa a ser el color elegido
    private static let plastico: Float = 193
    private static let plasticoMascota: Float = 200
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

    /// La carcasa pintada. Con `soloBotones` se queda sin plástico, para los botones y los marcos que se han movido.
    static func carcasa(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa, soloBotones: Bool = false) -> UIImage? {
        let clave = "\(dibujo.clave)|\(soloBotones)|\(pintura.clave)" as NSString
        if let hecha = grandes.object(forKey: clave) { return hecha }
        guard let hecha = pintar(dibujo, pintura, ancho: Int(dibujo.ancho), soloBotones: soloBotones).map(dibujo.estirar) else { return nil }
        grandes.setObject(hecha, forKey: clave)
        return hecha
    }

    /// La carcasa pintada en pequeño, para las muestras. El ancho va en puntos.
    static func miniatura(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa, ancho: CGFloat) -> UIImage? {
        let pixeles = min(Int(ancho * UIScreen.main.scale), Int(dibujo.ancho))
        let clave = "\(dibujo.clave)|\(pixeles)|\(pintura.clave)" as NSString
        if let hecha = pequenas.object(forKey: clave) { return hecha }
        guard let pintada = pintar(dibujo, pintura, ancho: pixeles, soloBotones: false).map(dibujo.estirar) else { return nil }
        let hecha = NombreCarcasa.poner(en: pintada, dibujo)
        pequenas.setObject(hecha, forKey: clave)
        return hecha
    }

    /// El plástico liso, para donde el dibujo no llega.
    static func placa(tumbado: Bool, _ pintura: PinturaCarcasa) -> UIImage? {
        lisa(tumbado ? "base-horizontal" : "base-vertical", pintura)
    }

    /// El mismo dibujo sin sus botones ni sus pantallas, para cuando se mueve algo.
    static func fondo(_ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa) -> UIImage? {
        guard !dibujo.franjas.isEmpty else { return lisa(dibujo.archivo, pintura, mascara: dibujo.familia) }
        let clave = "fondo/\(dibujo.clave)|estirado|\(pintura.clave)" as NSString
        if let hecha = grandes.object(forKey: clave) { return hecha }
        guard let hecha = lisa(dibujo.archivo, pintura, mascara: dibujo.familia, guardar: false).map(dibujo.estirar) else { return nil }
        grandes.setObject(hecha, forKey: clave)
        return hecha
    }

    /// - mascara: la de la carcasa, por los tornillos y las luces, que no cambian de color
    private static func lisa(_ nombre: String, _ pintura: PinturaCarcasa, mascara: String? = nil, guardar: Bool = true) -> UIImage? {
        let clave = "fondo/\(nombre)|\(pintura.clave)" as NSString
        if let hecha = grandes.object(forKey: clave) { return hecha }
        guard let original = cargar(nombre, "Carcasas/fondo"),
              var lienzo = Pixeles(original, ancho: original.width, alto: original.height),
              let capa = crearCapa(ancho: lienzo.ancho, alto: lienzo.alto, pintura, densidad: densidad) else { return nil }
        let suya = mascara.flatMap { cargar($0, "Carcasas/base") }.flatMap { Pixeles($0, ancho: lienzo.ancho, alto: lienzo.alto) }
        lienzo.tenir(con: capa, mascara: suya, plastico: plastico, esFondo: true)
        guard let hecha = lienzo.imagen else { return nil }
        if guardar { grandes.setObject(hecha, forKey: clave) }
        return hecha
    }

    /// Una muestra del material y del dibujo con el color elegido: solo un trozo de la consola, para que se vean.
    static func muestra(_ pintura: PinturaCarcasa) -> UIImage? {
        let clave = "muestra|\(pintura.clave)" as NSString
        if let hecha = pequenas.object(forKey: clave) { return hecha }
        guard let hecha = crearCapa(ancho: 216, alto: 138, pintura, densidad: densidad, aumento: 2.4)?.imagen else { return nil }
        pequenas.setObject(hecha, forKey: clave)
        return hecha
    }

    /// Una cruceta y un botón de ese tipo, con los colores elegidos.
    static func muestraBotones(_ pintura: PinturaCarcasa) -> UIImage? {
        let clave = "botones|\(pintura.color.id)|\(pintura.paleta.rawValue)|\(pintura.botones.rawValue)" as NSString
        if let hecha = pequenas.object(forKey: clave) { return hecha }
        let teclas: [TeclaCarcasa: SitioTecla] = [.DPAD: SitioTecla(x: 72, y: 74, rx: 60, ry: 60), .A: SitioTecla(x: 184, y: 74, rx: 37, ry: 37)]
        guard var lienzo = Pixeles(vacio: 228, alto: 150) else { return nil }
        lienzo.dibujar { BotonesBase.poner(teclas, pintura, en: $0, alto: 150, escala: 1, conHuecos: false) }
        guard let hecha = lienzo.imagen else { return nil }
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
              var capa = Pixeles(liso: color.base, ancho: lienzo.ancho, alto: lienzo.alto) else { return nil }
        if let nombre = color.lamina, let mezcla = Laminas.imagen(nombre, tumbada: false), let cg = mezcla.cgImage {
            let sitio = Laminas.sitio(mezcla.size, en: CGSize(width: lienzo.ancho, height: lienzo.alto), aumento: 1)
            capa.dibujar { $0.draw(cg, in: sitio) }
        }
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
        if soloBotones { lienzo.quitarPlastico(mascara) }
        lienzo.dibujar { BotonesBase.poner(dibujo.teclas, pintura, en: $0, alto: CGFloat(alto), escala: k, conFormas: dibujo.conFormas) }
        return lienzo.imagen
    }

    /// El color, el dibujo o la foto que toma el plástico, con la textura del material y sin sus luces ni sombras.
    private static func crearCapa(ancho: Int, alto: Int, _ pintura: PinturaCarcasa, densidad: CGFloat, aumento: CGFloat = 1) -> Pixeles? {
        guard var capa = Pixeles(liso: pintura.color.base, ancho: ancho, alto: alto) else { return nil }
        let todo = CGRect(x: 0, y: 0, width: ancho, height: alto)
        let foto = FotoFondo.imagen(pintura.foto)
        if pintura.dibujo != .lisa || pintura.color.lamina != nil || foto != nil {
            let fondo = FondoConsola(color: pintura.color, dibujo: pintura.dibujo, aumento: aumento, foto: foto)
                .frame(width: CGFloat(ancho) / densidad, height: CGFloat(alto) / densidad)
            let pintor = ImageRenderer(content: fondo)
            pintor.scale = densidad
            if let cg = pintor.cgImage { capa.dibujar { $0.draw(cg, in: todo) } }
        }
        let tamano = todo.size
        if let nombre = pintura.material.textura,
           let textura = Laminas.imagen(nombre, tumbada: pintura.material != .glossy && Laminas.vaTumbada(tamano, aumento: aumento)), let cg = textura.cgImage {
            // Los reflejos del brillante se estiran a la consola entera
            let sitio = pintura.material == .glossy ? todo : Laminas.sitio(textura.size, en: tamano, aumento: aumento)
            capa.dibujar { ctx in
                ctx.setBlendMode(.overlay)
                ctx.draw(cg, in: sitio)
            }
        }
        return capa
    }

    /// Sin guardarla: solo hace falta mientras se pinta.
    fileprivate static func cargar(_ nombre: String, _ carpeta: String) -> CGImage? {
        guard let url = Arte.url(nombre, carpeta: carpeta) else { return nil }
        return UIImage(contentsOfFile: url.path)?.cgImage
    }
}

/// Los botones de la consola básica, que se dibuja sin ellos: cada tipo tiene sus piezas sueltas, en gris y sin nada escrito, y aquí se tiñen, se
/// ponen en el hueco que dejan en la carcasa y se les pone su letra.
/// Todo se prepara con arte/scripts/mkbasegb.py (y mkbaseds.py), en el repositorio de Android, donde están los mismos sitios. Allí es BaseButtons.
@MainActor
enum BotonesBase {
    /// Lo que ocupa el hueco de un botón, comparado con él
    static let sitio: CGFloat = 1.34
    /// Brillo de las piezas: es el que pasa a ser el color elegido
    private static let cara: Float = 160
    /// Desde aquí, un color pide las letras oscuras
    private static let claro: Double = 140
    /// El borde de las piezas es suave, y se sale un poco de su tamaño
    private static let borde: CGFloat = 4

    /// Dónde está cada pieza en su imagen, y su hueco en la de los huecos
    private struct Pieza {
        let centro: CGPoint
        let rx: CGFloat
        let ry: CGFloat
        let hueco: CGPoint
        /// Radio de su hueco en la imagen, si no es el suyo: la palanca usa el redondo, que es más pequeño
        var radioHueco: CGFloat?

        var huecoRx: CGFloat { radioHueco ?? rx }
        var huecoRy: CGFloat { radioHueco ?? ry }
    }

    private static let cruz = Pieza(centro: CGPoint(x: 140, y: 140), rx: 130, ry: 130, hueco: CGPoint(x: 190, y: 190))
    private static let redonda = Pieza(centro: CGPoint(x: 420, y: 140), rx: 120, ry: 120, hueco: CGPoint(x: 570, y: 190))
    private static let gatillo = Pieza(centro: CGPoint(x: 155, y: 380), rx: 144, ry: 80, hueco: CGPoint(x: 205, y: 510))
    private static let pastilla = Pieza(centro: CGPoint(x: 470, y: 380), rx: 144, ry: 63, hueco: CGPoint(x: 600, y: 510))
    private static let palanca = Pieza(centro: CGPoint(x: 710, y: 140), rx: 130, ry: 130, hueco: CGPoint(x: 570, y: 190), radioHueco: 120)

    /// El centro de cada letra en su imagen. Las oscuras están 200 más abajo
    private static let letras: [TeclaCarcasa: CGPoint] = [
        .A: CGPoint(x: 80, y: 100), .B: CGPoint(x: 240, y: 100), .L: CGPoint(x: 400, y: 100), .R: CGPoint(x: 560, y: 100),
        .SELECT: CGPoint(x: 790, y: 100), .START: CGPoint(x: 1070, y: 100),
        .X: CGPoint(x: 80, y: 500), .Y: CGPoint(x: 240, y: 500), .HOME: CGPoint(x: 790, y: 500),
    ]

    /// Lo que la PSP tiene en vez de las letras
    private static let formas: [TeclaCarcasa: CGPoint] = [
        .X: CGPoint(x: 1300, y: 500), .A: CGPoint(x: 1460, y: 500), .B: CGPoint(x: 1620, y: 500), .Y: CGPoint(x: 1780, y: 500),
    ]

    /// Lo mismo, para los dibujos de los botones de la app
    private static let simbolos: [BotonesCarcasa.Pieza: CGPoint] = [
        .SPEED: CGPoint(x: 1300, y: 100), .MUTE: CGPoint(x: 1460, y: 100), .MENU: CGPoint(x: 1620, y: 100),
        .SWAP: CGPoint(x: 1000, y: 500), .ZL: CGPoint(x: 400, y: 500), .ZR: CGPoint(x: 560, y: 500),
    ]

    private static var hojas: [String: CGImage] = [:]
    /// Los botones de la app ya hechos
    private static var deApp: [String: UIImage] = [:]

    private static func hoja(_ nombre: String) -> CGImage? {
        if let abierta = hojas[nombre] { return abierta }
        guard let nueva = ConsolaBasica.cargar("botones-\(nombre)", "Carcasas/base") else { return nil }
        // Las de siempre y la del último tipo
        if hojas.count > 3 { hojas = hojas.filter { $0.key == "huecos" || $0.key == "letras" } }
        hojas[nombre] = nueva
        return nueva
    }

    private static func pieza(de tecla: TeclaCarcasa) -> Pieza {
        switch tecla {
        case .DPAD: cruz
        case .SELECT, .START, .HOME: pastilla
        case .L, .R: gatillo
        case .STICK: palanca
        default: redonda
        }
    }

    private static func color(de tecla: TeclaCarcasa, _ pintura: PinturaCarcasa) -> UInt32 {
        if let propio = pintura.botones.colorPropio { return propio }
        let caras = pintura.paleta.caras(pintura.color)
        switch tecla {
        case .X: return caras[0]
        case .Y: return caras[1]
        case .A: return caras[2]
        case .B: return caras[3]
        default: return pintura.paleta.mandos ?? pintura.botones.mandos
        }
    }

    /// - alto: el del lienzo, que cuenta desde abajo
    /// - conHuecos: con el hueco que dejan en la carcasa
    /// - conFormas: con las de la PSP en vez de las letras
    static func poner(_ teclas: [TeclaCarcasa: SitioTecla], _ pintura: PinturaCarcasa, en ctx: CGContext, alto: CGFloat, escala: CGFloat,
                      conHuecos: Bool = true, conFormas: Bool = false) {
        guard let piezas = hoja(pintura.botones.archivo), let huecos = hoja("huecos"), let escritas = hoja("letras") else { return }
        for (tecla, lugar) in teclas {
            let p = pieza(de: tecla)
            let tinte = color(de: tecla, pintura)
            let kx: CGFloat = lugar.rx / p.rx * escala
            let ky: CGFloat = lugar.ry / p.ry * escala
            let x: CGFloat = lugar.x * escala
            let y: CGFloat = alto - lugar.y * escala

            func pegar(_ imagen: CGImage, _ w: CGFloat, _ h: CGFloat) {
                ctx.draw(imagen, in: CGRect(x: x - w, y: y - h, width: w * 2, height: h * 2))
            }
            func recorte(_ imagen: CGImage, _ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGImage? {
                imagen.cropping(to: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
            }

            if conHuecos {
                let aire: CGFloat = min(p.huecoRx, p.huecoRy) * (sitio - 1)
                let rx: CGFloat = (p.huecoRx + aire).rounded()
                let ry: CGFloat = (p.huecoRy + aire).rounded()
                let ancho: CGFloat = rx * lugar.rx / p.huecoRx * escala
                let alto: CGFloat = ry * lugar.ry / p.huecoRy * escala
                if let hueco = recorte(huecos, p.hueco, rx, ry) { pegar(hueco, ancho, alto) }
            }

            let rx: CGFloat = p.rx + borde
            let ry: CGFloat = p.ry + borde
            if let suelta = recorte(piezas, p.centro, rx, ry), let lista = tenida(suelta, pintura.botones.colorPropio == nil ? tinte : nil) {
                pegar(lista, rx * kx, ry * ky)
            }

            if let letra = (conFormas ? formas[tecla] : nil) ?? letras[tecla] {
                let c = CGPoint(x: letra.x, y: brillo(tinte) > claro ? letra.y + 200 : letra.y)
                let larga = tecla == .SELECT || tecla == .START || tecla == .HOME
                let mitad: CGFloat = larga ? 135 : 75
                if let escrita = recorte(escritas, c, mitad, 70) { pegar(escrita, mitad * kx, 70 * kx) }
            }
        }
    }

    private static let movidas: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 40
        return cache
    }()

    /// Un botón con su hueco y nada más alrededor, para los que se han movido. Mide lo que él más `sitio` por cada lado.
    static func suelta(_ tecla: TeclaCarcasa, _ dibujo: DibujoCarcasa, _ pintura: PinturaCarcasa) -> UIImage? {
        guard let lugar = dibujo.teclas[tecla] else { return nil }
        let clave = "\(dibujo.archivo)|\(tecla.rawValue)|\(pintura.color.id)|\(pintura.paleta.rawValue)|\(pintura.botones.rawValue)" as NSString
        if let hecha = movidas.object(forKey: clave) { return hecha }
        let aire: CGFloat = min(lugar.rx, lugar.ry) * (sitio - 1)
        let ancho: CGFloat = (lugar.rx + aire) * 2
        let alto: CGFloat = (lugar.ry + aire) * 2
        // Al doble, para que no pierda detalle si se agranda
        guard var lienzo = Pixeles(vacio: Int((ancho * 2).rounded()), alto: Int((alto * 2).rounded())) else { return nil }
        let centrada = [tecla: SitioTecla(x: ancho / 2, y: alto / 2, rx: lugar.rx, ry: lugar.ry)]
        lienzo.dibujar { poner(centrada, pintura, en: $0, alto: alto * 2, escala: 2, conFormas: dibujo.conFormas) }
        guard let hecha = lienzo.imagen else { return nil }
        movidas.setObject(hecha, forKey: clave)
        return hecha
    }

    /// Lo largos que son ZL y ZR, comparados con su alto (WIDE_ASPECT en Android)
    private static let largo: CGFloat = 2.35

    /// Un botón de la app (acelerar, sonido, menú, ZL…), hecho de las mismas piezas que los de la consola. El C-Stick no lleva símbolo.
    static func deApp(_ boton: BotonesCarcasa.Pieza, _ pintura: PinturaCarcasa) -> UIImage? {
        let tinte: UInt32 = pintura.botones.colorPropio ?? pintura.paleta.mandos ?? pintura.botones.mandos
        let clave = "\(boton.rawValue)|\(pintura.botones.rawValue)|\(tinte)"
        if let hecho = deApp[clave] { return hecho }
        let esLargo = boton == .ZL || boton == .ZR
        let p = boton == .PLAIN ? palanca : esLargo ? gatillo : redonda
        let lado: CGFloat = (redonda.ry + borde) * 2
        let ancho: CGFloat = esLargo ? (lado * largo).rounded() : lado
        let rx: CGFloat = p.rx + borde
        let ry: CGFloat = p.ry + borde
        guard let piezas = hoja(pintura.botones.archivo), let escritas = hoja("letras"),
              let suelta = piezas.cropping(to: CGRect(x: p.centro.x - rx, y: p.centro.y - ry, width: rx * 2, height: ry * 2)),
              let lista = tenida(suelta, pintura.botones.colorPropio == nil ? tinte : nil),
              var lienzo = Pixeles(vacio: Int(ancho), alto: Int(lado)) else { return nil }
        var escrito: CGImage?
        if let simbolo = simbolos[boton] {
            let y: CGFloat = brillo(tinte) > claro ? simbolo.y + 200 : simbolo.y
            escrito = escritas.cropping(to: CGRect(x: simbolo.x - 75, y: y - 70, width: 150, height: 140))
        }
        // Las letras de los largos son para piezas que no son tan altas
        let aumento: CGFloat = esLargo ? lado / 2 / ry : 1
        lienzo.dibujar { ctx in
            ctx.draw(lista, in: CGRect(x: 0, y: 0, width: ancho, height: lado))
            if let escrito {
                ctx.draw(escrito, in: CGRect(x: ancho / 2 - 75 * aumento, y: lado / 2 - 70 * aumento, width: 150 * aumento, height: 140 * aumento))
            }
        }
        guard let hecho = lienzo.imagen else { return nil }
        if deApp.count > 30 { deApp.removeAll() }
        deApp[clave] = hecho
        return hecho
    }

    /// Los huecos de esos botones. Ocupan lo que `DibujoBotonCarcasa` les deja: a cada lado sobra 0,085 de su alto.
    static let huecoDeApp: UIImage? = recorteHueco(redonda, ancho: 1 / 0.83)
    /// - ancho: el hueco mide 292 por 138, como el de las demás carcasas
    static let huecoLargoDeApp: UIImage? = recorteHueco(gatillo, ancho: 292 / (292 - 138 * 0.17))

    private static func recorteHueco(_ p: Pieza, ancho: CGFloat) -> UIImage? {
        let rx: CGFloat = ((p.rx + borde) * ancho).rounded()
        let ry: CGFloat = ((p.ry + borde) / 0.83).rounded()
        let sitio = CGRect(x: p.hueco.x - rx, y: p.hueco.y - ry, width: rx * 2, height: ry * 2)
        return hoja("huecos")?.cropping(to: sitio).map { UIImage(cgImage: $0) }
    }

    private static func brillo(_ color: UInt32) -> Double {
        Double(color >> 16 & 0xFF) * 0.30 + Double(color >> 8 & 0xFF) * 0.59 + Double(color & 0xFF) * 0.11
    }

    private static func tenida(_ suelta: CGImage, _ color: UInt32?) -> CGImage? {
        guard let color else { return suelta }
        guard var lienzo = Pixeles(suelta, ancho: suelta.width, alto: suelta.height) else { return nil }
        lienzo.tenirPieza(color, gris: cara)
        return lienzo.imagen?.cgImage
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

    init?(vacio ancho: Int, alto: Int) {
        self.ancho = ancho
        self.alto = alto
        datos = [UInt8](repeating: 0, count: ancho * alto * 4)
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
    /// - esFondo: no tiene pantallas ni botones, y de la máscara solo cuentan los tornillos (en el verde)
    mutating func tenir(con capa: Pixeles, mascara: Pixeles?, plastico: Float, esFondo: Bool = false) {
        let total = ancho * alto * 4
        datos.withUnsafeMutableBufferPointer { memoria in
            let d = memoria
            capa.datos.withUnsafeBufferPointer { c in
                func recorrer(_ m: UnsafeBufferPointer<UInt8>?) {
                    for i in stride(from: 0, to: total, by: 4) {
                        let cuanto: Float = m.map { esFondo ? 1 - Float($0[i + 1]) / 255 : Float($0[i]) / 255 } ?? 1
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

    /// Una pieza suelta, que es gris: solo hay 256 resultados.
    mutating func tenirPieza(_ color: UInt32, gris: Float) {
        let nuevo: [Float] = [Float(color >> 16 & 0xFF), Float(color >> 8 & 0xFF), Float(color & 0xFF)]
        let tonos: [[Float]] = nuevo.map { canal in (0..<256).map { Self.canal(0, canal, sombra: Float($0) / gris, brillo: 1.15, cuanto: 1) } }
        for i in stride(from: 0, to: datos.count, by: 4) where datos[i + 3] > 0 {
            let opaco: Float = Float(datos[i + 3]) / 255
            let tono = min(255, Int(Float(datos[i + 1]) / opaco + 0.5))
            for c in 0..<3 { datos[i + c] = Self.aByte(tonos[c][tono] * opaco) }
        }
    }

    /// Deja solo los marcos de las pantallas.
    mutating func quitarPlastico(_ mascara: Pixeles) {
        for i in stride(from: 0, to: datos.count, by: 4) {
            let queda = Float(255 - mascara.datos[i]) / 255
            if queda == 1 { continue }
            for c in 0..<4 { datos[i + c] = Self.aByte(Float(datos[i + c]) * queda) }
        }
    }
}
