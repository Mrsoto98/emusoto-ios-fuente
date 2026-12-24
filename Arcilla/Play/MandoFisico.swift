import GameController
import SwiftUI

/// Mandos de verdad (PlayStation, Xbox, Switch, MFi). Se colocan por posición, como en la 3DS:
/// el botón de abajo es B, el de la derecha A, el de la izquierda Y y el de arriba X. En la DS se pueden elegir (BotonesMandoDS).
@MainActor
final class MandoFisico: ObservableObject {
    static let shared = MandoFisico()

    /// Hay un mando conectado: los botones de la pantalla se esconden
    @Published private(set) var conectado = false
    /// Botón de menú del mando (abre el menú de pausa con SELECT + START)
    var alMenu: (() -> Void)?
    /// SELECT + R: acelerar o volver a la velocidad normal
    var alAcelerar: (() -> Void)?
    /// Los mandos conectados y el último botón pulsado (pestaña Mandos)
    @Published private(set) var nombres: [String] = []
    @Published private(set) var ultimo: String?

    /// «Asignar los botones»: el siguiente botón que se pulse llega aquí y no al juego
    var alCapturar: ((EntradaMando) -> Void)?
    /// En la DS: lo que hacen los botones que no son de la consola (menú, acelerar, guardar…)
    var alFuncion: ((FuncionMando) -> Void)?
    /// Qué hace cada botón mientras se juega a DS. En las demás consolas, nil: van por posición
    private var funciones: [EntradaMando: [FuncionMando]]?
    /// Con qué botones del mando se está pulsando cada botón de la DS, que puede tener dos
    private var sujetas: [FuncionMando: Set<EntradaMando>] = [:]
    /// Hacia dónde están las palancas, cuando hacen de botones
    private var inclinadas = Set<EntradaMando>()

    private var pulsados = Set<Int>()

    private init() {
        let centro = NotificationCenter.default
        centro.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revisar() }
        }
        centro.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revisar() }
        }
        GCController.startWirelessControllerDiscovery {}
        revisar()
    }

    private func revisar() {
        let mandos = GCController.controllers().filter { $0.extendedGamepad != nil }
        // Se ha ido uno: lo que tuviera pulsado se quedaría así para siempre
        if mandos.count < nombres.count { soltarTodo() }
        conectado = !mandos.isEmpty
        nombres = mandos.map { $0.vendorName ?? T("Mando") }
        if mandos.isEmpty { ultimo = nil }
        for mando in mandos { preparar(mando) }
    }

    private func soltarTodo() {
        for b in pulsados { if let boton = EmuBoton(rawValue: b) { EmuCore.shared.boton(boton, pulsado: false) } }
        pulsados.removeAll()
        sujetas = [:]
        inclinadas = []
        EmuCore.shared.palancaX(0, y: 0)
        EmuCore.shared.palancaDerechaX(0, y: 0)
    }

    /// Al empezar a jugar: en la DS cada botón hace lo que se haya elegido.
    func empezar(_ consola: Consola) {
        soltarTodo()
        funciones = consola == .ds ? BotonesMandoDS.leer().porEntrada : nil
    }

    func acabar() {
        soltarTodo()
        funciones = nil
        alFuncion = nil
    }

    private static func entradas(_ p: GCExtendedGamepad) -> [(EntradaMando, GCControllerButtonInput?)] {
        var lista: [(EntradaMando, GCControllerButtonInput?)] = [
            (.sur, p.buttonA), (.este, p.buttonB), (.oeste, p.buttonX), (.norte, p.buttonY),
            (.l1, p.leftShoulder), (.r1, p.rightShoulder), (.l2, p.leftTrigger), (.r2, p.rightTrigger),
            (.l3, p.leftThumbstickButton), (.r3, p.rightThumbstickButton),
            (.menu, p.buttonMenu), (.opciones, p.buttonOptions), (.home, p.buttonHome),
            (.cruzArriba, p.dpad.up), (.cruzAbajo, p.dpad.down), (.cruzIzquierda, p.dpad.left), (.cruzDerecha, p.dpad.right),
        ]
        if let xbox = p as? GCXboxGamepad {
            lista += [(.compartir, xbox.buttonShare), (.pala1, xbox.paddleButton1), (.pala2, xbox.paddleButton2),
                      (.pala3, xbox.paddleButton3), (.pala4, xbox.paddleButton4)]
        }
        if let ps4 = p as? GCDualShockGamepad { lista.append((.panelTactil, ps4.touchpadButton)) }
        if let ps5 = p as? GCDualSenseGamepad { lista.append((.panelTactil, ps5.touchpadButton)) }
        return lista
    }

    /// Cómo se llama en el mando conectado: en uno de PlayStation, el de abajo es la equis.
    func nombre(_ e: EntradaMando) -> String {
        guard !e.esDireccion, let p = GCController.controllers().compactMap(\.extendedGamepad).first,
              let boton = Self.entradas(p).first(where: { $0.0 == e })?.1 else { return e.nombre }
        return boton.localizedName ?? e.nombre
    }

    private func preparar(_ mando: GCController) {
        guard let p = mando.extendedGamepad else { return }
        for (e, boton) in Self.entradas(p) {
            boton?.pressedChangedHandler = { boton, _, pulsado in
                MainActor.assumeIsolated { MandoFisico.shared.entrada(e, boton.localizedName, pulsado) }
            }
        }
        p.leftThumbstick.valueChangedHandler = { _, x, y in
            MainActor.assumeIsolated {
                let mando = MandoFisico.shared
                if mando.palancasDeBotones {
                    mando.palanca(x, y, arriba: .palancaArriba, abajo: .palancaAbajo, izquierda: .palancaIzquierda, derecha: .palancaDerecha)
                } else {
                    EmuCore.shared.palancaX(x, y: -y)
                }
            }
        }
        p.rightThumbstick.valueChangedHandler = { _, x, y in
            MainActor.assumeIsolated {
                let mando = MandoFisico.shared
                if mando.palancasDeBotones {
                    mando.palanca(x, y, arriba: .derechaArriba, abajo: .derechaAbajo, izquierda: .derechaIzquierda, derecha: .derechaDerecha)
                } else {
                    if abs(x) + abs(y) > 0.4 { BotonesSinUsar.usar(.cstick) }
                    EmuCore.shared.palancaDerechaX(x, y: -y)
                }
            }
        }
    }

    /// La DS no tiene palancas: cada dirección es un botón más, como en Android
    private var palancasDeBotones: Bool { funciones != nil || alCapturar != nil }

    private func palanca(_ x: Float, _ y: Float, arriba: EntradaMando, abajo: EntradaMando, izquierda: EntradaMando, derecha: EntradaMando) {
        let direcciones: [(EntradaMando, Bool)] = [(arriba, y > 0.5), (abajo, y < -0.5), (izquierda, x < -0.5), (derecha, x > 0.5)]
        for (e, si) in direcciones where si != inclinadas.contains(e) {
            if si { inclinadas.insert(e) } else { inclinadas.remove(e) }
            entrada(e, e.nombre, si)
        }
    }

    private func entrada(_ e: EntradaMando, _ nombre: String?, _ pulsado: Bool) {
        if pulsado { ultimo = nombre ?? "?" }
        if let alCapturar {
            if pulsado { alCapturar(e) }
        } else if let funciones {
            for f in funciones[e] ?? [] { usar(f, con: e, pulsado) }
        } else if let b = Self.porPosicion[e] {
            pulsar(colocado(b), pulsado)
        }
    }

    private static let porPosicion: [EntradaMando: EmuBoton] = [
        .sur: .b, .este: .a, .oeste: .y, .norte: .x, .l1: .l, .r1: .r, .l2: .zl, .r2: .zr, .menu: .start, .opciones: .select, .home: .home,
        .cruzArriba: .arriba, .cruzAbajo: .abajo, .cruzIzquierda: .izquierda, .cruzDerecha: .derecha,
    ]

    /// Un botón de la DS se suelta cuando no queda ninguno de los suyos pulsado.
    private func usar(_ f: FuncionMando, con e: EntradaMando, _ pulsado: Bool) {
        guard let b = f.boton else {
            if pulsado { alFuncion?(f) }
            return
        }
        var suyas = sujetas[f] ?? []
        let antes = !suyas.isEmpty
        if pulsado { suyas.insert(e) } else { suyas.remove(e) }
        sujetas[f] = suyas
        if antes != !suyas.isEmpty { pulsar(b, pulsado) }
    }

    /// En los mandos tipo Nintendo A y B, y X e Y, están al revés.
    private func colocado(_ b: EmuBoton) -> EmuBoton {
        guard UserDefaults.standard.bool(forKey: Preferencias.mandoNintendo) else { return b }
        switch b {
        case .a: return .b
        case .b: return .a
        case .x: return .y
        case .y: return .x
        default: return b
        }
    }

    private func pulsar(_ b: EmuBoton, _ pulsado: Bool) {
        if pulsado { BotonesSinUsar.usar(b) }
        EmuCore.shared.boton(b, pulsado: pulsado)
        if pulsado { pulsados.insert(b.rawValue) } else { pulsados.remove(b.rawValue) }
        // SELECT + START a la vez abre el menú de la app
        if pulsado, pulsados.contains(EmuBoton.select.rawValue), pulsados.contains(EmuBoton.start.rawValue) {
            EmuCore.shared.boton(.select, pulsado: false)
            EmuCore.shared.boton(.start, pulsado: false)
            pulsados.removeAll()
            sujetas = [:]
            alMenu?()
        }
        // SELECT + R cambia la velocidad
        if pulsado, b == .r, pulsados.contains(EmuBoton.select.rawValue) {
            EmuCore.shared.boton(.r, pulsado: false)
            alAcelerar?()
        }
    }
}
