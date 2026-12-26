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

    /// Los sitios de las pantallas al cambiarlas. Si las dos se ven igual de grandes, cada una conserva su tamaño en el sitio de la otra.
    /// Si no, cada una toma el del sitio al que va.
    static func alReves(_ a: CGRect, _ b: CGRect) -> (CGRect, CGRect) {
        guard abs(a.height - b.height) <= a.height * 0.05 else { return (a, b) }
        if a.maxX <= b.midX {
            return (CGRect(x: a.minX, y: a.minY, width: b.width, height: a.height),
                    CGRect(x: b.maxX - a.width, y: b.minY, width: a.width, height: b.height))
        }
        return (CGRect(x: b.minX, y: a.minY, width: b.width, height: b.height),
                CGRect(x: a.minX, y: b.maxY - a.height, width: a.width, height: a.height))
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

/// Filas del dibujo que se hacen más altas o más bajas: dónde están en la imagen y dónde se usan.
struct FranjaDibujo: Equatable {
    let desde: ClosedRange<CGFloat>
    let hasta: ClosedRange<CGFloat>

    var aumento: CGFloat { (hasta.upperBound - hasta.lowerBound) / (desde.upperBound - desde.lowerBound) }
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
    /// Dónde va «emesoto.es» sin moverlo. No viene en el dibujo: lo pone la app (NombreCarcasa)
    var nombre: CGRect? = nil
    /// Lo que el nombre no puede tapar: altavoces, tornillos y luces
    var fijos: [CGRect] = []
    /// Cómo se estira la imagen antes de usarla (ver `ajustado`). Vacío: se usa tal cual
    var franjas: [FranjaDibujo] = []
    /// Los huecos y los marcos antes de estirarlo
    var huecosDibujados: [CGRect] = []
    var marcosDibujados: [PiezaDibujo] = []
    /// Para la 3DS con la pantalla de abajo en el sitio de la de arriba: no tienen la misma forma
    var cambiada = false
    var archivo: String { "\(familia)-\(tema)" }
    /// Con la que se guardan sus imágenes ya estiradas
    var clave: String { cambiada ? archivo + Self.marcaCambiada : archivo }
    private static let marcaCambiada = "#cambiada"
    /// El archivo de una `clave`
    static func archivo(_ clave: String) -> String { clave.replacingOccurrences(of: marcaCambiada, with: "") }
    var esBasica: Bool { tema == Carcasas.basica }
    /// De qué consola es
    var consola: Consola {
        if familia.hasPrefix("3ds") { return .tres }
        if familia.hasPrefix("nds") { return .ds }
        if familia.hasPrefix("psp") { return .psp }
        return familia.hasPrefix("gba") ? .gba : .gb
    }
    /// Con △ ○ ✕ □ en vez de X A B Y, en la básica
    var conFormas: Bool { familia.hasPrefix("psp") }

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

    /// Las pantallas de los dibujos que `ajustado` puede cambiar, de arriba abajo: ancho entre alto
    private static let proporciones: [String: [CGFloat]] = [
        "ndsvi": [4.0 / 3, 4.0 / 3], "ndsvga": [4.0 / 3, 4.0 / 3], "ndsvgb": [4.0 / 3, 4.0 / 3], "ndsv1": [4.0 / 3],
        "3dsvga": [5.0 / 3, 4.0 / 3], "3dsvgb": [5.0 / 3, 4.0 / 3], "3dsv1": [5.0 / 3],
    ]
    /// Más o menos lo que hay entre un hueco y su pantalla, en píxeles del dibujo
    private static let margenHueco: CGFloat = 5
    private static let margenLiso: CGFloat = 6
    /// L y R de la básica tienen una sombra alrededor
    private static let margenBasica: CGFloat = 20
    /// Cuánto se puede coger de la parte lisa
    private static let parteLisa: CGFloat = 0.75
    /// Dónde acaba la parte lisa en los dibujos con un logo o un personaje encima de los botones, que no se puede aplastar. 0: no hay
    private static let finLiso: [String: CGFloat] = [:]
    /// Dibujos con un panel oscuro alrededor de las pantallas que no está en Carcasas/fondo: los marcos se ajustan encima, tal como están
    static let conPanel: Set<String> = []

    /// El mismo dibujo con las pantallas más altas (CaseArt.fitted en Android). Muchos huecos se dibujaron más anchos que las pantallas de la
    /// consola, y el juego tenía franjas negras a los lados. La altura sale de la parte lisa que hay entre las pantallas y los botones, así que
    /// los botones no se mueven. Si no hay bastante, crecen lo que se pueda.
    /// - cambiadas: con las formas de las pantallas al revés. Entonces una se acorta, y le deja su sitio a la otra
    func ajustado(cambiadas: Bool = false) -> DibujoCarcasa {
        var igual = self
        igual.cambiada = cambiadas
        let arribaDel3DS: CGFloat = 5.0 / 3
        let abajoDel3DS: CGFloat = 4.0 / 3
        guard let normales = Self.proporciones[familia], huecos.count == normales.count, franjas.isEmpty,
              let arribaTeclas = teclas.values.map({ $0.y - $0.ry }).min() else { return igual }
        let suyas: [CGFloat] = cambiadas ? normales.map { $0 == arribaDel3DS ? abajoDel3DS : arribaDel3DS } : normales
        let orden = huecos.sorted { $0.minY < $1.minY }
        let m = Self.margenHueco
        let faltan: [CGFloat] = zip(orden, suyas).map { h, p in
            let falta: CGFloat = (h.width - m * 2) / p + m * 2 - h.height
            return cambiadas ? falta : max(0, falta)
        }
        let crecen: CGFloat = faltan.filter { $0 > 0 }.reduce(0, +)
        let menguan: CGFloat = faltan.filter { $0 < 0 }.reduce(0, +)
        let inicio = ((bordes.isEmpty ? huecos : bordes).map(\.maxY).max() ?? 0) + Self.margenLiso
        let fin = min(arribaTeclas - (esBasica ? Self.margenBasica : Self.margenLiso), Self.finLiso[archivo] ?? .greatestFiniteMagnitude)
        let sitio = (fin - inicio) * Self.parteLisa
        guard crecen - menguan >= 2, sitio > 0 else { return igual }
        let parte: CGFloat = crecen > 0 ? min(1, (sitio - menguan) / crecen) : 1

        var hechas: [FranjaDibujo] = []
        var desde: CGFloat = 0
        var hasta: CGFloat = 0
        func poner(_ limite: CGFloat, _ altura: CGFloat) {
            hechas.append(FranjaDibujo(desde: desde...limite, hasta: hasta...(hasta + altura)))
            desde = limite
            hasta += altura
        }
        for (h, falta) in zip(orden, faltan) {
            poner(h.minY, h.minY - desde)
            poner(h.maxY, h.height + (falta > 0 ? falta * parte : falta))
        }
        poner(inicio, inicio - desde)
        poner(fin, fin - hasta)
        poner(alto, alto - desde)

        func y(_ v: CGFloat) -> CGFloat {
            guard let f = hechas.first(where: { v <= $0.desde.upperBound }) ?? hechas.last else { return v }
            return f.hasta.lowerBound + (v - f.desde.lowerBound) * f.aumento
        }
        func mover(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: y(r.minY), width: r.width, height: y(r.maxY) - y(r.minY)) }
        return DibujoCarcasa(familia: familia, tema: tema, ancho: ancho, alto: alto, huecos: huecos.map(mover), teclas: teclas, cuerpo: cuerpo,
                             piezas: piezas, marcos: marcos.map { PiezaDibujo(hoja: $0.hoja, sitio: mover($0.sitio)) }, bordes: bordes.map(mover),
                             cruz: cruz, tapa: tapa, nombre: nombre.map { $0.offsetBy(dx: 0, dy: y($0.midY) - $0.midY) }, fijos: fijos.map(mover),
                             franjas: hechas, huecosDibujados: huecos, marcosDibujados: marcos, cambiada: cambiadas)
    }

    /// El marco de una pantalla, cortado donde empieza y donde acaba su hueco si el dibujo está estirado, para que tenga el mismo grosor
    /// que en el dibujo (CaseArt.frameParts en Android).
    func partesMarco(_ i: Int) -> [PiezaDibujo] {
        guard marcos.indices.contains(i) else { return [] }
        let marco = marcos[i]
        guard huecos.indices.contains(i), huecosDibujados.indices.contains(i), marcosDibujados.indices.contains(i) else { return [marco] }
        let h = marco.hoja
        let s = marco.sitio
        let hueco = huecos[i]
        let corte1: CGFloat = h.minY + (huecosDibujados[i].minY - marcosDibujados[i].sitio.minY).rounded()
        let corte2: CGFloat = h.minY + (huecosDibujados[i].maxY - marcosDibujados[i].sitio.minY).rounded()
        guard corte1 > h.minY, corte2 > corte1, corte2 < h.maxY else { return [marco] }
        func parte(_ a: CGFloat, _ b: CGFloat, _ desde: CGFloat, _ hasta: CGFloat) -> PiezaDibujo {
            PiezaDibujo(hoja: CGRect(x: h.minX, y: a, width: h.width, height: b - a),
                        sitio: CGRect(x: s.minX, y: desde, width: s.width, height: hasta - desde))
        }
        return [parte(h.minY, corte1, s.minY, hueco.minY), parte(corte1, corte2, hueco.minY, hueco.maxY), parte(corte2, h.maxY, hueco.maxY, s.maxY)]
    }

    /// Una imagen con la forma del dibujo, con las pantallas donde las dejó `ajustado`.
    func estirar(_ imagen: UIImage) -> UIImage {
        guard !franjas.isEmpty else { return imagen }
        let tamano = CGSize(width: imagen.size.width * imagen.scale, height: imagen.size.height * imagen.scale)
        let k = tamano.height / alto
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        formato.opaque = false
        return UIGraphicsImageRenderer(size: tamano, format: formato).image { lienzo in
            let ctx = lienzo.cgContext
            ctx.interpolationQuality = .high
            for f in franjas {
                let arriba = (f.hasta.lowerBound * k).rounded()
                let abajo = (f.hasta.upperBound * k).rounded()
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: arriba, width: tamano.width, height: abajo - arriba))
                // La imagen entera cada vez, para que las filas de los dos lados de un corte se mezclen igual
                imagen.draw(in: CGRect(x: 0, y: (f.hasta.lowerBound - f.desde.lowerBound * f.aumento) * k,
                                       width: tamano.width, height: tamano.height * f.aumento))
                ctx.restoreGState()
            }
        }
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
        return [
            // Debajo del nombre de la app, que está donde van siempre
            "gbav-base": alto(305, 795, 414, 60),
            // Entre L y R, que están más abajo que en las otras para que quepan las pantallas enteras
            "ndsvga-base": alto(301, 901, 422, 84), "ndsvgb-base": alto(301, 901, 422, 84), "ndsv1-base": alto(301, 598, 422, 84),
            "3dsv-base": alto(305, 850, 414, 80), "3dsvgb-base": alto(305, 816, 414, 84),
            // Encima de las pantallas: debajo están los altavoces
            "ndsh-base": ancho(540, 195, 456, 105),
        ]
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
            let tag: [CGFloat]?
            let solid: [[CGFloat]]?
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

    static let dibujos: [DibujoCarcasa] = originales.map { $0.ajustado() }

    /// Los de la 3DS para cuando se cambian sus pantallas de sitio
    private static let cambiados = Dictionary(originales.filter { $0.familia.hasPrefix("3ds") }.map { ($0.archivo, $0.ajustado(cambiadas: true)) },
                                              uniquingKeysWith: { a, _ in a })

    /// Como están dibujadas
    private static let originales: [DibujoCarcasa] = (indice?.cases ?? []).compactMap { c in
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
        let nombre = c.tag.flatMap { $0.count == 4 ? SitioTecla(x: $0[0], y: $0[1], rx: $0[2], ry: $0[3]).rect : nil }
        let fijos = (c.solid ?? []).filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2] - $0[0], height: $0[3] - $0[1]) }
        return DibujoCarcasa(familia: c.family, tema: c.theme, ancho: c.w, alto: c.h, huecos: huecos, teclas: teclas,
                             cuerpo: cuerpo, piezas: piezas, marcos: (c.frames ?? []).compactMap(pieza), bordes: bordes, cruz: cruz, tapa: tapa,
                             nombre: nombre, fijos: fijos)
    }
    private static let estirados = Dictionary((dibujos + cambiados.values).filter { !$0.franjas.isEmpty }.map { ($0.clave, $0) }, uniquingKeysWith: { a, _ in a })

    /// La imagen de un dibujo, o de su borde, con las pantallas en su sitio. La básica no: se estira después de pintarla.
    static func estirar(_ imagen: UIImage, _ clave: String, carpeta: String) -> UIImage {
        guard seEstira(carpeta), let dibujo = estirados[clave], !dibujo.esBasica else { return imagen }
        return dibujo.estirar(imagen)
    }

    /// Lo que va encima del dibujo se estira como él. Las piezas se usan siempre como están dibujadas
    static func seEstira(_ carpeta: String) -> Bool { ["Carcasas", "Carcasas/fondo", "Carcasas/borde"].contains(carpeta) }

    static let temas: [TemaCarcasa] = (indice?.themes ?? []).map { TemaCarcasa(id: $0.id, es: $0.es, en: $0.en) }

    /// Los estilos que se ofrecen. Los demás no van en la app: están guardados en emesoto, en arte/carcasas-guardadas.
    static let ofrecidos: Set<String> = ["clasica", "abismo", "cosmos", "neon", "ola", "cristal", "lima", "sakura"]

    /// Dibujados con un borde con brillo alrededor. Se les quita con Carcasas/borde, porque la app lo pone en el filo del móvil (BordeCarcasa)
    static let conBorde: Set<String> = []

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

    /// El dibujo de una `clave`
    static func deClave(_ clave: String) -> DibujoCarcasa? {
        dibujos.first { $0.clave == clave } ?? cambiados.values.first { $0.clave == clave }
    }

    /// La carcasa de ese modo, si la hay.
    /// - cambiadas: si las pantallas están cambiadas de sitio
    static func dibujo(tema: String, tumbado: Bool, modo: ModoPantallas, consola: Consola = .tres, cambiadas: Bool = false) -> DibujoCarcasa? {
        let familia = consola.familia(tumbado: tumbado, modo: modo)
        guard libres[familia] != nil else { return nil }
        if cambiadas, let suyo = cambiados["\(familia)-\(tema)"] { return suyo }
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
    /// Solo se han ajustado los marcos a la forma de las pantallas: a mano no se ha movido nada
    var ajustada = false
    /// Las pantallas antes de moverlas, si se ha movido alguna. Sus marcos van con ellas
    var pantallasDelDibujo: [CGRect]?
    /// Se ha encogido para apartarlo de la cámara: su fondo se estira hasta los filos, también en la básica
    var estirada = false
    /// Los botones que la persona no quiere ver
    var ocultas: Set<TeclaCarcasa> = []

    /// El borde puede ir en los dibujos que llenan la vista, no en los partidos.
    var llenaLaVista: Bool { !enMitades && piezas.count < 2 }

    /// Hasta dónde se estira el fondo, si el dibujo no llega a todos los filos de la vista.
    func sitioFondo(_ tamano: CGSize) -> CGRect? {
        let vista = CGRect(origin: .zero, size: tamano)
        return llenaLaVista && !imagen.insetBy(dx: -0.5, dy: -0.5).contains(vista) ? imagen.union(vista) : nil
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

        /// Los huecos enteros, en el orden de las pantallas
        let cajas: [CGRect]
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
            cajas = [a, b]
            let (sitioA, sitioB) = cambiadas ? Pantallas3DS.alReves(a, b) : (a, b)
            colocacion = Pantallas3DS.colocarEn(sitioA, sitioB, cambiadas: cambiadas)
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
                cajas = [huecos[0].insetBy(dx: 3, dy: 3), huecos[1].insetBy(dx: 3, dy: 3)]
                let (sitioA, sitioB) = cambiadas ? Pantallas3DS.alReves(cajas[0], cajas[1]) : (cajas[0], cajas[1])
                colocacion = Pantallas3DS.colocarEn(sitioA, sitioB, cambiadas: cambiadas, forma: forma)
            } else {
                let hueco = (huecos.first ?? CGRect(origin: .zero, size: vista)).insetBy(dx: 3, dy: 3)
                cajas = [hueco]
                let prop = cambiadas ? forma.proporcionAbajo : forma.proporcionArriba
                colocacion = Pantallas3DS.colocar(en: Pantallas3DS.encajar(hueco, prop), tumbado: true, modo: .soloUna,
                                                  cambiadas: cambiadas, forma: forma)
            }
        }
        cristales = colocacion.trozos.map(\.destino)
        // Si un hueco no tiene la forma de su pantalla, el marco toma la de ella: así no queda nada negro alrededor del juego
        if cajas.count == cristales.count, zip(cajas, cristales).contains(where: { abs($0.width - $1.width) >= 3 || abs($0.height - $1.height) >= 3 }) {
            pantallasDelDibujo = cajas
            movida = true
            ajustada = true
            vidrios = cristales.map { $0.insetBy(dx: -5, dy: -5) }
        }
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

    /// En vertical, saca los botones de la franja de abajo, donde iOS toma cualquier toque por el gesto de cerrar la app.
    /// Los que quedan justo encima suben lo que haga falta para no juntarse. Se dibujan aparte, como los que se mueven a mano.
    mutating func subirBotones(vista: CGSize, seguro: EdgeInsets) {
        guard vista.height > vista.width, seguro.bottom > 0 else { return }
        let suelo = vista.height - seguro.bottom
        // X, Y, A y B suben juntos, para que no pierdan su forma, y los de la fila de abajo también
        var caras = teclas.keys.filter(\.esCara)
        // Y la cruceta con ellos, si está a su altura
        if let cruz = teclas[.DPAD], !caras.isEmpty,
           abs(caras.compactMap { teclas[$0]?.y }.reduce(0, +) / CGFloat(caras.count) - cruz.y) < 6 { caras.append(.DPAD) }
        let pastillas = teclas.keys.filter { $0 == .SELECT || $0 == .HOME || $0 == .START }
        let enFila = Set(pastillas.compactMap { teclas[$0]?.y.rounded() }).count == 1
        var grupos: [[TeclaCarcasa]] = [caras] + (enFila ? [pastillas] : pastillas.map { [$0] })
        grupos += teclas.keys.filter { !caras.contains($0) && !pastillas.contains($0) }.map { [$0] }
        grupos = grupos.filter { !$0.isEmpty }

        let antes = teclas
        var subidas = [CGFloat](repeating: 0, count: grupos.count)
        func bajo(_ g: [TeclaCarcasa]) -> CGFloat { g.compactMap { antes[$0]?.rect.maxY }.max() ?? 0 }
        let orden = grupos.indices.sorted { bajo(grupos[$0]) > bajo(grupos[$1]) }
        for i in orden { subidas[i] = max(0, bajo(grupos[i]) - suelo) }
        guard subidas.contains(where: { $0 > 0 }) else { return }
        for (n, i) in orden.enumerated() where subidas[i] > 0 {
            for j in orden.dropFirst(n + 1) {
                for t in grupos[i] {
                    for u in grupos[j] {
                        guard let abajo = antes[t]?.rect, let arriba = antes[u]?.rect, arriba.midY < abajo.midY,
                              arriba.minX < abajo.maxX, arriba.maxX > abajo.minX else { continue }
                        let hueco = abajo.minY - arriba.maxY
                        subidas[j] = max(subidas[j], subidas[i] - hueco + min(hueco, Self.entreBotones))
                    }
                }
            }
        }
        for (i, grupo) in grupos.enumerated() where subidas[i] > 0 {
            for t in grupo {
                guard let s = antes[t] else { continue }
                teclas[t] = SitioTecla(x: s.x, y: s.y - subidas[i], rx: s.rx, ry: s.ry)
                lienzos[t] = (lienzos[t] ?? imagen).offsetBy(dx: 0, dy: -subidas[i])
            }
        }
        movida = true
        ajustada = false
    }

    /// Con el móvil tumbado, encoge todo hacia el filo contrario a la cámara, lo justo para que no tape botones ni pantallas.
    mutating func apartarDeCamara(vista: CGSize, seguro: EdgeInsets, consola: Consola) {
        let camaras = NombreCarcasa.camaras(vista, seguro).map { $0.insetBy(dx: -Self.juntoACamara, dy: -Self.juntoACamara) }
        guard vista.width > vista.height, let primera = camaras.first else { return }
        // Sin saber en qué lado está, hacia el centro
        let filo: CGFloat = camaras.count > 1 ? vista.width / 2 : (primera.midX < vista.width / 2 ? vista.width : 0)
        let ancla = CGPoint(x: filo, y: vista.height / 2)
        var k: CGFloat = 1
        while k >= Self.masEncogido {
            let plan = k == 1 ? self : encogido(k, hacia: ancla)
            var todo = plan.teclas.values.map(\.rect)
            todo += MandosCarcasa.extras(plan.teclas, consola: consola).values
            todo += BotonPequeno.sitios(consola, en: plan.libre).values
            todo += plan.cristales
            if !todo.contains(where: { r in camaras.contains { $0.intersects(r) } }) {
                if k < 1 { self = plan }
                return
            }
            k -= 0.0025
        }
    }

    /// Lo que queda por lo menos entre la cámara y lo demás
    private static let juntoACamara: CGFloat = 1
    private static let masEncogido: CGFloat = 0.85

    private func encogido(_ k: CGFloat, hacia p: CGPoint) -> PlanCarcasa {
        func mover(_ r: CGRect) -> CGRect {
            CGRect(x: p.x + (r.minX - p.x) * k, y: p.y + (r.minY - p.y) * k, width: r.width * k, height: r.height * k)
        }
        var plan = self
        plan.imagen = mover(imagen)
        for i in colocacion.trozos.indices { plan.colocacion.trozos[i].destino = mover(colocacion.trozos[i].destino) }
        plan.colocacion.tactil = colocacion.tactil.map(mover)
        plan.cristales = cristales.map(mover)
        plan.vidrios = vidrios.map(mover)
        plan.pantallasDelDibujo = pantallasDelDibujo?.map(mover)
        for i in piezas.indices { plan.piezas[i].destino = mover(piezas[i].destino) }
        plan.escalaMaterial = escalaMaterial * k
        plan.libre = mover(libre)
        plan.lienzos = lienzos.mapValues(mover)
        plan.teclas = teclas.mapValues { s in
            SitioTecla(x: p.x + (s.x - p.x) * k, y: p.y + (s.y - p.y) * k, rx: s.rx * k, ry: s.ry * k)
        }
        // Los botones y los marcos se dibujan aparte del fondo estirado
        plan.movida = true
        plan.ajustada = false
        plan.estirada = true
        return plan
    }

    /// Lo que queda por lo menos entre dos botones al subirlos
    private static let entreBotones: CGFloat = 8

    /// Entre dos topes; si se cruzan (por el redondeo o por falta de sitio), en medio de los dos.
    private static func entre(_ v: CGFloat, _ minimo: CGFloat, _ maximo: CGFloat) -> CGFloat {
        minimo <= maximo ? min(max(v, minimo), maximo) : (minimo + maximo) / 2
    }
}
