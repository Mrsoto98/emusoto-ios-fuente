import CoreGraphics
import Foundation

/// Las consolas que abre emusoto. Cada una guarda aparte su carcasa, sus modos de pantalla y sus botones.
enum Consola: String, CaseIterable, Identifiable {
    case psp = "psp"
    case tres = "3ds"
    case ds = "nds"
    case gba = "gba"
    /// Game Boy y Game Boy Color (mismo motor, misma carcasa)
    case gb = "gb"

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .psp: "PSP"
        case .tres: "3DS"
        case .ds: "DS"
        case .gba: "GBA"
        case .gb: "GB / GBC"
        }
    }

    var extensiones: Set<String> {
        switch self {
        case .psp: ["iso", "cso", "chd", "pbp"]
        case .tres: ["3ds", "cci", "cxi", "3dsx"]
        case .ds: ["nds"]
        case .gba: ["gba"]
        case .gb: ["gb", "gbc"]
        }
    }

    /// La consola de un archivo, por su extensión.
    static func de(_ url: URL) -> Consola? {
        let ext = url.pathExtension.lowercased()
        return allCases.first { $0.extensiones.contains(ext) }
    }

    static var todasLasExtensiones: Set<String> { allCases.reduce(into: Set<String>()) { $0.formUnion($1.extensiones) } }

    var nucleo: EmuConsola {
        switch self {
        case .psp: .psp
        case .tres: .tres
        case .ds: .ds
        case .gba, .gb: .gba
        }
    }

    var forma: FormaPantallas {
        switch self {
        case .psp: .psp
        case .tres: .tres
        case .ds: .ds
        case .gba: .gba
        case .gb: .gb
        }
    }

    // Claves de lo que se guarda por consola (las de la 3DS son las de siempre)
    var claveModoV: String { self == .tres ? "modo3dsV" : "modo\(rawValue)V" }
    var claveModoH: String { self == .tres ? "modo3dsH" : "modo\(rawValue)H" }
    var claveTema: String { self == .tres ? "tema3ds" : "tema\(rawValue)" }
    var claveTemaGuardado: String { self == .tres ? "temaGuardado3ds" : "temaGuardado\(rawValue)" }

    /// La consola con la que se empieza: la básica, para elegir los colores y después, si se quiere, una carcasa
    static let temaInicial = Carcasas.basica

    /// Antes se empezaba con la Clásica sin guardarlo. Quien ya usaba la app y no la había cambiado la conserva.
    static func conservarCarcasas() {
        let ajustes = UserDefaults.standard
        let clave = "empiezaConBasica"
        guard ajustes.object(forKey: clave) == nil else { return }
        ajustes.set(true, forKey: clave)
        guard ajustes.bool(forKey: "bienvenidaVista") else { return }
        for consola in allCases where consola != .psp && ajustes.object(forKey: consola.claveTema) == nil {
            ajustes.set("clasica", forKey: consola.claveTema)
        }
    }

    /// Quien tuviera una carcasa que ya no está en la app, o que ya no es de esa consola, pasa a la Clásica.
    static func cambiarCarcasasQuitadas() {
        let ajustes = UserDefaults.standard
        guard !Carcasas.temas.isEmpty else { return }
        for consola in allCases {
            for clave in [consola.claveTema, consola.claveTemaGuardado] {
                guard let tema = ajustes.string(forKey: clave) else { continue }
                // La consola de piezas ya no se puede elegir
                if tema.isEmpty, clave == consola.claveTema { ajustes.set(Carcasas.basica, forKey: clave) }
                guard !tema.isEmpty, tema != Carcasas.basica else { continue }
                if !Carcasas.hay(tema, consola: consola) { ajustes.set("clasica", forKey: clave) }
            }
        }
    }

    var claveCambiadas: String { "cambiadas\(rawValue)" }

    /// Color de la etiqueta de la consola (GameSystem en Android)
    var colorEtiqueta: UInt32 {
        switch self {
        case .psp: 0x5AA7E0
        case .tres: 0xEA7468
        case .ds: 0x35C4B4
        case .gba: 0x8B74D6
        case .gb: 0x85B650
        }
    }

    /// Para los títulos de la estantería (`fullName` en Android)
    var nombreCompleto: String {
        switch self {
        case .psp: "PSP"
        case .tres: "Nintendo 3DS"
        case .ds: "Nintendo DS"
        case .gba: "Game Boy Advance"
        case .gb: "Game Boy / Color"
        }
    }

    /// Nombre corto, para la etiqueta
    var etiqueta: String { self == .gb ? "GB" : nombre }

    var modoVertical: ModoPantallas { .iguales }
    var modoHorizontal: ModoPantallas { .grandeArriba }

    /// Prefijo de los marcos de la estantería (Resources/Marcos)
    var marco: String { rawValue }

    /// Familia de carcasa que se enseña en las miniaturas del editor.
    func familiaMuestra(tumbado: Bool) -> String {
        switch self {
        case .psp: tumbado ? "psph" : "pspv"
        case .tres: tumbado ? "3dsh" : "3dsv"
        case .ds: tumbado ? "ndshg" : "ndsvi"
        case .gba: tumbado ? "gbah" : "gbav"
        case .gb: tumbado ? "gbh" : "gbv"
        }
    }

    /// Familia de carcasa para un modo de pantallas.
    func familia(tumbado: Bool, modo: ModoPantallas) -> String {
        switch self {
        case .psp: tumbado ? "psph" : "pspv"
        case .tres:
            switch (tumbado, modo) {
            case (false, .iguales): "3dsv"
            case (true, .grandeArriba): "3dsh"
            case (false, .grandeArriba): "3dsvga"
            case (false, .grandeAbajo): "3dsvgb"
            case (false, .soloUna): "3dsv1"
            case (true, .iguales): "3dshi"
            case (true, .grandeAbajo): "3dshgb"
            case (true, .soloUna): "3dsh1"
            }
        case .ds:
            switch (tumbado, modo) {
            case (false, .iguales): "ndsvi"
            case (false, .grandeArriba): "ndsvga"
            case (false, .grandeAbajo): "ndsvgb"
            case (false, .soloUna): "ndsv1"
            case (true, .iguales): "ndsh"
            case (true, .soloUna): "ndsh1"
            case (true, _): "ndshg"
            }
        // Cada una tiene la suya, con la forma de su pantalla
        case .gba: tumbado ? "gbah" : "gbav"
        case .gb: tumbado ? "gbh" : "gbv"
        }
    }

    /// Solo la 3DS (New) tiene C-Stick, ZL y ZR
    var conZ: Bool { self == .tres }
    var conPalanca: Bool { self == .tres || self == .psp }
    var conHome: Bool { self == .tres || self == .psp }
    /// △ ○ ✕ □ en vez de X A B Y
    var conSimbolos: Bool { self == .psp }
    /// Dibuja con la GPU, y se elige su calidad. Las demás las dibuja el procesador
    var conGPU: Bool { self == .tres || self == .psp }
    /// La Game Boy no tiene L ni R
    var tieneLR: Bool { self != .gb }
    /// Una sola pantalla (sin táctil ni modos)
    var unica: Bool { forma.unica }
    /// Se puede volver atrás. En 3DS no: su motor para el juego para guardar cada momento, que son 300 MB
    var rebobina: Bool { self != .tres }
    /// Se puede jugar con otros móviles de la misma wifi («Jugar juntos»)
    var conSalas: Bool { self == .tres || self == .ds }

    /// El botón que con un toque abre el menú (mantenido es el del juego)
    var teclaMenu: TeclaCarcasa { conHome ? .HOME : .START }

    /// Texto del truco del menú
    var nombreTeclaMenu: String { conHome ? "HOME" : "START" }
}

/// Cómo dibuja el núcleo las dos pantallas en su marco y lo grande que es cada una.
struct FormaPantallas {
    /// Trozo del marco con la pantalla de arriba (fracciones)
    let arriba: CGRect
    /// Trozo del marco con la pantalla táctil (fracciones)
    let abajo: CGRect
    /// Píxeles de cada pantalla (para colocarlas con su forma)
    let tamArriba: CGSize
    let tamAbajo: CGSize
    /// Consolas de una sola pantalla
    var unica = false

    var proporcionArriba: CGFloat { tamArriba.width / tamArriba.height }
    var proporcionAbajo: CGFloat { tamAbajo.width / tamAbajo.height }

    /// 3DS: un marco de 400x480 con la de arriba (400x240) y debajo la táctil (320x240, centrada)
    static let tres = FormaPantallas(arriba: CGRect(x: 0, y: 0, width: 1, height: 0.5),
                                     abajo: CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.5),
                                     tamArriba: CGSize(width: 400, height: 240), tamAbajo: CGSize(width: 320, height: 240))

    /// DS: un marco de 256x384 con las dos pantallas iguales (256x192)
    static let ds = FormaPantallas(arriba: CGRect(x: 0, y: 0, width: 1, height: 0.5),
                                   abajo: CGRect(x: 0, y: 0.5, width: 1, height: 0.5),
                                   tamArriba: CGSize(width: 256, height: 192), tamAbajo: CGSize(width: 256, height: 192))

    static let psp = FormaPantallas(arriba: CGRect(x: 0, y: 0, width: 1, height: 1), abajo: CGRect(x: 0, y: 0, width: 1, height: 1),
                                    tamArriba: CGSize(width: 480, height: 272), tamAbajo: CGSize(width: 480, height: 272), unica: true)

    /// GBA y Game Boy: una pantalla que ocupa todo el marco
    static let gba = FormaPantallas(arriba: CGRect(x: 0, y: 0, width: 1, height: 1), abajo: CGRect(x: 0, y: 0, width: 1, height: 1),
                                    tamArriba: CGSize(width: 240, height: 160), tamAbajo: CGSize(width: 240, height: 160), unica: true)
    static let gb = FormaPantallas(arriba: CGRect(x: 0, y: 0, width: 1, height: 1), abajo: CGRect(x: 0, y: 0, width: 1, height: 1),
                                   tamArriba: CGSize(width: 160, height: 144), tamAbajo: CGSize(width: 160, height: 144), unica: true)

    /// Dónde cae en el marco un dedo puesto en la pantalla táctil.
    func alMarco(_ p: CGPoint, en tactil: CGRect) -> CGPoint {
        let u = min(max((p.x - tactil.minX) / tactil.width, 0), 1)
        let v = min(max((p.y - tactil.minY) / tactil.height, 0), 1)
        return CGPoint(x: abajo.minX + u * abajo.width, y: abajo.minY + v * abajo.height)
    }
}
