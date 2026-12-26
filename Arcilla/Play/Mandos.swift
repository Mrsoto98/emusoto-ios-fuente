import SwiftUI
import UIKit

// MARK: - Sin carcasa

/// Las piezas que se pueden mover y agrandar a mano.
enum PiezaMando: String, CaseIterable {
    case gatilloL, gatilloR, palanca, cruceta, diamante, cstick, sistema

    var nombre: String {
        switch self {
        case .gatilloL: String(localized: "L y ZL")
        case .gatilloR: String(localized: "R y ZR")
        case .palanca: String(localized: "Palanca")
        case .cruceta: String(localized: "Cruceta")
        case .diamante: String(localized: "A B X Y")
        case .cstick: String(localized: "C-Stick")
        case .sistema: String(localized: "SELECT, HOME y START")
        }
    }

    /// Las que cambian de lado con «Cambiar de lado»
    var cambiaDeLado: Bool { [.palanca, .cruceta, .diamante, .cstick].contains(self) }

    /// Los botones de las que llevan varios. Se mueven juntos, pero cada uno se puede ocultar
    func partes(_ consola: Consola, conZ: Bool) -> [(boton: EmuBoton, nombre: String)] {
        var todas: [(boton: EmuBoton, nombre: String)] = []
        func anadir(_ boton: EmuBoton, _ nombre: String) { todas.append((boton: boton, nombre: nombre)) }
        let formas = consola.conSimbolos
        switch self {
        case .gatilloL:
            if conZ { anadir(.zl, "ZL") }
            anadir(.l, "L")
        case .gatilloR:
            anadir(.r, "R")
            if conZ { anadir(.zr, "ZR") }
        case .diamante:
            // La GBA y la Game Boy solo tienen A y B
            if !consola.unica || formas {
                anadir(.x, formas ? "△" : "X")
                anadir(.y, formas ? "□" : "Y")
            }
            anadir(.a, formas ? "○" : "A")
            anadir(.b, formas ? "✕" : "B")
        case .sistema:
            anadir(.select, "SELECT")
            if consola.conHome { anadir(.home, "HOME") }
            anadir(.start, "START")
        case .palanca, .cruceta, .cstick: break
        }
        return todas
    }
}

/// Dónde se ha dejado una pieza y cuánto se ha agrandado. Vale para todas las carcasas de la consola.
struct AjusteMando: Codable, Equatable {
    /// Su centro, en fracción de la vista: así queda en el mismo sitio aunque se cambie de carcasa. nil: sin mover
    var x: Double?
    var y: Double?
    /// Su ancho, en fracción del de la vista, porque cada carcasa los dibuja de un tamaño. nil: el del dibujo por `escala`
    var ancho: Double?
    /// Lo de las versiones anteriores: cuánto se movió desde su sitio en el dibujo, en fracción de la zona de botones
    var dx: Double = 0
    var dy: Double = 0
    var escala: Double = 1
    /// Solo en los botones que pinta la app: su color y su estilo (EstiloArte). nil: como los demás
    var color: UInt32?
    var estilo: String?
    /// No se ve ni se puede pulsar al jugar. Al colocar se ve difuminado
    var oculto: Bool?
    /// En las piezas de varios botones, los que no se ven (EmuBoton)
    var partesOcultas: [Int]?

    var estaOculto: Bool { oculto == true }
    var aspecto: AspectoPieza { AspectoPieza(color: color, estilo: estilo.flatMap(EstiloArte.init(rawValue:))) }

    /// De vuelta a su sitio y a su tamaño, pero con su color y su forma
    var enSuSitio: AjusteMando { AjusteMando(color: color, estilo: estilo, oculto: oculto, partesOcultas: partesOcultas) }

    /// Como al principio, pero los ocultos siguen ocultos
    var soloOculto: AjusteMando { AjusteMando(oculto: oculto, partesOcultas: partesOcultas) }

    /// Cuánto se ve un botón oculto al colocarlo
    static let difuminado = 0.25
}

/// Los botones ocultos de una pieza que lleva varios.
struct PartesOcultas: Equatable {
    var botones: Set<Int> = []
    /// Al colocar se ven difuminados
    var seVen = false
}

private struct ClavePartesOcultas: EnvironmentKey {
    static let defaultValue = PartesOcultas()
}

extension EnvironmentValues {
    var partesOcultas: PartesOcultas {
        get { self[ClavePartesOcultas.self] }
        set { self[ClavePartesOcultas.self] = newValue }
    }
}

private struct ParteDePieza: ViewModifier {
    let boton: EmuBoton
    @Environment(\.partesOcultas) private var ocultas

    func body(content: Content) -> some View {
        let oculta = ocultas.botones.contains(boton.rawValue)
        content
            .opacity(oculta ? (ocultas.seVen ? AjusteMando.difuminado : 0) : 1)
            .allowsHitTesting(!oculta)
            .accessibilityHidden(oculta && !ocultas.seVen)
    }
}

private extension View {
    /// Uno de los botones de una pieza que lleva varios: guarda su hueco aunque esté oculto
    func parte(_ boton: EmuBoton) -> some View { modifier(ParteDePieza(boton: boton)) }
}

/// El color y el estilo elegidos para un botón suelto. nil: los de la consola
struct AspectoPieza: Equatable {
    var color: UInt32?
    var estilo: EstiloArte?
}

private struct ClaveAspectoPieza: EnvironmentKey {
    static let defaultValue = AspectoPieza()
}

extension EnvironmentValues {
    var aspectoPieza: AspectoPieza {
        get { self[ClaveAspectoPieza.self] }
        set { self[ClaveAspectoPieza.self] = newValue }
    }
}

enum AjustesMandos {
    static func clave(_ tumbado: Bool) -> String { tumbado ? "mandosH" : "mandosV" }

    static func leer(_ datos: Data) -> [String: AjusteMando] {
        (try? JSONDecoder().decode([String: AjusteMando].self, from: datos)) ?? [:]
    }

    /// Pasa lo guardado por versiones anteriores a una colocación para cada modo de pantallas.
    static func separarModos() {
        for clave in [clave(false), clave(true)] {
            guard let datos = UserDefaults.standard.data(forKey: clave) else { continue }
            let antes = leer(datos)
            let ahora = ClaveAjuste.porModos(antes)
            if ahora != antes { UserDefaults.standard.set(Self.datos(ahora), forKey: clave) }
        }
    }

    static func datos(_ ajustes: [String: AjusteMando]) -> Data {
        (try? JSONEncoder().encode(ajustes)) ?? Data()
    }
}

/// Botones táctiles dibujados por la app, para los modos sin carcasa.
struct Mandos: View {
    let zona: CGRect
    let tumbado: Bool
    var consola: Consola = .tres
    /// Cada modo de pantallas tiene sus botones en su sitio
    var modo: ModoPantallas = .iguales
    /// HOME abre el menú, se toque o se mantenga
    var alMenu: (() -> Void)?
    /// Lo movido y agrandado a mano
    var ajustes: [String: AjusteMando] = [:]
    var tamano = 1.0
    var cambiado = false
    /// Los que este juego no usa y se han ocultado
    var ocultos: Set<BotonesSinUsar.Boton> = []
    /// Mientras se colocan, los quitados se ven medio transparentes para poder volver a ponerlos
    var colocando = false
    var seguro = EdgeInsets()

    /// Dónde va cada pieza: donde iría sin tocarla y donde está.
    func marcos(en vista: CGSize) -> [PiezaMando: (base: CGRect, ahora: CGRect)] {
        guard zona.width > 0, zona.height > 0 else { return [:] }
        let limites = CGRect(origin: .zero, size: vista)
        return (tumbado ? horizontal(zona) : vertical(zona)).reduce(into: [:]) { todo, par in
            var r = par.value
            if cambiado && par.key.cambiaDeLado { r.origin.x = zona.midX * 2 - r.midX - r.width / 2 }
            r = r.insetBy(dx: r.width * (1 - tamano) / 2, dy: r.height * (1 - tamano) / 2)
            let a = ajustes[ClaveAjuste.pieza(par.key, consola, modo)] ?? AjusteMando()
            todo[par.key] = (r, AjusteMando.aLaVista(a.aplicar(r, unidad: zona.size, limites: limites), vista: vista, seguro: seguro))
        }
    }

    var body: some View {
        GeometryReader { g in
            let sitios = marcos(en: g.size)
            ZStack(alignment: .topLeading) {
                ForEach(PiezaMando.allCases, id: \.self) { p in
                    let a = ajustes[ClaveAjuste.pieza(p, consola, modo)] ?? AjusteMando()
                    if let r = sitios[p]?.ahora, colocando || !a.estaOculto {
                        vista(p)
                            .environment(\.aspectoPieza, a.aspecto)
                            .environment(\.partesOcultas, PartesOcultas(botones: Set(a.partesOcultas ?? []), seVen: colocando))
                            .opacity(a.estaOculto ? AjusteMando.difuminado : 1)
                            .frame(width: r.width, height: r.height)
                            .offset(x: r.minX, y: r.minY)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func vista(_ p: PiezaMando) -> some View {
        switch p {
        case .gatilloL: Gatillos(izquierda: true, conZ: consola.conZ && !ocultos.contains(.zl))
        case .gatilloR: Gatillos(izquierda: false, conZ: consola.conZ && !ocultos.contains(.zr))
        case .palanca: Palanca()
        case .cruceta: Cruceta()
        case .diamante: Diamante(soloAB: consola.unica && !consola.conSimbolos, simbolos: consola.conSimbolos)
        case .cstick: if !ocultos.contains(.cstick) { Palanca(derecha: true) }
        case .sistema: Sistema(vertical: tumbado, consola: consola, alMenu: alMenu)
        }
    }

    /// La Game Boy no tiene L ni R
    private func sinLR(_ d: [PiezaMando: CGRect]) -> [PiezaMando: CGRect] {
        consola.tieneLR ? d : d.filter { $0.key != .gatilloL && $0.key != .gatilloR }
    }

    // Vertical: gatillos arriba, palanca y cruceta a la izquierda, ABXY y C-Stick a la derecha, SELECT/HOME/START abajo
    private func vertical(_ z: CGRect) -> [PiezaMando: CGRect] {
        let lado = min(z.width * 0.42, z.height * 0.55)
        let palanca = min(lado * 0.78, 124)
        let cruz = min(lado * 0.62, 104)
        let abxy = min(lado * 0.95, 150)
        let cx = z.maxX - 16 - abxy / 2
        let cy = z.minY + 50 + abxy / 2
        let px = z.minX + 16 + palanca / 2
        if consola.conPalanca && !consola.conZ {
            // PSP: la cruceta arriba, que es lo que más se usa, y la palanca debajo
            let grande = min(lado * 0.78, 124)
            let pequena = min(lado * 0.62, 100)
            let x = z.minX + 16 + grande / 2
            return [
                .gatilloL: CGRect(x: z.minX + 12, y: z.minY + 4, width: 120, height: 34),
                .gatilloR: CGRect(x: z.maxX - 132, y: z.minY + 4, width: 120, height: 34),
                .cruceta: cuadrado(x, z.minY + 46 + grande / 2, grande),
                .palanca: cuadrado(x, z.minY + 54 + grande + pequena / 2, pequena),
                .diamante: cuadrado(cx, cy, abxy),
                .sistema: CGRect(x: z.midX - 105, y: z.maxY - 44, width: 210, height: 34),
            ]
        }
        if !consola.conPalanca {
            // La DS no tiene palanca: la cruceta grande a la altura de A B X Y
            let cruzDS = min(lado * 0.82, 136)
            return sinLR([
                .gatilloL: CGRect(x: z.minX + 12, y: z.minY + 4, width: 120, height: 34),
                .gatilloR: CGRect(x: z.maxX - 132, y: z.minY + 4, width: 120, height: 34),
                .cruceta: cuadrado(z.minX + 16 + cruzDS / 2, cy, cruzDS),
                .diamante: cuadrado(cx, cy, abxy),
                .sistema: CGRect(x: z.midX - 75, y: z.maxY - 44, width: 150, height: 34),
            ])
        }
        return [
            .gatilloL: CGRect(x: z.minX + 12, y: z.minY + 4, width: 120, height: 34),
            .gatilloR: CGRect(x: z.maxX - 132, y: z.minY + 4, width: 120, height: 34),
            .palanca: cuadrado(px, z.minY + 46 + palanca / 2, palanca),
            .cruceta: cuadrado(px, z.minY + 54 + palanca + cruz / 2, cruz),
            .diamante: cuadrado(cx, cy, abxy),
            .cstick: cuadrado(cx - abxy * 0.12, cy + abxy / 2 + 30, 44),
            .sistema: CGRect(x: z.midX - 105, y: z.maxY - 44, width: 210, height: 34),
        ]
    }

    // Horizontal: una columna a cada lado de las pantallas
    private func horizontal(_ z: CGRect) -> [PiezaMando: CGRect] {
        let palanca: CGFloat = 104
        let cruz: CGFloat = 88
        let abxy: CGFloat = 126
        let izq = z.minX + 18
        let der = z.maxX - 18
        if consola.conPalanca && !consola.conZ {
            return [
                .gatilloL: CGRect(x: izq, y: z.minY + 8, width: 112, height: 32),
                .gatilloR: CGRect(x: der - 112, y: z.minY + 8, width: 112, height: 32),
                .cruceta: cuadrado(izq + palanca / 2, z.midY - 36, palanca),
                .palanca: cuadrado(izq + palanca / 2, z.maxY - 14 - cruz / 2, cruz),
                .diamante: cuadrado(der - abxy / 2, z.midY - 30, abxy),
                .sistema: CGRect(x: der - 72, y: z.maxY - 112, width: 72, height: 106),
            ]
        }
        if !consola.conPalanca {
            return sinLR([
                .gatilloL: CGRect(x: izq, y: z.minY + 8, width: 112, height: 32),
                .gatilloR: CGRect(x: der - 112, y: z.minY + 8, width: 112, height: 32),
                .cruceta: cuadrado(izq + palanca / 2, z.midY, 112),
                .diamante: cuadrado(der - abxy / 2, z.midY - 30, abxy),
                .sistema: CGRect(x: der - 72, y: z.maxY - 76, width: 72, height: 70),
            ])
        }
        return [
            .gatilloL: CGRect(x: izq, y: z.minY + 8, width: 112, height: 32),
            .gatilloR: CGRect(x: der - 112, y: z.minY + 8, width: 112, height: 32),
            .palanca: cuadrado(izq + palanca / 2, z.midY - 36, palanca),
            .cruceta: cuadrado(izq + palanca / 2, z.maxY - 14 - cruz / 2, cruz),
            .diamante: cuadrado(der - abxy / 2, z.midY - 30, abxy),
            .cstick: cuadrado(der - abxy / 2 - 30, z.midY + abxy / 2, 40),
            .sistema: CGRect(x: der - 72, y: z.maxY - 112, width: 72, height: 106),
        ]
    }

    private func cuadrado(_ x: CGFloat, _ y: CGFloat, _ lado: CGFloat) -> CGRect {
        CGRect(x: x - lado / 2, y: y - lado / 2, width: lado, height: lado)
    }
}

// MARK: - Con carcasa

/// Los botones de la carcasa ya están dibujados: se recorta cada uno del dibujo para que se hunda al pulsarlo,
/// y la palanca se mueve con el dedo. ZL, ZR y el C-Stick no vienen en el dibujo: los pone la app (como en Android).
struct MandosCarcasa: View {
    let teclas: [TeclaCarcasa: SitioTecla]
    /// El dibujo de la carcasa y dónde está en la vista
    var imagen: UIImage?
    var lienzo: CGRect = .zero
    /// Botones con el dibujo en otro sitio (carcasa partida en mitades)
    var lienzos: [TeclaCarcasa: CGRect] = [:]
    /// Los que no vienen en el dibujo
    var extras: [ExtraCarcasa: CGRect] = [:]
    var consola: Consola = .tres
    var ocultos: Set<BotonesSinUsar.Boton> = []
    /// De quién es la imagen, para saber dónde tiene la cruz
    var dibujo: DibujoCarcasa?
    /// Si la imagen trae solo los botones, la carcasa con su plástico
    var carcasaEntera: UIImage?
    var modo: ModoPantallas = .iguales
    var ajustes: [String: AjusteMando] = [:]
    var colocando = false
    var alMenu: (() -> Void)?

    private func recorte(_ t: TeclaCarcasa, _ s: SitioTecla, marco: CGRect) -> RecorteCarcasa? {
        guard let imagen else { return nil }
        return RecorteCarcasa(imagen: imagen, lienzo: lienzos[t] ?? lienzo, pieza: s.rect, marco: marco)
    }

    /// La cruz de la cruceta, o la tapa de la palanca, donde está ahora. `marco`: la zona de toque.
    private func dibujada(_ t: TeclaCarcasa, _ marco: CGRect) -> CrucetaDibujada? {
        guard let imagen, let dibujo, let cruz = t == .STICK ? dibujo.tapa : dibujo.cruz, dibujo.ancho > 0 else { return nil }
        let todo = (lienzos[t] ?? lienzo).offsetBy(dx: -marco.minX, dy: -marco.minY)
        let k = todo.width / dibujo.ancho
        return CrucetaDibujada(imagen: imagen, lienzo: todo, cruz: CruzCarcasa(x: todo.minX + cruz.x * k, y: todo.minY + cruz.y * k,
                                                                             largo: cruz.largo * k, ancho: cruz.ancho * k, redonda: cruz.redonda),
                               entera: carcasaEntera)
    }

    private static let botones: [(TeclaCarcasa, EmuBoton)] = [
        (.A, .a), (.B, .b), (.X, .x), (.Y, .y), (.L, .l), (.R, .r),
        (.START, .start), (.SELECT, .select), (.HOME, .home),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.botones.indices, id: \.self) { i in
                let par = Self.botones[i]
                if let s = teclas[par.0] {
                    let redondo = abs(s.rx - s.ry) < 1
                    let margen: CGFloat = redondo ? 6 : 4
                    // Zona de toque algo más grande que el dibujo
                    let marco = CGRect(x: s.x - s.rx - margen, y: s.y - s.ry - margen, width: (s.rx + margen) * 2, height: (s.ry + margen) * 2)
                    BotonTactil(texto: "", boton: par.1.rawValue,
                                forma: redondo ? AnyShape(Circle()) : AnyShape(Capsule()), invisible: true,
                                recorte: recorte(par.0, s, marco: marco),
                                alTocar: par.0 == consola.teclaMenu ? alMenu : nil, soloTocar: par.0 == .HOME)
                        .posicion(x: marco.minX, y: marco.minY, ancho: marco.width, alto: marco.height)
                }
            }
            if let s = teclas[.DPAD] {
                let lado = max(s.rx, s.ry) * 2.1
                let marco = CGRect(x: s.x - lado / 2, y: s.y - lado / 2, width: lado, height: lado)
                Cruceta(invisible: true, dibujada: dibujada(.DPAD, marco))
                    .posicion(centroX: s.x, centroY: s.y, lado: lado)
            }
            if let s = teclas[.STICK] {
                let lado = max(s.rx, s.ry) * 2.3
                let marco = CGRect(x: s.x - lado / 2, y: s.y - lado / 2, width: lado, height: lado)
                Palanca(invisible: true, dibujada: dibujada(.STICK, marco))
                    .posicion(centroX: s.x, centroY: s.y, lado: lado)
            }
            ForEach(ExtraCarcasa.allCases, id: \.self) { e in
                let a = ajustes[ClaveAjuste.extra(e, consola, modo)] ?? AjusteMando()
                if let r = extras[e], colocando || !a.estaOculto {
                    extra(e)
                        .environment(\.aspectoPieza, a.aspecto)
                        .opacity(a.estaOculto ? AjusteMando.difuminado : 1)
                        .posicion(x: r.minX, y: r.minY, ancho: r.width, alto: r.height)
                }
            }
        }
    }

    @ViewBuilder
    private func extra(_ e: ExtraCarcasa) -> some View {
        switch e {
        case .gatilloL: BotonTactil(texto: "L", boton: EmuBoton.l.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder")
        case .gatilloR: BotonTactil(texto: "R", boton: EmuBoton.r.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder")
        case .ZL:
            if !ocultos.contains(.zl) {
                BotonTactil(texto: "ZL", boton: EmuBoton.zl.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder", deCarcasa: .ZL)
            }
        case .ZR:
            if !ocultos.contains(.zr) {
                BotonTactil(texto: "ZR", boton: EmuBoton.zr.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder", deCarcasa: .ZR)
            }
        case .CSTICK: if !ocultos.contains(.cstick) { Palanca(derecha: true) }
        }
    }

    /// Dónde van los botones que la carcasa no trae.
    static func extras(_ teclas: [TeclaCarcasa: SitioTecla], consola: Consola) -> [ExtraCarcasa: CGRect] {
        var todo: [ExtraCarcasa: CGRect] = [:]
        // La carcasa de Game Boy no trae L y R: en la GBA se ponen encima de la cruceta y de A/B
        if consola.tieneLR, teclas[.L] == nil, let cruz = teclas[.DPAD], let a = teclas[.A] {
            let alto: CGFloat = 30
            let y = min(cruz.y - cruz.ry, a.y - a.ry) - alto - 14
            todo[.gatilloL] = CGRect(x: cruz.x - cruz.rx, y: y, width: 70, height: alto)
            todo[.gatilloR] = CGRect(x: a.x + a.rx - 70, y: y, width: 70, height: alto)
        }
        guard consola.conZ else { return todo }
        // ZL y ZR justo debajo de L y R (la DS no los tiene)
        if let l = teclas[.L] { todo[.ZL] = CGRect(x: l.x - 28, y: l.y + l.ry + 4, width: 56, height: 26) }
        if let r = teclas[.R] { todo[.ZR] = CGRect(x: r.x - 28, y: r.y + r.ry + 4, width: 56, height: 26) }
        // C-Stick pequeño, debajo de A y al lado de B, como en la New 3DS
        if let a = teclas[.A], let b = teclas[.B] {
            todo[.CSTICK] = CGRect(x: a.x + a.rx * 0.2 - 18, y: b.y + b.ry * 0.5 - 10, width: 36, height: 36)
        }
        return todo
    }
}

extension View {
    func posicion(x: CGFloat, y: CGFloat, ancho: CGFloat, alto: CGFloat) -> some View {
        frame(width: ancho, height: alto).offset(x: x, y: y)
    }

    func posicion(centroX: CGFloat, centroY: CGFloat, lado: CGFloat) -> some View {
        frame(width: lado, height: lado).offset(x: centroX - lado / 2, y: centroY - lado / 2)
    }
}

// MARK: - Piezas

/// Vibración al tocar: se quita y se regula en Ajustes.
@MainActor
enum Vibracion {
    nonisolated static let clave = "vibracion"
    /// De 0,1 a 1
    nonisolated static let fuerzaInicial = 0.5
    private static let generador = UIImpactFeedbackGenerator(style: .light)

    static func toque() {
        let activa = UserDefaults.standard.object(forKey: clave) as? Bool ?? true
        let fuerza = UserDefaults.standard.object(forKey: Preferencias.fuerzaVibracion) as? Double ?? fuerzaInicial
        if activa { generador.impactOccurred(intensity: min(max(fuerza, 0), 1)) }
    }
}

@MainActor private func pulsar(_ boton: Int, _ pulsado: Bool) {
    guard let b = EmuBoton(rawValue: boton) else { return }
    if pulsado {
        Vibracion.toque()
        BotonesSinUsar.usar(b)
    }
    EmuCore.shared.boton(b, pulsado: pulsado)
}

/// Seguir un dedo sin que nada se quede pulsado. iOS puede quitarle el toque a la app (el gesto de salir desde abajo, un aviso,
/// una llamada) y entonces `onEnded` no llega nunca: aquí se suelta también en ese caso, al dejar la app y al quitar el botón.
private struct SeguirDedo: ViewModifier {
    /// Aparte de la vista, para no redibujarla con cada movimiento
    private final class Estado {
        var activo = false
        var toque = 0
        var ultimo = CGPoint.zero
    }

    let alMover: (CGPoint) -> Void
    /// El último punto y si el dedo se levantó de verdad (no, si iOS canceló el toque)
    let alSoltar: (_ punto: CGPoint, _ levantado: Bool) -> Void
    /// iOS lo devuelve a `false` al acabar el gesto, también si se cancela
    @GestureState private var dedo = false
    @State private var estado = Estado()
    @Environment(\.scenePhase) private var fase

    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dedo) { _, dedo, _ in dedo = true }
                    .onChanged { v in
                        if !estado.activo {
                            estado.activo = true
                            estado.toque += 1
                        }
                        estado.ultimo = v.location
                        alMover(v.location)
                    }
                    .onEnded { v in
                        estado.ultimo = v.location
                        soltar(levantado: true)
                    }
            )
            .onChange(of: dedo) { _, puesto in
                guard !puesto else { return }
                // Un momento después, para que un final normal pase antes por `onEnded`
                let toque = estado.toque
                DispatchQueue.main.async {
                    if estado.toque == toque { soltar(levantado: false) }
                }
            }
            .onChange(of: fase) { _, nueva in
                if nueva != .active { soltar(levantado: false) }
            }
            .onDisappear { soltar(levantado: false) }
    }

    private func soltar(levantado: Bool) {
        guard estado.activo else { return }
        estado.activo = false
        alSoltar(estado.ultimo, levantado)
    }
}

extension View {
    func seguirDedo(alMover: @escaping (CGPoint) -> Void, alSoltar: @escaping (_ punto: CGPoint, _ levantado: Bool) -> Void) -> some View {
        modifier(SeguirDedo(alMover: alMover, alSoltar: alSoltar))
    }
}

/// Un botón que se mantiene pulsado mientras el dedo esté encima.
struct BotonTactil: View {
    let texto: String
    let boton: Int
    /// Color propio (A, B, X, Y); si no, el de la consola
    var tinte: UInt32?
    var forma: AnyShape = AnyShape(Circle())
    /// Pieza del estilo: «button» o «shoulder»
    var pieza = "button"
    /// El dibujo a juego con la carcasa, si lo trae y no se le ha puesto color ni forma
    var deCarcasa: BotonesCarcasa.Pieza?
    /// Sobre una carcasa: el botón ya está dibujado, solo se oscurece al pulsar
    var invisible = false
    /// El trozo del dibujo de la carcasa que se hunde al pulsar
    var recorte: RecorteCarcasa?
    /// Si está: un toque corto hace esto (abrir el menú) y solo al mantenerlo se pulsa el botón del juego
    var alTocar: (() -> Void)?
    /// Con `alTocar`: mantenerlo no pulsa nada en el juego
    var soloTocar = false
    @Environment(\.aspectoPieza) private var aspecto
    @Environment(\.botonesCarcasa) private var botones
    @Environment(\.aspectoConsola) private var vestido
    @State private var pulsado = false
    @State private var mandado = false
    /// Cuenta los toques, para que la espera de uno no actúe sobre el siguiente
    @State private var toque = 0

    private var dibujado: UIImage? {
        guard let deCarcasa, aspecto == AspectoPieza() else { return nil }
        return botones?.imagen(deCarcasa)
    }

    var body: some View {
        ZStack {
            if invisible {
                forma.fill(Color.black.opacity(recorte == nil && pulsado ? 0.28 : 0.001))
                if let recorte { BotonHundido(r: recorte, pulsado: pulsado) }
            } else if let dibujado {
                DibujoBotonCarcasa(imagen: dibujado, largo: true, pulsado: pulsado)
            } else {
                let tono = aspecto.color ?? tinte ?? (vestido?.color ?? AspectoMandos.color).base
                if let arte = Arte.tenida((aspecto.estilo ?? vestido?.estilo ?? AspectoMandos.estilo).pieza(pieza), color: tono) {
                    Image(uiImage: arte).resizable()
                        .brightness(pulsado ? -0.12 : 0)
                } else {
                    forma.fill(Color(hex: tono).opacity(pulsado ? 0.95 : 0.7))
                }
                Text(texto)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tinta.cream)
                    .shadow(color: .black.opacity(0.35), radius: 0, x: 0, y: 1)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
            }
        }
        // Se hunde al pulsar
        .scaleEffect(pulsado && !invisible && dibujado == nil ? 0.9 : 1)
        .contentShape(Rectangle())
        .seguirDedo { _ in
            guard !pulsado else { return }
            pulsado = true
            toque += 1
            if alTocar == nil {
                pulsar(boton, true)
                mandado = true
            } else {
                Vibracion.toque()
                guard !soloTocar else { return }
                // Mantenerlo pulsado es el botón del juego
                let este = toque
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    if pulsado && !mandado && toque == este {
                        mandado = true
                        pulsar(boton, true)
                    }
                }
            }
        } alSoltar: { _, levantado in
            pulsado = false
            if mandado {
                pulsar(boton, false)
            } else if levantado {
                alTocar?()
            }
            mandado = false
        }
        .animation(.easeOut(duration: 0.08), value: pulsado)
    }
}

/// A, B, X e Y en rombo, como en la consola.
struct Diamante: View {
    /// GBA y Game Boy: solo A y B, en diagonal
    var soloAB = false
    /// PSP: △ ○ ✕ □, en el sitio de X, A, B e Y
    var simbolos = false

    var body: some View {
        GeometryReader { g in
            let d = g.size.width / 3
            if soloAB {
                ZStack(alignment: .topLeading) {
                    BotonTactil(texto: "B", boton: EmuBoton.b.rawValue, tinte: 0xECA63A).parte(.b)
                        .frame(width: d * 1.3, height: d * 1.3).offset(x: 0, y: d * 1.5)
                    BotonTactil(texto: "A", boton: EmuBoton.a.rawValue, tinte: 0xEA7468).parte(.a)
                        .frame(width: d * 1.3, height: d * 1.3).offset(x: d * 1.6, y: d * 0.4)
                }
            } else {
            ZStack(alignment: .topLeading) {
                BotonTactil(texto: simbolos ? "△" : "X", boton: EmuBoton.x.rawValue, tinte: simbolos ? 0x3FA88A : 0x5AA7E0).parte(.x)
                    .frame(width: d, height: d).offset(x: d, y: 0)
                BotonTactil(texto: simbolos ? "□" : "Y", boton: EmuBoton.y.rawValue, tinte: simbolos ? 0xD87FB4 : 0x85B650).parte(.y)
                    .frame(width: d, height: d).offset(x: 0, y: d)
                BotonTactil(texto: simbolos ? "○" : "A", boton: EmuBoton.a.rawValue, tinte: 0xEA7468).parte(.a)
                    .frame(width: d, height: d).offset(x: 2 * d, y: d)
                BotonTactil(texto: simbolos ? "✕" : "B", boton: EmuBoton.b.rawValue, tinte: simbolos ? 0x6C8FE0 : 0xECA63A).parte(.b)
                    .frame(width: d, height: d).offset(x: d, y: 2 * d)
            }
            }
        }
    }
}

/// L y ZL (o R y ZR).
struct Gatillos: View {
    let izquierda: Bool
    /// La DS solo tiene L y R
    var conZ = true

    var body: some View {
        HStack(spacing: 8) {
            if izquierda {
                if conZ { BotonTactil(texto: "ZL", boton: EmuBoton.zl.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder").parte(.zl) }
                BotonTactil(texto: "L", boton: EmuBoton.l.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder").parte(.l)
            } else {
                BotonTactil(texto: "R", boton: EmuBoton.r.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder").parte(.r)
                if conZ { BotonTactil(texto: "ZR", boton: EmuBoton.zr.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder").parte(.zr) }
            }
        }
    }
}

/// SELECT, HOME y START.
struct Sistema: View {
    var vertical = false
    var consola: Consola = .tres
    var alMenu: (() -> Void)?

    var body: some View {
        // Solo hay HOME en la 3DS y la PSP. En las demás, START abre el menú con un toque
        let botones = Group {
            BotonTactil(texto: "SELECT", boton: EmuBoton.select.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder").parte(.select)
            if consola.conHome {
                BotonTactil(texto: "HOME", boton: EmuBoton.home.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder", alTocar: alMenu,
                            soloTocar: true).parte(.home)
            }
            BotonTactil(texto: "START", boton: EmuBoton.start.rawValue, forma: AnyShape(Capsule()), pieza: "shoulder",
                        alTocar: consola.conHome ? nil : alMenu).parte(.start)
        }
        if vertical {
            VStack(spacing: 6) { botones }
        } else {
            HStack(spacing: 8) { botones }
        }
    }
}

/// Cruceta de una pieza, que se inclina entera hacia donde se pulsa: el dedo puede deslizarse entre direcciones (también en diagonal).
struct Cruceta: View {
    var invisible = false
    /// La de la carcasa
    var dibujada: CrucetaDibujada?
    @Environment(\.aspectoPieza) private var aspecto
    @Environment(\.aspectoConsola) private var vestido
    @State private var activos: Set<Int> = []

    private static let arriba = EmuBoton.arriba.rawValue
    private static let abajo = EmuBoton.abajo.rawValue
    private static let izquierda = EmuBoton.izquierda.rawValue
    private static let derecha = EmuBoton.derecha.rawValue

    var body: some View {
        GeometryReader { g in
            let lado = g.size.width
            let brazo = lado / 3
            ZStack {
                if invisible {
                    if let dibujada { CrucetaInclinada(d: dibujada, hacia: inclinacion) }
                } else {
                    Inclinada(hacia: inclinacion, centro: CGPoint(x: lado / 2, y: lado / 2), largo: lado / 2) {
                        if let arte = Arte.tenida((aspecto.estilo ?? vestido?.estilo ?? AspectoMandos.estilo).pieza("dpad"), color: aspecto.color ?? (vestido?.color ?? AspectoMandos.color).base) {
                            Image(uiImage: arte).resizable().frame(width: lado, height: lado)
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8).frame(width: brazo, height: lado)
                                RoundedRectangle(cornerRadius: 8).frame(width: lado, height: brazo)
                            }
                            .foregroundStyle(Tinta.cream.opacity(0.55))
                        }
                    }
                }
            }
            .animation(.linear(duration: 0.06), value: inclinacion)
            .frame(width: lado, height: lado)
            .contentShape(Rectangle())
            .seguirDedo { actualizar($0, lado: lado) } alSoltar: { _, _ in cambiar(a: []) }
        }
    }

    /// Hacia dónde se inclina. En diagonal, lo mismo que hacia un lado.
    private var inclinacion: CGSize {
        let x: CGFloat = (activos.contains(Self.derecha) ? 1 : 0) - (activos.contains(Self.izquierda) ? 1 : 0)
        let y: CGFloat = (activos.contains(Self.abajo) ? 1 : 0) - (activos.contains(Self.arriba) ? 1 : 0)
        let k: CGFloat = x != 0 && y != 0 ? 0.7071 : 1
        return CGSize(width: x * k, height: y * k)
    }

    private func actualizar(_ p: CGPoint, lado: CGFloat) {
        let dx = p.x - lado / 2
        let dy = p.y - lado / 2
        var nuevos: Set<Int> = []
        let zonaMuerta = lado * 0.12
        // Diagonal cuando el dedo está cerca de 45°
        if abs(dx) > zonaMuerta, abs(dx) > abs(dy) * 0.45 { nuevos.insert(dx < 0 ? Self.izquierda : Self.derecha) }
        if abs(dy) > zonaMuerta, abs(dy) > abs(dx) * 0.45 { nuevos.insert(dy < 0 ? Self.arriba : Self.abajo) }
        cambiar(a: nuevos)
    }

    private func cambiar(a nuevos: Set<Int>) {
        guard nuevos != activos else { return }
        for b in activos.subtracting(nuevos) { pulsar(b, false) }
        for b in nuevos.subtracting(activos) { pulsar(b, true) }
        activos = nuevos
    }
}

/// Palanca circular (o el C-Stick): el centro sigue al dedo hasta el borde.
struct Palanca: View {
    var derecha = false
    var invisible = false
    /// La de la carcasa
    var dibujada: CrucetaDibujada?
    @Environment(\.aspectoPieza) private var aspecto
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.botonesCarcasa) private var botones
    /// Dónde está, de -1 a 1 en cada sentido
    @State private var hacia: CGSize = .zero

    var body: some View {
        GeometryReader { g in
            let lado = g.size.width
            let radio = lado / 2
            ZStack {
                if invisible {
                    if let dibujada { PalancaDibujada(d: dibujada, hacia: hacia) }
                } else {
                    if derecha, aspecto == AspectoPieza(), botones != nil, let plato = MarcoBoton.plato.imagen {
                        Image(uiImage: plato).resizable().interpolation(.high)
                    } else {
                        Circle().fill(Tinta.cream.opacity(derecha ? 0.35 : 0.25))
                        Circle().stroke(Color.white.opacity(0.4), lineWidth: 1.5)
                    }
                    let color = aspecto.color ?? (vestido?.color ?? AspectoMandos.color).base
                    PalancaMovida(hacia: hacia, centro: CGPoint(x: radio, y: radio), radio: radio * 0.68, canto: { Self.tono(color, $0) }) {
                        ZStack {
                            Color.clear
                            Group {
                                if derecha, aspecto == AspectoPieza(), let dibujado = botones?.imagen(.PLAIN) {
                                    Image(uiImage: dibujado).resizable().interpolation(.high)
                                } else if let arte = Arte.tenida((aspecto.estilo ?? vestido?.estilo ?? AspectoMandos.estilo).pieza("button"), color: color) {
                                    Image(uiImage: arte).resizable()
                                } else {
                                    Circle().fill(Tinta.cream)
                                }
                            }
                            .frame(width: lado * 0.68, height: lado * 0.68)
                        }
                    }
                }
            }
            .frame(width: lado, height: lado)
            .contentShape(Circle())
            .seguirDedo { punto in
                var dx = punto.x - radio
                var dy = punto.y - radio
                let distancia = (dx * dx + dy * dy).squareRoot()
                let maximo = radio * 0.62
                if distancia > maximo {
                    dx *= maximo / distancia
                    dy *= maximo / distancia
                }
                // Sigue al dedo sin quedarse atrás, y no da un salto al tocarla lejos del centro
                withAnimation(.interactiveSpring(response: 0.05, dampingFraction: 1)) { hacia = CGSize(width: dx / maximo, height: dy / maximo) }
                mandar(Float(dx / maximo), Float(dy / maximo))
            } alSoltar: { _, _ in
                // Un muelle la devuelve al centro
                withAnimation(.spring(response: 0.15, dampingFraction: 0.55)) { hacia = .zero }
                mandar(0, 0)
            }
        }
    }

    /// Un color 0xRRGGBB, más oscuro.
    private static func tono(_ color: UInt32, _ k: Double) -> Color {
        Color(red: Double(color >> 16 & 0xFF) / 255 * k, green: Double(color >> 8 & 0xFF) / 255 * k, blue: Double(color & 0xFF) / 255 * k)
    }

    private func mandar(_ x: Float, _ y: Float) {
        if derecha {
            BotonesSinUsar.usar(.cstick)
            EmuCore.shared.palancaDerechaX(x, y: y)
        } else {
            EmuCore.shared.palancaX(x, y: y)
        }
    }
}

// MARK: - Trozos de la carcasa

/// Un botón dibujado en la carcasa, recortado del dibujo. Todo en puntos de la vista.
struct RecorteCarcasa {
    let imagen: UIImage
    /// El dibujo entero
    let lienzo: CGRect
    /// El botón
    let pieza: CGRect
    /// La zona de toque donde se pinta
    let marco: CGRect
}

/// El botón hundido: es el mismo que está pintado, un poco más pequeño, y alrededor se ve su hueco.
/// En Android es CasePainter.drawPressed: los números tienen que ser los mismos en las dos.
struct BotonHundido: View {
    let r: RecorteCarcasa
    let pulsado: Bool

    var body: some View {
        let ancho = r.pieza.width
        let alto = r.pieza.height
        let radio: CGFloat = min(ancho, alto) / 2
        // El mismo hueco a los lados que en las puntas
        let hondo: CGFloat = radio * 0.045
        ZStack {
            dibujo.colorMultiply(Color(white: 0.25)).clipShape(Capsule()).opacity(0.9)
            dibujo.colorMultiply(Color(white: 0.93)).clipShape(Capsule().inset(by: radio * 0.02))
                // El borde de la carcasa le hace sombra
                .overlay { if let sombra { Image(uiImage: sombra).resizable().opacity(0.42).clipShape(Capsule().inset(by: radio * 0.02)) } }
                .scaleEffect(x: 1 - hondo * 2 / max(ancho, 1), y: 1 - hondo * 2 / max(alto, 1))
                .offset(y: radio * 0.012)
        }
        .frame(width: ancho, height: alto)
        .offset(x: r.pieza.minX - r.marco.minX, y: r.pieza.minY - r.marco.minY)
        .frame(width: r.marco.width, height: r.marco.height, alignment: .topLeading)
        .opacity(pulsado ? 1 : 0)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.05), value: pulsado)
    }

    private var dibujo: some View {
        Color.clear.overlay(alignment: .topLeading) {
            Image(uiImage: r.imagen).resizable()
                .frame(width: r.lienzo.width, height: r.lienzo.height)
                .offset(x: r.lienzo.minX - r.pieza.minX, y: r.lienzo.minY - r.pieza.minY)
        }
    }

    private var sombra: UIImage? {
        let proporcion = Float(max(1, r.pieza.width / max(r.pieza.height, 1)))
        // En partes del lado corto, que es redondo
        let recto: Float = proporcion - 1
        return SombraSuave.de("boton|\(Int(proporcion * 50))", alcance: proporcion, desde: -0.28, hasta: 0.02, proporcion: proporcion) { x, y in
            hypot(max(abs(x) - recto, 0), y - 0.05) - 1
        }
    }
}
