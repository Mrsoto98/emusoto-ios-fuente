import SwiftUI
import UIKit

/// Cómo van las dos pantallas. Vertical y horizontal guardan cada uno el suyo.
enum ModoPantallas: String, CaseIterable, Identifiable {
    case iguales, grandeArriba, grandeAbajo, soloUna
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .iguales: T("Iguales")
        case .grandeArriba: T("Grande arriba")
        case .grandeAbajo: T("Grande abajo")
        case .soloUna: T("Solo una")
        }
    }

    var siguiente: ModoPantallas {
        let todos = Self.allCases
        return todos[(todos.firstIndex(of: self)! + 1) % todos.count]
    }

    static let vertical = ModoPantallas.iguales
    static let horizontal = ModoPantallas.grandeArriba
}

/// Tamaños de los modos «grande» y «pequeña».
enum Marco3DS {
    static let grande: CGFloat = 1.75
    static let pequena: CGFloat = 0.6
}

/// Una pantalla puesta: qué trozo del marco y dónde va (en puntos).
struct Trozo: Equatable {
    var origen: CGRect
    var destino: CGRect
}

/// Lo que hay que dibujar: hasta dos trozos y dónde se toca.
struct Colocacion: Equatable {
    var trozos: [Trozo] = []
    /// Dónde está la pantalla táctil (nil si no se ve)
    var tactil: CGRect?
}

enum Pantallas3DS {
    /// Dónde va cada pantalla en una caja de unidades propias (Android: ThreeDsScreens.plan).
    private struct Plan {
        var ancho: CGFloat
        var alto: CGFloat
        var arriba: CGRect
        var abajo: CGRect?
    }

    private static func r(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    private static func plan(tumbado: Bool, modo: ModoPantallas, forma f: FormaPantallas) -> Plan {
        let big = Marco3DS.grande
        let small = Marco3DS.pequena
        let wA = f.tamArriba.width, hA = f.tamArriba.height
        let wB = f.tamAbajo.width, hB = f.tamAbajo.height
        // Una sola pantalla: los modos no cambian nada
        if f.unica { return Plan(ancho: wA, alto: hA, arriba: r(0, 0, wA, hA), abajo: nil) }
        if tumbado {
            switch modo {
            case .iguales:
                return Plan(ancho: wA + wB, alto: max(hA, hB), arriba: r(0, 0, wA, hA), abajo: r(wA, 0, wA + wB, hB))
            case .grandeArriba:
                return Plan(ancho: wA * big + wB, alto: hA * big, arriba: r(0, 0, wA * big, hA * big),
                            abajo: r(wA * big, 0, wA * big + wB, hB))
            case .grandeAbajo:
                return Plan(ancho: wB * big + wA * small, alto: hB * big,
                            arriba: r(wB * big, 0, wB * big + wA * small, hA * small), abajo: r(0, 0, wB * big, hB * big))
            case .soloUna:
                return Plan(ancho: wA, alto: hA, arriba: r(0, 0, wA, hA), abajo: nil)
            }
        } else {
            let w = max(wA, wB)
            switch modo {
            case .iguales:
                return Plan(ancho: w, alto: hA + hB, arriba: r((w - wA) / 2, 0, (w + wA) / 2, hA),
                            abajo: r((w - wB) / 2, hA, (w + wB) / 2, hA + hB))
            case .grandeArriba:
                return Plan(ancho: w, alto: hA + hB * small, arriba: r((w - wA) / 2, 0, (w + wA) / 2, hA),
                            abajo: r(w / 2 - wB * small / 2, hA, w / 2 + wB * small / 2, hA + hB * small))
            case .grandeAbajo:
                // La de abajo a todo el ancho
                let s = w / wB
                return Plan(ancho: w, alto: hA * small + hB * s,
                            arriba: r(w / 2 - wA * small / 2, 0, w / 2 + wA * small / 2, hA * small),
                            abajo: r(0, hA * small, w, hA * small + hB * s))
            case .soloUna:
                return Plan(ancho: wA, alto: hA, arriba: r(0, 0, wA, hA), abajo: nil)
            }
        }
    }

    /// Ancho entre alto del sitio que necesita el juego.
    static func proporcion(tumbado: Bool, modo: ModoPantallas, forma: FormaPantallas = .tres) -> CGFloat {
        let p = plan(tumbado: tumbado, modo: modo, forma: forma)
        return p.ancho / p.alto
    }

    /// Coloca las pantallas en `zona` (que ya tiene la forma de `proporcion`).
    static func colocar(en zona: CGRect, tumbado: Bool, modo: ModoPantallas, cambiadas: Bool,
                        forma: FormaPantallas = .tres) -> Colocacion {
        let p = plan(tumbado: tumbado, modo: modo, forma: forma)
        func aVista(_ c: CGRect) -> CGRect {
            CGRect(x: zona.minX + c.minX / p.ancho * zona.width, y: zona.minY + c.minY / p.alto * zona.height,
                   width: c.width / p.ancho * zona.width, height: c.height / p.alto * zona.height)
        }
        let sitioArriba = aVista(p.arriba)
        guard let abajo = p.abajo else {
            // Solo una: el botón de cambiar elige cuál se ve
            let cambia = cambiadas && !forma.unica
            let origen = cambia ? forma.abajo : forma.arriba
            let destino = encajar(sitioArriba, cambia ? forma.proporcionAbajo : forma.proporcionArriba)
            return Colocacion(trozos: [Trozo(origen: origen, destino: destino)], tactil: cambia ? destino : nil)
        }
        return colocarEn(sitioArriba, aVista(abajo), cambiadas: cambiadas, forma: forma)
    }

    /// Las dos pantallas en dos sitios: el primero lleva la de arriba, salvo si están cambiadas.
    static func colocarEn(_ primero: CGRect, _ segundo: CGRect, cambiadas: Bool, forma: FormaPantallas = .tres) -> Colocacion {
        let (a, b) = cambiadas ? (forma.abajo, forma.arriba) : (forma.arriba, forma.abajo)
        let destinoA = encajar(primero, cambiadas ? forma.proporcionAbajo : forma.proporcionArriba)
        let destinoB = encajar(segundo, cambiadas ? forma.proporcionArriba : forma.proporcionAbajo)
        return Colocacion(trozos: [Trozo(origen: a, destino: destinoA), Trozo(origen: b, destino: destinoB)],
                          tactil: cambiadas ? destinoA : destinoB)
    }

    /// El rectángulo más grande con esa forma dentro de la caja, centrado.
    static func encajar(_ caja: CGRect, _ proporcion: CGFloat) -> CGRect {
        let w = min(caja.width, caja.height * proporcion)
        let h = w / proporcion
        return CGRect(x: caja.midX - w / 2, y: caja.midY - h / 2, width: w, height: h)
    }
}

// MARK: - Carcasas de 3DS

/// Piezas de la carcasa que ya vienen dibujadas.
enum TeclaCarcasa: String, CaseIterable {
    case DPAD, STICK, X, Y, A, B, START, SELECT, HOME, L, R

    var esCara: Bool { self == .X || self == .Y || self == .A || self == .B }

    var nombre: String {
        switch self {
        case .DPAD: T("Cruceta")
        case .STICK: T("Palanca")
        default: rawValue
        }
    }
}

/// Un sitio de la carcasa: centro y radios.
struct SitioTecla: Equatable {
    var x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat
    var rect: CGRect { CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2) }
    /// Lo que hay que tapar para que no se vea en el dibujo, con su borde y su sombra
    var tapa: CGRect { rect.insetBy(dx: -max(rx * 0.24, 7), dy: -max(ry * 0.24, 7)) }
}

/// La cruz de la cruceta: su centro, lo que hay hasta la punta de cada brazo y, del medio del brazo, a su lado.
struct CruzCarcasa: Equatable {
    var x: CGFloat, y: CGFloat, largo: CGFloat, ancho: CGFloat
    /// Es la tapa de una palanca, un círculo: `largo` es su radio
    var redonda = false
}

/// Un botón con su borde y su sombra, o el marco de una pantalla, recortado del dibujo.
struct PiezaDibujo: Equatable {
    /// Dónde está en la hoja de piezas (Carcasas/piezas)
    let hoja: CGRect
    /// Dónde estaba en el dibujo
    let sitio: CGRect
}

/// Un dibujo de consola entera (Resources/Carcasas/index.json). Medidas en píxeles del dibujo.
struct DibujoCarcasa {
    let familia: String
    let tema: String
    let ancho: CGFloat
    let alto: CGFloat
    let huecos: [CGRect]
    let teclas: [TeclaCarcasa: SitioTecla]
    /// La consola dibujada, sin el aire de alrededor
    var cuerpo: CGRect? = nil
    /// Los botones recortados. La básica no los tiene, porque se pinta aquí
    var piezas: [TeclaCarcasa: PiezaDibujo] = [:]
    /// Los marcos de las pantallas recortados, uno por pantalla
    var marcos: [PiezaDibujo] = []
    /// Lo que ocupa cada marco en el dibujo
    var bordes: [CGRect] = []
    /// Puede ser más pequeña que su botón, si va sobre un disco. La mide arte/scripts/mkcrucetas.py, en emesoto
    var cruz: CruzCarcasa? = nil
    /// La tapa de la palanca, que puede ser más pequeña que su botón si la rodea un aro. La mide arte/scripts/mkpalancas.py, en emesoto
    var tapa: CruzCarcasa? = nil
    var archivo: String { "\(familia)-\(tema)" }
    var esBasica: Bool { tema == Carcasas.basica }

    /// La franja más alta del dibujo sin botones ni pantallas: con ella se tapa lo que el dibujo no cubre.
    var plastico: CGRect? {
        guard let b = cuerpo else { return nil }
        let ocupado = (huecos.map { ($0.minY, $0.maxY) } + teclas.values.map { ($0.y - $0.ry * 1.3, $0.y + $0.ry * 1.3) })
            .sorted { $0.0 < $1.0 }
        var desde = b.minY + b.height * 0.03
        var mejor: (CGFloat, CGFloat) = (desde, desde)
        for (arriba, abajo) in ocupado + [(b.maxY - b.height * 0.03, b.maxY)] {
            if arriba - desde > mejor.1 - mejor.0 { mejor = (desde, arriba) }
            desde = max(desde, abajo)
        }
        // Los lados son redondos y transparentes
        let r = CGRect(x: b.minX + b.width * 0.07, y: mejor.0 + 2, width: b.width * 0.86, height: mejor.1 - mejor.0 - 4)
        return r.height >= 12 && r.width >= 40 ? r : nil
    }
}

struct TemaCarcasa: Identifiable, Hashable {
    let id: String
    let es: String
    let en: String
    var nombre: String {
        if Bundle.main.preferredLocalizations.first?.hasPrefix("es") ?? true { return es }
        let traducido = T(es)
        return traducido != es ? traducido : en
    }
}

enum Carcasas {
    /// Lo mismo para un dibujo que en ese sitio lleva algo suyo (aquí, un logo)
    static let libresPropios: [String: CGRect] = {
        func alto(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x / 1024, y: y / 1536, width: w / 1024, height: h / 1536) }
        func ancho(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x / 1536, y: y / 1024, width: w / 1536, height: h / 1024) }
        var todos: [String: CGRect] = [
            // Encima del personaje
            "psph-dragonball": CGRect(x: 1310.0 / 1536, y: 434.0 / 864, width: 180.0 / 1536, height: 44.0 / 864),
        ]
        for tema in ["plata", "fuego", "hoja", "azul", "amarilla"] { todos["gbah-\(tema)"] = ancho(8, 290, 172, 155) }
        for tema in ["blastoise", "gengar", "pikachu"] {
            todos["gbah-\(tema)"] = ancho(30, 396, 230, 78)
            todos["gbh-\(tema)"] = ancho(90, 330, 220, 138)
        }
        for tema in ["mewtwo", "mew2", "charizard", "charmander", "squirtle", "blastoise2", "bulbasaur", "venusaur"] {
            todos["gbh-\(tema)"] = ancho(90, 330, 220, 138)
            todos["gbah-\(tema)"] = ancho(30, 396, 230, 78)
            // Debajo del personaje, que está justo bajo la pantalla
            todos["gbv-\(tema)"] = alto(301, 1262, 422, 85)
            todos["gbav-\(tema)"] = alto(301, 1262, 422, 85)
        }
        // Debajo de los botones: en su sitio de siempre hay un logo o un personaje
        for tema in ["alpha", "mario2"] {
            for familia in ["3dsv", "3dsvga", "3dsvgb", "3dsv1"] { todos["\(familia)-\(tema)"] = alto(428, 1352, 420, 85) }
        }
        // También debajo de los botones: encima está el centro de la bola
        for familia in ["ndsvga", "ndsvgb"] { todos["\(familia)-pokeball"] = alto(301, 1395, 422, 85) }
        // Encima de las pantallas: debajo hay un personaje
        for tema in ["aldea", "aura", "espectro", "rubi", "dialga", "palkia", "zelda", "primavera", "angelrosa", "stitch", "inazuma"] { todos["ndsh-\(tema)"] = ancho(540, 195, 456, 105) }
        return todos
    }()

    /// Carcasas hechas para un modo de pantallas: dónde dejan sitio para los botones pequeños (fracciones del dibujo).
    static let libres: [String: CGRect] = [
        "3dsv": CGRect(x: 305.0 / 1024, y: 792.0 / 1536, width: 414.0 / 1024, height: 85.0 / 1536),
        "3dsh": CGRect(x: 461.0 / 1536, y: 189.0 / 1024, width: 384.0 / 1536, height: 96.0 / 1024),
        // Los demás modos de la 3DS, con un hueco para cada pantalla
        "3dsvga": CGRect(x: 305.0 / 1024, y: 792.0 / 1536, width: 414.0 / 1024, height: 85.0 / 1536),
        "3dsvgb": CGRect(x: 305.0 / 1024, y: 792.0 / 1536, width: 414.0 / 1024, height: 85.0 / 1536),
        "3dsv1": CGRect(x: 305.0 / 1024, y: 792.0 / 1536, width: 414.0 / 1024, height: 85.0 / 1536),
        "3dshi": CGRect(x: 461.0 / 1536, y: 189.0 / 1024, width: 384.0 / 1536, height: 96.0 / 1024),
        "3dshgb": CGRect(x: 461.0 / 1536, y: 189.0 / 1024, width: 384.0 / 1536, height: 96.0 / 1024),
        "3dsh1": CGRect(x: 461.0 / 1536, y: 189.0 / 1024, width: 384.0 / 1536, height: 96.0 / 1024),
        // DS (ConsoleCases.EXACT_FAMILIES en Android)
        "ndsvi": CGRect(x: 301.0 / 1024, y: 1069.0 / 1536, width: 422.0 / 1024, height: 85.0 / 1536),
        "ndsvga": CGRect(x: 301.0 / 1024, y: 881.0 / 1536, width: 422.0 / 1024, height: 84.0 / 1536),
        "ndsvgb": CGRect(x: 301.0 / 1024, y: 881.0 / 1536, width: 422.0 / 1024, height: 84.0 / 1536),
        "ndsv1": CGRect(x: 301.0 / 1024, y: 528.0 / 1536, width: 422.0 / 1024, height: 84.0 / 1536),
        "ndshg": CGRect(x: 54.0 / 1536, y: 299.0 / 1024, width: 180.0 / 1536, height: 167.0 / 1024),
        "ndsh1": CGRect(x: 54.0 / 1536, y: 299.0 / 1024, width: 180.0 / 1536, height: 167.0 / 1024),
        // DS en horizontal con «Iguales»: el sitio se calcula al colocar el dibujo
        "ndsh": .zero,
        // Game Boy y GBA en horizontal
        "gbh": CGRect(x: 90.0 / 1536, y: 270.0 / 1024, width: 220.0 / 1536, height: 160.0 / 1024),
        "gbah": CGRect(x: 54.0 / 1536, y: 290.0 / 1024, width: 180.0 / 1536, height: 155.0 / 1024),
        // GBA y Game Boy en vertical
        "gbv": CGRect(x: 301.0 / 1024, y: 862.0 / 1536, width: 422.0 / 1024, height: 85.0 / 1536),
        "gbav": CGRect(x: 305.0 / 1024, y: 718.0 / 1536, width: 414.0 / 1024, height: 85.0 / 1536),
        // PSP: entre L y R, y debajo de los botones con formas
        "pspv": CGRect(x: 316.0 / 932, y: 652.0 / 1620, width: 300.0 / 932, height: 80.0 / 1620),
        "psph": CGRect(x: 1300.0 / 1536, y: 440.0 / 864, width: 190.0 / 1536, height: 90.0 / 864),
        // Dibujo antiguo de GBA y Game Boy (estilos que no se ofrecen): el sitio se calcula al partirlo
        "gb": .zero,
    ]

    /// En la 3DS las dos pantallas forman un solo hueco: dónde va cada una en la guía con la que se hicieron
    /// los dibujos (grande, pequeña y el contorno de las dos). Se llevan al hueco dibujado de verdad.
    static let partidas: [String: (CGRect, CGRect, CGRect)] = [
        "3dsv": (CGRect(x: 197, y: 21, width: 630, height: 378), CGRect(x: 260, y: 399, width: 504, height: 378),
                 CGRect(x: 197, y: 21, width: 630, height: 756)),
        "3dsh": (CGRect(x: 269, y: 306, width: 685, height: 412), CGRect(x: 954, y: 191, width: 313, height: 235),
                 CGRect(x: 269, y: 191, width: 998, height: 527)),
    ]

    /// El tema de la consola básica (ConsolaBasica). No sale en la galería: es la que se usa sin carcasa
    static let basica = "base"

    private struct Indice: Decodable {
        struct Tema: Decodable { let id: String; let es: String; let en: String }
        struct Caso: Decodable {
            let family: String
            let theme: String
            let w: CGFloat
            let h: CGFloat
            let holes: [[CGFloat]]
            let keys: [String: [CGFloat]]
            let body: [CGFloat]?
            let pieces: [String: [CGFloat]]?
            let frames: [[CGFloat]]?
            let edges: [[CGFloat]]?
        }
        let themes: [Tema]
        let cases: [Caso]
    }

    private static let indice: Indice? = {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "json", subdirectory: "Carcasas"),
              let datos = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Indice.self, from: datos)
    }()

    /// La cruz de cada cruceta: [x, y, largo, ancho] en píxeles del dibujo
    private static let cruces = medidas("crucetas")
    /// La tapa de cada palanca: [x, y, radio] en píxeles del dibujo
    private static let tapas = medidas("palancas")

    private static func medidas(_ archivo: String) -> [String: [CGFloat]] {
        guard let url = Bundle.main.url(forResource: archivo, withExtension: "json", subdirectory: "Carcasas"),
              let datos = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [CGFloat]].self, from: datos)) ?? [:]
    }

    static let dibujos: [DibujoCarcasa] = (indice?.cases ?? []).compactMap { c in
        guard c.family.hasPrefix("3ds") || c.family.hasPrefix("nds") || c.family.hasPrefix("gb") || c.family.hasPrefix("psp") else { return nil }
        let huecos = c.holes.filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2] - $0[0], height: $0[3] - $0[1]) }
        var teclas: [TeclaCarcasa: SitioTecla] = [:]
        for (nombre, v) in c.keys where v.count == 4 {
            if let t = TeclaCarcasa(rawValue: nombre) { teclas[t] = SitioTecla(x: v[0], y: v[1], rx: v[2], ry: v[3]) }
        }
        let cuerpo = c.body.flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2] - $0[0], height: $0[3] - $0[1]) : nil }
        func pieza(_ v: [CGFloat]) -> PiezaDibujo? {
            guard v.count == 6 else { return nil }
            return PiezaDibujo(hoja: CGRect(x: v[0], y: v[1], width: v[2], height: v[3]), sitio: CGRect(x: v[4], y: v[5], width: v[2], height: v[3]))
        }
        var piezas: [TeclaCarcasa: PiezaDibujo] = [:]
        for (nombre, v) in c.pieces ?? [:] {
            if let t = TeclaCarcasa(rawValue: nombre) { piezas[t] = pieza(v) }
        }
        let bordes = (c.edges ?? []).filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2] - $0[0], height: $0[3] - $0[1]) }
        // Si aún no se ha medido, lo que suele ocupar
        var cruz = teclas[.DPAD].map { CruzCarcasa(x: $0.x, y: $0.y, largo: $0.rx, ancho: $0.rx * 0.36) }
        if let v = cruces["\(c.family)-\(c.theme)"], v.count == 4 { cruz = CruzCarcasa(x: v[0], y: v[1], largo: v[2], ancho: v[3]) }
        var tapa = teclas[.STICK].map { CruzCarcasa(x: $0.x, y: $0.y, largo: $0.rx, ancho: $0.rx, redonda: true) }
        if let v = tapas["\(c.family)-\(c.theme)"], v.count == 3 { tapa = CruzCarcasa(x: v[0], y: v[1], largo: v[2], ancho: v[2], redonda: true) }
        return DibujoCarcasa(familia: c.family, tema: c.theme, ancho: c.w, alto: c.h, huecos: huecos, teclas: teclas,
                             cuerpo: cuerpo, piezas: piezas, marcos: (c.frames ?? []).compactMap(pieza), bordes: bordes, cruz: cruz, tapa: tapa)
    }

    static let temas: [TemaCarcasa] = (indice?.themes ?? []).map { TemaCarcasa(id: $0.id, es: $0.es, en: $0.en) }

    /// Los estilos que se ofrecen. Los demás no van en la app: están guardados en emesoto, en arte/carcasas-guardadas.
    static let ofrecidos: Set<String> = Set(["clasica", "abismo", "cosmos", "neon", "ola", "cristal", "lima", "sakura"]).union(soloGameBoy).union(soloDS).union(soloPSP)

    /// Solo para la Game Boy y la GBA.
    static let soloGameBoy: Set<String> = ["plata", "fuego", "hoja", "azul", "amarilla", "glaciar", "pikachu", "blastoise", "gengar", "mewtwo", "mew2", "charizard", "charmander", "squirtle", "blastoise2", "bulbasaur", "venusaur"]

    /// Solo para la DS y la 3DS, o para una de las dos: cada consola ofrece los que tienen dibujo suyo
    static let soloDS: Set<String> = ["aldea", "aura", "espectro", "rubi", "dialga", "palkia", "zelda", "primavera", "angelrosa", "stitch", "inazuma", "alpha", "mario2", "pokeball"]

    static let soloPSP: Set<String> = ["dragonball"]

    /// Dibujados con un borde con brillo alrededor. Se les quita con Carcasas/borde, porque la app lo pone en el filo del móvil (BordeCarcasa)
    static let conBorde: Set<String> = ["aldea", "aura", "espectro", "rubi", "dialga", "palkia", "zelda", "primavera", "angelrosa", "stitch", "mewtwo", "mew2", "charizard", "charmander", "squirtle", "blastoise2", "bulbasaur", "venusaur"]

    /// Si esa consola tiene dibujos de un estilo. Algunos son solo de alguna consola.
    static func hay(_ tema: String, consola: Consola) -> Bool {
        let familia = consola == .gba ? "gb" : consola.rawValue
        return dibujos.contains { $0.tema == tema && $0.familia.hasPrefix(familia) }
    }

    /// Los estilos ofrecidos que tienen dibujo en esa familia (algunos son solo de Game Boy y GBA).
    static func galeria(familia: String) -> [TemaCarcasa] {
        let con = Set(dibujos.filter { $0.familia == familia }.map(\.tema))
        return temas.filter { ofrecidos.contains($0.id) && con.contains($0.id) }
    }

    /// La carcasa de ese modo, si la hay.
    static func dibujo(tema: String, tumbado: Bool, modo: ModoPantallas, consola: Consola = .tres) -> DibujoCarcasa? {
        let familia = consola.familia(tumbado: tumbado, modo: modo)
        guard libres[familia] != nil else { return nil }
        if let suyo = dibujos.first(where: { $0.familia == familia && $0.tema == tema }) { return suyo }
        // Los estilos de Game Boy y GBA que aún no se ofrecen solo tienen un dibujo para las dos, que se parte
        return consola == .gba || consola == .gb ? dibujos.first(where: { $0.familia == "gb" && $0.tema == tema }) : nil
    }
}

/// Dónde va todo con una carcasa, en puntos de la vista.
struct PlanCarcasa: Equatable {
    var imagen: CGRect                    // el dibujo entero (cubre la vista)
    var colocacion: Colocacion
    var cristales: [CGRect]               // huecos de las pantallas (para recortar el dibujo)
    var teclas: [TeclaCarcasa: SitioTecla]
    var libre: CGRect                     // sitio para salir, cambiar pantallas y modo
    /// Si el dibujo va partido: cada trozo (en píxeles del dibujo) y dónde va. Vacío: el dibujo entero en `imagen`
    var piezas: [Trozo] = []
    /// Plástico liso del dibujo (en píxeles) que se repite por detrás, si el dibujo no llega a cubrir la vista
    var material: CGRect?
    /// Puntos por cada píxel del dibujo, para el plástico
    var escalaMaterial: CGFloat = 1
    /// Marcos oscuros alrededor del juego, para los dibujos con algo por detrás
    var vidrios: [CGRect] = []
    /// El dibujo va en dos mitades, con el juego en medio
    var enMitades = false
    /// Botones cuyo dibujo está en otro sitio que `imagen` (la mitad derecha de la Game Boy)
    var lienzos: [TeclaCarcasa: CGRect] = [:]
    /// Se ha movido algo a mano: encima del dibujo va lo que hay detrás de sus piezas (Carcasas/fondo), y las piezas aparte
    var movida = false
    /// Las pantallas antes de moverlas, si se ha movido alguna. Sus marcos van con ellas
    var pantallasDelDibujo: [CGRect]?

    /// El borde va en los dibujos que llenan la vista, no en los partidos.
    var conBorde: Bool { !enMitades && piezas.count < 2 }

    /// Hasta dónde se estira el fondo, si el dibujo no llega a todos los filos de la vista.
    func sitioFondo(_ tamano: CGSize) -> CGRect? {
        let vista = CGRect(origin: .zero, size: tamano)
        return conBorde && !imagen.insetBy(dx: -0.5, dy: -0.5).contains(vista) ? imagen.union(vista) : nil
    }

    /// Dónde cae en la vista un trozo del dibujo.
    func enVista(_ r: CGRect, _ dibujo: DibujoCarcasa) -> CGRect {
        let centro = CGPoint(x: r.midX, y: r.midY)
        let trozo = piezas.last { $0.origen.contains(centro) } ?? Trozo(origen: CGRect(x: 0, y: 0, width: dibujo.ancho, height: dibujo.alto), destino: imagen)
        let k = trozo.destino.width / trozo.origen.width
        return CGRect(x: trozo.destino.minX + (r.minX - trozo.origen.minX) * k, y: trozo.destino.minY + (r.minY - trozo.origen.minY) * k,
                      width: r.width * k, height: r.height * k)
    }

    /// El marco del dibujo que rodea cada pantalla, o nil si ninguno es solo suyo.
    func marcosDePantallas(_ dibujo: DibujoCarcasa) -> [Int?] {
        let antes = pantallasDelDibujo ?? cristales
        let bordes = dibujo.bordes.map { enVista($0, dibujo).insetBy(dx: -1, dy: -1) }
        let suyos = antes.map { p in bordes.firstIndex { $0.contains(p) } }
        let puestos = suyos.compactMap { $0 }
        return Set(puestos).count == puestos.count ? suyos : suyos.map { _ in nil }
    }

    /// Un trozo del dibujo que va con una pantalla, donde está ahora: el mismo movimiento y el mismo cambio de tamaño.
    func conPantalla(_ i: Int, _ r: CGRect, _ dibujo: DibujoCarcasa) -> CGRect {
        let v = enVista(r, dibujo)
        guard let antes = pantallasDelDibujo?[i], antes.width > 0, antes.height > 0 else { return v }
        let ahora = cristales[i]
        let kx = ahora.width / antes.width
        let ky = ahora.height / antes.height
        return CGRect(x: ahora.minX + (v.minX - antes.minX) * kx, y: ahora.minY + (v.minY - antes.minY) * ky, width: v.width * kx, height: v.height * ky)
    }

    init(dibujo: DibujoCarcasa, vista: CGSize, cambiadas: Bool, seguro: EdgeInsets = EdgeInsets(),
         modo: ModoPantallas = .iguales, forma: FormaPantallas = .tres) {
        // Solo la carcasa de Game Boy va partida (la de 3DS también tiene un solo hueco, pero no se parte)
        if dibujo.familia == "gb", vista.height > vista.width, dibujo.huecos.count == 1, let cuerpo = dibujo.cuerpo,
           !dibujo.teclas.isEmpty {
            self = PlanCarcasa(partida: dibujo, cuerpo: cuerpo, vista: vista, seguro: seguro, forma: forma)
            return
        }
        if dibujo.familia == "gb", vista.width > vista.height, dibujo.huecos.count == 1, let cuerpo = dibujo.cuerpo,
           dibujo.teclas[.DPAD] != nil, dibujo.teclas[.A] != nil {
            self = PlanCarcasa(mitades: dibujo, cuerpo: cuerpo, vista: vista, seguro: seguro, forma: forma)
            return
        }
        if dibujo.familia == "ndsh", !dibujo.esBasica, vista.width > vista.height, dibujo.huecos.count == 2, let cuerpo = dibujo.cuerpo,
           !dibujo.teclas.isEmpty {
            self = PlanCarcasa(apaisada: dibujo, cuerpo: cuerpo, vista: vista, cambiadas: cambiadas, seguro: seguro, forma: forma)
            return
        }
        // La imagen cubre toda la pantalla, centrada
        var escala = max(vista.width / dibujo.ancho, vista.height / dibujo.alto)
        let vertical = vista.height > vista.width
        // En vertical, un pelín más grande (la básica no: L y R se saldrían)
        if vertical, !dibujo.esBasica { escala *= 1.04 }
        let dx = (vista.width - dibujo.ancho * escala) / 2
        var dy = (vista.height - dibujo.alto * escala) / 2
        if vertical {
            // Que la isla de la cámara no tape la pantalla de arriba: se baja todo el dibujo,
            // sin que los botones de abajo se metan en la barra de inicio
            let arribaHueco = (dibujo.huecos.map(\.minY).min() ?? 0) * escala
            let quiero = seguro.top + 10 - arribaHueco
            let abajoTeclas = (dibujo.teclas.values.map { $0.y + $0.ry }.max() ?? 0) * escala
            let maximo = vista.height - seguro.bottom - 6 - abajoTeclas
            if quiero > dy { dy = min(quiero, max(dy, maximo)) }
        }
        func aVista(_ r: CGRect) -> CGRect {
            CGRect(x: dx + r.minX * escala, y: dy + r.minY * escala, width: r.width * escala, height: r.height * escala)
        }
        imagen = CGRect(x: dx, y: dy, width: dibujo.ancho * escala, height: dibujo.alto * escala)

        if let partida = Carcasas.partidas[dibujo.familia] {
            let (grande, pequena, contorno) = partida
            let hueco = dibujo.huecos.max { $0.width * $0.height < $1.width * $1.height } ?? contorno
            func llevar(_ r: CGRect) -> CGRect {
                aVista(CGRect(x: hueco.minX + (r.minX - contorno.minX) / contorno.width * hueco.width,
                              y: hueco.minY + (r.minY - contorno.minY) / contorno.height * hueco.height,
                              width: r.width / contorno.width * hueco.width,
                              height: r.height / contorno.height * hueco.height))
            }
            let a = llevar(grande)
            let b = llevar(pequena)
            colocacion = Pantallas3DS.colocarEn(a, b, cambiadas: cambiadas)
        } else {
            // Cada pantalla llena su hueco (DS). Cuál es el de la pantalla de arriba depende del modo
            var huecos = dibujo.huecos.map(aVista)
            func area(_ r: CGRect) -> CGFloat { r.width * r.height }
            switch modo {
            case .grandeArriba: huecos.sort { area($0) > area($1) }
            case .grandeAbajo: huecos.sort { area($0) < area($1) }
            default: huecos.sort { vertical ? $0.minY < $1.minY : $0.minX < $1.minX }
            }
            if huecos.count >= 2 {
                colocacion = Pantallas3DS.colocarEn(huecos[0].insetBy(dx: 3, dy: 3), huecos[1].insetBy(dx: 3, dy: 3),
                                                    cambiadas: cambiadas, forma: forma)
            } else {
                let hueco = (huecos.first ?? CGRect(origin: .zero, size: vista)).insetBy(dx: 3, dy: 3)
                let prop = cambiadas ? forma.proporcionAbajo : forma.proporcionArriba
                colocacion = Pantallas3DS.colocar(en: Pantallas3DS.encajar(hueco, prop), tumbado: true, modo: .soloUna,
                                                  cambiadas: cambiadas, forma: forma)
            }
        }
        cristales = colocacion.trozos.map(\.destino)
        teclas = dibujo.teclas.mapValues { s in
            SitioTecla(x: dx + s.x * escala, y: dy + s.y * escala, rx: s.rx * escala, ry: s.ry * escala)
        }
        let l = Carcasas.libresPropios["\(dibujo.familia)-\(dibujo.tema)"] ?? Carcasas.libres[dibujo.familia] ?? .zero
        libre = CGRect(x: imagen.minX + l.minX * imagen.width, y: imagen.minY + l.minY * imagen.height,
                       width: l.width * imagen.width, height: l.height * imagen.height)
    }

    /// Consolas de una pantalla (Game Boy) en vertical, como en Android: el dibujo a todo el ancho y partido en dos.
    /// Arriba la pantalla, justo debajo de la cámara; abajo los botones, pegados al borde; en medio se estira el plástico.
    private init(partida dibujo: DibujoCarcasa, cuerpo b: CGRect, vista: CGSize, seguro: EdgeInsets, forma: FormaPantallas) {
        let s = vista.width / b.width
        let hueco = dibujo.huecos[0]
        let arribaTeclas = dibujo.teclas.values.map { $0.y - $0.ry }.min() ?? b.maxY
        // Por dónde se parte: algo por encima de los botones (y siempre por debajo de la pantalla)
        let corte = max(hueco.maxY + 20, arribaTeclas - 30)
        let y0 = seguro.top + 10 - (hueco.minY - b.minY) * s
        let arriba = CGRect(x: 0, y: y0, width: vista.width, height: (corte - b.minY) * s)
        let altoAbajo = (b.maxY - corte) * s
        let yAbajo = max(arriba.maxY, vista.height - altoAbajo)
        let abajo = CGRect(x: 0, y: yAbajo, width: vista.width, height: altoAbajo)
        var trozos = [
            Trozo(origen: CGRect(x: b.minX, y: b.minY, width: b.width, height: corte - b.minY), destino: arriba),
            Trozo(origen: CGRect(x: b.minX, y: corte, width: b.width, height: b.maxY - corte), destino: abajo),
        ]
        if abajo.minY > arriba.maxY {
            // El hueco de en medio: una tira fina del plástico, estirada
            trozos.insert(Trozo(origen: CGRect(x: b.minX, y: corte, width: b.width, height: 3),
                                destino: CGRect(x: 0, y: arriba.maxY - 1, width: vista.width, height: abajo.minY - arriba.maxY + 2)), at: 0)
        }
        piezas = trozos
        func enArriba(_ r: CGRect) -> CGRect {
            CGRect(x: (r.minX - b.minX) * s, y: y0 + (r.minY - b.minY) * s, width: r.width * s, height: r.height * s)
        }
        let pantalla = enArriba(hueco).insetBy(dx: 3, dy: 3)
        colocacion = Pantallas3DS.colocar(en: Pantallas3DS.encajar(pantalla, forma.proporcionArriba), tumbado: false,
                                          modo: .soloUna, cambiadas: false, forma: forma)
        cristales = colocacion.trozos.map(\.destino)
        // Los botones van en el trozo de abajo: el dibujo entero, como si estuviera colocado como ese trozo
        imagen = CGRect(x: -b.minX * s, y: yAbajo - corte * s, width: dibujo.ancho * s, height: dibujo.alto * s)
        let lienzo = imagen
        teclas = dibujo.teclas.mapValues { t in
            SitioTecla(x: lienzo.minX + t.x * s, y: lienzo.minY + t.y * s, rx: t.rx * s, ry: t.ry * s)
        }
        let debajo = enArriba(CGRect(x: hueco.minX, y: hueco.maxY, width: hueco.width, height: corte - hueco.maxY))
        libre = CGRect(x: vista.width / 2 - 64, y: debajo.minY + 6, width: 128, height: max(24, min(36, debajo.height - 12)))
    }

    /// Lo que el dibujo puede meterse debajo de la isla de la cámara: los botones empiezan más adentro.
    private static let bajoIsla: CGFloat = 27

    /// DS en horizontal con «Iguales» (Landscape en Android): el dibujo todo lo grande que se pueda sin que ningún
    /// botón se salga. Si no llega a los bordes, detrás va su mismo plástico.
    private init(apaisada dibujo: DibujoCarcasa, cuerpo b: CGRect, vista: CGSize, cambiadas: Bool, seguro: EdgeInsets,
                 forma: FormaPantallas) {
        let margen: CGFloat = 4
        let izquierda = max(0, seguro.leading - Self.bajoIsla) + margen
        let derecha = max(0, seguro.trailing - Self.bajoIsla) + margen
        let sitios = dibujo.teclas.values.map(\.rect)
        let todas = sitios.dropFirst().reduce(sitios[0]) { $0.union($1) }
        let s = min(max(vista.width / b.width, vista.height / b.height),
                    min((vista.width - izquierda - derecha) / todas.width, (vista.height - seguro.top - seguro.bottom) / todas.height))

        var dx = (izquierda + vista.width - derecha) / 2 - todas.midX * s
        if b.width * s >= vista.width { dx = Self.entre(dx, vista.width - b.maxX * s, -b.minX * s) }
        dx = Self.entre(dx, izquierda - todas.minX * s, vista.width - derecha - todas.maxX * s)

        // SELECT y START, con su nombre debajo, tan abajo como se pueda
        let pastillas = [TeclaCarcasa.SELECT, .START].compactMap { dibujo.teclas[$0] }
        let masBajo = pastillas.map { $0.y + $0.ry * 2.4 }.max() ?? todas.maxY
        var dy = (vista.height - b.height * s) / 2 - b.minY * s
        if b.height * s >= vista.height {
            dy = Self.entre(vista.height - seguro.bottom - 6 - masBajo * s, vista.height - b.maxY * s, -b.minY * s)
        }
        dy = Self.entre(dy, seguro.top - todas.minY * s, vista.height - seguro.bottom - todas.maxY * s)

        func aVista(_ r: CGRect) -> CGRect {
            CGRect(x: dx + r.minX * s, y: dy + r.minY * s, width: r.width * s, height: r.height * s)
        }
        imagen = CGRect(x: dx, y: dy, width: dibujo.ancho * s, height: dibujo.alto * s)
        piezas = [Trozo(origen: b, destino: aVista(b))]
        material = dibujo.plastico
        escalaMaterial = s
        let huecos = dibujo.huecos.map(aVista).sorted { $0.minX < $1.minX }
        colocacion = Pantallas3DS.colocarEn(huecos[0].insetBy(dx: 3, dy: 3), huecos[1].insetBy(dx: 3, dy: 3),
                                            cambiadas: cambiadas, forma: forma)
        cristales = colocacion.trozos.map(\.destino)
        vidrios = huecos
        teclas = dibujo.teclas.mapValues { t in
            SitioTecla(x: dx + t.x * s, y: dy + t.y * s, rx: t.rx * s, ry: t.ry * s)
        }
        // Los botones pequeños, debajo del juego
        let suelo = huecos.map(\.maxY).max() ?? vista.height
        let hueco = max(0, vista.height - seguro.bottom - suelo)
        let alto = min(36, max(24, hueco - 12))
        libre = CGRect(x: (huecos[0].minX + huecos[1].maxX) / 2 - 84, y: suelo + max(0, hueco - alto) / 2, width: 168, height: alto)
        if let l = Carcasas.libresPropios["\(dibujo.familia)-\(dibujo.tema)"] {
            libre = CGRect(x: imagen.minX + l.minX * imagen.width, y: imagen.minY + l.minY * imagen.height,
                           width: l.width * imagen.width, height: l.height * imagen.height)
        }
    }

    /// GBA y Game Boy en horizontal, en los estilos sin dibujo propio (SplitLandscape en Android): el vertical se parte en dos
    /// mitades que van a los lados, con la cruceta y con A y B, y el juego queda en medio.
    private init(mitades dibujo: DibujoCarcasa, cuerpo b: CGRect, vista: CGSize, seguro: EdgeInsets, forma: FormaPantallas) {
        let medio = b.midX
        let aire = b.width * 0.035
        let deIzquierda = dibujo.teclas.filter { $0.value.x < medio }
        let deDerecha = dibujo.teclas.filter { $0.value.x >= medio }
        let finI = deIzquierda.values.map { $0.x + $0.rx }.max() ?? medio
        let inicioD = deDerecha.values.map { $0.x - $0.rx }.min() ?? medio
        // SELECT y START están muy juntos: si el aire no cabe, se corta justo entre los dos
        let entreLosDos = (finI + inicioD) / 2
        let corteI = min(finI + aire, max(entreLosDos, finI))
        let corteD = max(inicioD - aire, min(entreLosDos, inicioD))
        // Desde un poco por encima del botón más alto, y siempre por debajo de la pantalla
        let techo = max(dibujo.huecos[0].maxY + 4, (dibujo.teclas.values.map { $0.y - $0.ry }.min() ?? b.minY) - aire * 1.4)
        let mitadI = CGRect(x: b.minX, y: techo, width: corteI - b.minX, height: b.maxY - techo)
        let mitadD = CGRect(x: corteD, y: techo, width: b.maxX - corteD, height: b.maxY - techo)

        // Arriba se deja sitio para L y R, que no vienen en el dibujo
        let suelo = vista.height - seguro.bottom
        let altoLibre = suelo - seguro.top - 40
        let s = min(altoLibre / mitadI.height, vista.width * 0.29 / max(mitadI.width, mitadD.width))
        let izquierda = max(0, seguro.leading - Self.bajoIsla)
        let derecha = vista.width - max(0, seguro.trailing - Self.bajoIsla)
        let piezaI = CGRect(x: izquierda, y: suelo - mitadI.height * s, width: mitadI.width * s, height: mitadI.height * s)
        let piezaD = CGRect(x: derecha - mitadD.width * s, y: suelo - mitadD.height * s, width: mitadD.width * s, height: mitadD.height * s)
        piezas = [Trozo(origen: mitadI, destino: piezaI), Trozo(origen: mitadD, destino: piezaD)]
        enMitades = true

        // El dibujo entero, como si estuviera colocado como cada mitad (para recortar los botones)
        func lienzo(_ mitad: CGRect, _ pieza: CGRect) -> CGRect {
            CGRect(x: pieza.minX - mitad.minX * s, y: pieza.minY - mitad.minY * s, width: dibujo.ancho * s, height: dibujo.alto * s)
        }
        func llevar(_ p: SitioTecla, _ l: CGRect) -> SitioTecla {
            SitioTecla(x: l.minX + p.x * s, y: l.minY + p.y * s, rx: p.rx * s, ry: p.ry * s)
        }
        let lienzoI = lienzo(mitadI, piezaI)
        let lienzoD = lienzo(mitadD, piezaD)
        imagen = lienzoI
        teclas = deIzquierda.mapValues { llevar($0, lienzoI) }.merging(deDerecha.mapValues { llevar($0, lienzoD) }) { a, _ in a }
        lienzos = deDerecha.mapValues { _ in lienzoD }

        // El juego en medio, con sitio debajo para los botones pequeños
        let marco: CGFloat = 6
        let alto: CGFloat = 36
        let zona = CGRect(x: piezaI.maxX + 6, y: seguro.top + 6, width: max(0, piezaD.minX - piezaI.maxX - 12),
                          height: max(0, suelo - seguro.top - 12 - alto - 8))
        let juego = Pantallas3DS.encajar(zona.insetBy(dx: marco, dy: marco), forma.proporcionArriba)
        colocacion = Pantallas3DS.colocar(en: juego, tumbado: true, modo: .soloUna, cambiadas: false, forma: forma)
        cristales = colocacion.trozos.map(\.destino)
        let borde = juego.insetBy(dx: -marco, dy: -marco)
        vidrios = [borde]

        // Debajo del juego: velocidad y menú
        libre = CGRect(x: borde.midX - 64, y: borde.maxY + (suelo - borde.maxY - alto) / 2, width: 128, height: alto)
    }

    /// Entre dos topes; si se cruzan (por el redondeo o por falta de sitio), en medio de los dos.
    private static func entre(_ v: CGFloat, _ minimo: CGFloat, _ maximo: CGFloat) -> CGFloat {
        minimo <= maximo ? min(max(v, minimo), maximo) : (minimo + maximo) / 2
    }
}
