import AVFoundation
import SwiftUI

/// Los ajustes generales de la app: sus claves, sus opciones y cómo llegan al motor.
enum Preferencias {
    // General
    static let tema = "temaApp"
    static let velocidad = "velocidadRapida"
    static let paseoVisto = "paseoVisto"
    static let rebobinar = "rebobinar"
    static let rebobinarCada = "rebobinarCada"
    static let rebobinarDuracion = "rebobinarDuracion"
    // Imagen
    static let contador = "contadorImagenes"
    // Sonido
    static let sonido = "sonidoActivo"
    static let volumen = "volumenJuego"
    /// El botón de silenciar: vale para todas las consolas y se recuerda en la siguiente partida
    static let silenciado = "juegoSilenciado"
    static let retraso = "retrasoSonido"
    static let interpolacion = "interpolacionSonido"
    static let microfono = "microfonoDS"
    // Botones y mandos
    static let fuerzaVibracion = "fuerzaVibracion"
    static let mandoNintendo = "mandoNintendo"
    // Trucos
    static let trucos = "trucosActivos"

    /// Velocidades al acelerar (0: sin límite), las mismas que en Android
    static let velocidades: [Double] = [0, 1.5, 2, 3, 4, 8]

    static func nombreVelocidad(_ v: Double) -> String {
        v <= 0 ? T("Sin límite") : "×" + v.formatted(.number.precision(.fractionLength(0...1)))
    }

    private static func numero(_ clave: String, _ porDefecto: Double) -> Double {
        (UserDefaults.standard.object(forKey: clave) as? NSNumber)?.doubleValue ?? porDefecto
    }

    private static func activo(_ clave: String) -> Bool {
        UserDefaults.standard.object(forKey: clave) as? Bool ?? true
    }

    /// También cuenta como silenciado tener el sonido apagado en Ajustes
    static var estaSilenciado: Bool { UserDefaults.standard.bool(forKey: silenciado) || !activo(sonido) }

    static func silenciar(_ si: Bool) {
        UserDefaults.standard.set(si, forKey: silenciado)
        // Al quitar el silencio tiene que oírse, aunque el sonido estuviera apagado en Ajustes
        if !si { UserDefaults.standard.set(true, forKey: sonido) }
        aplicarVolumen()
    }

    static func aplicarVolumen() {
        EmuCore.shared.volumen = estaSilenciado ? 0 : Float(numero(volumen, 1))
    }

    static var velocidadRapida: Double { numero(velocidad, 2) }
    static var trucosActivos: Bool { activo(trucos) }
    /// De dónde sale el sonido del micrófono de la DS, con los nombres del motor
    static let microDelMovil = "microphone"
    private static var fuenteMicro: String { UserDefaults.standard.string(forKey: microfono) ?? microDelMovil }
    static var conMicrofono: Bool { fuenteMicro != "silence" }
    /// El del iPhone, no el soplido de mentira
    static var microReal: Bool { fuenteMicro == microDelMovil }

    /// La primera vez sale la pregunta de iOS. Después contesta lo que se eligió.
    static func pedirMicro() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// La calidad de la 3DS. Están todas, también las que se quedan como siempre, porque se pueden cambiar jugando.
    static func imagenDe3DS(_ opciones: OpcionesJuego) -> [String: String] {
        // La resolución solo mejora los bordes del 3D; esto, los dibujos de dentro. El motor lo anuncia como «xBRZ», pero solo atiende al nombre viejo.
        let conDibujos = opciones.dibujos && opciones.calidad > 1 && !opciones.rapido
        return [
            "citra_resolution_factor": String(opciones.calidad),
            "citra_texture_filter": conDibujos ? "xBRZ freescale" : "none",
            // Lo mismo que «Modo rápido» en Android
            "citra_shaders_accurate_mul": opciones.rapido ? "disabled" : "enabled",
            "citra_cpu_clock_percentage": opciones.rapido ? "75" : "100",
        ]
    }

    /// El 3D en HD de la DS, que en iPhone lo dibuja el procesador (parches/LEEME.md). También se puede cambiar jugando.
    static func imagenDeDS(_ opciones: OpcionesJuego) -> [String: String] {
        ["melonds_software_resolution": String(opciones.calidadDS)]
    }

    /// Al abrir un juego, antes de arrancar el motor.
    static func preparar(consola: Consola, opciones: OpcionesJuego) {
        let core = EmuCore.shared
        core.rebobinarActivo = activo(rebobinar)
        core.rebobinarCada = Int(numero(rebobinarCada, 10))
        core.rebobinarDuracion = Int(numero(rebobinarDuracion, 60))
        core.velocidadRapida = velocidadRapida
        aplicarVolumen()
        core.retrasoSonido = Retraso(rawValue: UserDefaults.standard.string(forKey: retraso) ?? "")?.segundos ?? Retraso.medio.segundos
        core.filtro = opciones.filtroMotor(consola)

        var extra: [String: String] = [:]
        switch consola {
        case .ds:
            extra.merge(Online.opciones) { $1 }
            extra.merge(imagenDeDS(opciones)) { $1 }
            extra["melonds_audio_interpolation"] = UserDefaults.standard.string(forKey: interpolacion) ?? "disabled"
            extra["melonds_mic_input"] = fuenteMicro
            // El micrófono se enciende con el botón del menú de pausa
            extra["melonds_mic_input_active"] = "hold"
        case .tres:
            extra.merge(imagenDe3DS(opciones)) { $1 }
        case .psp:
            if opciones.rapido {
                extra["ppsspp_skip_gpu_readbacks"] = "enabled"
                extra["ppsspp_auto_frameskip"] = "enabled"
                extra["ppsspp_frameskip"] = "1"
            }
        case .gba, .gb:
            break
        }
        core.opcionesExtra = (core.opcionesExtra ?? [:]).merging(extra) { _, nueva in nueva }
    }
}

extension View {
    /// Cuando iOS no deja usar el micrófono: solo se puede cambiar en sus ajustes.
    func preguntaMicro(_ abierta: Binding<Bool>) -> some View {
        alert(T("El micrófono no tiene permiso"), isPresented: abierta) {
            Button(T("Abrir Ajustes")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button(T("Cancelar"), role: .cancel) {}
        } message: {
            Text(T("Actívalo en los Ajustes del iPhone, en emusoto. Sin permiso puedes usar «Soplar» en Ajustes, Volumen y micrófono."))
        }
    }
}

/// Claro, oscuro o como el iPhone.
enum TemaApp: String, CaseIterable, Identifiable {
    case sistema, claro, oscuro

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .sistema: T("Como el iPhone")
        case .claro: T("Claro")
        case .oscuro: T("Oscuro")
        }
    }

    var esquema: ColorScheme? {
        switch self {
        case .sistema: nil
        case .claro: .light
        case .oscuro: .dark
        }
    }
}

/// Cuánto sonido se acumula: menos va más al momento, más evita cortes.
enum Retraso: String, CaseIterable, Identifiable {
    case bajo, medio, alto

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .bajo: T("Bajo")
        case .medio: T("Medio")
        case .alto: T("Alto")
        }
    }

    var segundos: Double {
        switch self {
        case .bajo: 0.1
        case .medio: 0.2
        case .alto: 0.35
        }
    }
}

/// Dónde se ve el contador de imágenes por segundo.
enum SitioContador: String, CaseIterable, Identifiable {
    case escondido, arribaIzquierda, arriba, arribaDerecha, abajoIzquierda, abajo, abajoDerecha

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .escondido: T("Escondido")
        case .arribaIzquierda: T("Arriba a la izquierda")
        case .arriba: T("Arriba en el centro")
        case .arribaDerecha: T("Arriba a la derecha")
        case .abajoIzquierda: T("Abajo a la izquierda")
        case .abajo: T("Abajo en el centro")
        case .abajoDerecha: T("Abajo a la derecha")
        }
    }

    var sitio: Alignment {
        switch self {
        case .escondido, .arribaIzquierda: .topLeading
        case .arriba: .top
        case .arribaDerecha: .topTrailing
        case .abajoIzquierda: .bottomLeading
        case .abajo: .bottom
        case .abajoDerecha: .bottomTrailing
        }
    }
}

/// Cómo se amplían los juegos de DS, GBA y Game Boy (RetroFilter en Android).
enum FiltroImagen: String, CaseIterable, Identifiable, Codable {
    case original, suave, lcd, crt

    /// «Píxel nítido» se quitó porque se veía igual que «Original»: quien lo tenía puesto pasa a ese.
    init(from decoder: Decoder) throws {
        let guardado = try decoder.singleValueContainer().decode(String.self)
        self = FiltroImagen(rawValue: guardado) ?? .original
    }

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .original: T("Original")
        case .suave: T("HD suave")
        case .lcd: T("Pantalla LCD")
        case .crt: T("Tele antigua")
        }
    }

    var motor: EmuFiltro {
        switch self {
        case .original: .original
        case .suave: .suave
        case .lcd: .lcd
        case .crt: .crt
        }
    }
}

/// Lo potente que es el iPhone, para la calidad con la que se empieza (PhonePower en Android).
enum PotenciaMovil {
    /// De 1 a 3. iOS cuenta algo menos de memoria de la que anuncia el iPhone: con 4 GB dice unos 3,5, y con 8, unos 7,4
    private static let nivel: Int = {
        let memoria = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        if memoria < 3.2 || ProcessInfo.processInfo.processorCount < 6 { return 1 }
        return memoria >= 7 ? 3 : 2
    }()

    /// La PSP pide menos a la gráfica que la 3DS. El 3D de la DS lo dibuja el procesador: con más de ×2 el iPhone se calienta antes
    static func calidad(_ consola: Consola) -> Int {
        switch consola {
        case .psp: max(nivel, 2)
        case .ds: min(nivel, 2)
        case .tres, .gba, .gb: nivel
        }
    }
}

/// Cómo se juega a un juego: su calidad, su filtro y el modo rápido (RetroOptions en Android).
struct OpcionesJuego: Codable, Equatable {
    /// Veces que se multiplica la resolución de la 3DS y la PSP, de 1 a 4
    var calidad: Int
    var filtro: FiltroImagen
    var rapido: Bool
    /// Opcional para poder leer las opciones guardadas antes de que existiera
    private var mejoraDibujos: Bool?
    private var hdDS: Int?

    init(calidad: Int, filtro: FiltroImagen, rapido: Bool) {
        self.calidad = calidad
        self.filtro = filtro
        self.rapido = rapido
    }

    /// Redibuja con más detalle las texturas de la 3DS y el 2D de la DS (isSharp e isSmooth en Android). En las dos, desde ×2.
    var dibujos: Bool {
        get { mejoraDibujos ?? true }
        set { mejoraDibujos = newValue }
    }

    /// Lo mismo que `calidad`, para el 3D de la DS. Aparte, porque antes de que existiera se guardaba una calidad que no hacía nada.
    /// A quien ya tenía puesto un filtro no se le quita: solo se ven con ×1.
    var calidadDS: Int {
        get { min(max(hdDS ?? (filtro == .original ? PotenciaMovil.calidad(.ds) : 1), 1), 4) }
        set { hdDS = newValue }
    }

    /// El filtro con el que se enseña la imagen. En la DS en HD no se usan los demás: solo se redibujan los dibujos.
    func filtroMotor(_ consola: Consola) -> EmuFiltro {
        consola == .ds && calidadDS > 1 && dibujos ? .dibujos : filtro.motor
    }

    private static func clave(_ consola: Consola) -> String { "opciones.\(consola.rawValue)" }
    private static func clave(_ juego: Juego) -> String { "opcionesJuego.\(juego.url.lastPathComponent)" }

    private static func leer(_ clave: String) -> OpcionesJuego? {
        guard let datos = UserDefaults.standard.data(forKey: clave),
              var o = try? JSONDecoder().decode(OpcionesJuego.self, from: datos) else { return nil }
        o.calidad = min(max(o.calidad, 1), 4)
        return o
    }

    private static func escribir(_ o: OpcionesJuego, _ clave: String) {
        if let datos = try? JSONEncoder().encode(o) { UserDefaults.standard.set(datos, forKey: clave) }
    }

    /// Las de la consola: con ellas empiezan los juegos nuevos.
    static func de(_ consola: Consola) -> OpcionesJuego {
        if let guardadas = leer(clave(consola)) { return guardadas }
        // Hasta ahora la calidad se guardaba suelta
        let suelta = consola == .tres ? UserDefaults.standard.object(forKey: "escala3ds") as? Int : nil
        let calidad = suelta ?? PotenciaMovil.calidad(consola)
        return OpcionesJuego(calidad: min(max(calidad, 1), 4), filtro: consola.pocosPixeles ? .suave : .original, rapido: false)
    }

    /// La primera vez que se abre un juego de 3DS o PSP se pregunta la calidad, como en Android.
    static func elegidas(_ juego: Juego) -> Bool {
        leer(clave(juego)) != nil || leer(clave(juego.consola)) != nil
            || juego.consola == .tres && UserDefaults.standard.object(forKey: "escala3ds") != nil
    }

    static func de(_ juego: Juego) -> OpcionesJuego { leer(clave(juego)) ?? de(juego.consola) }

    static func guardar(_ o: OpcionesJuego, consola: Consola) { escribir(o, clave(consola)) }

    /// Se guardan para este juego y también para los siguientes de la misma consola, como en Android.
    static func guardar(_ o: OpcionesJuego, juego: Juego) {
        escribir(o, clave(juego))
        escribir(o, clave(juego.consola))
    }
}

/// La carcasa elegida para un solo juego (GameCase en Android). Se pone sola al jugar; la de la consola no cambia.
enum CarcasaJuego {
    /// Sin puntos: @AppStorage no se entera de los cambios en las claves que los llevan
    private static func clave(_ juego: Juego) -> String {
        "carcasaJuego_" + juego.url.lastPathComponent.replacingOccurrences(of: ".", with: "_")
    }

    /// Las guardadas con el nombre de antes, que llevaba puntos, pasan al nuevo.
    static func cambiarClaves() {
        let ajustes = UserDefaults.standard
        let antes = "carcasaJuego."
        for (vieja, tema) in ajustes.dictionaryRepresentation() where vieja.hasPrefix(antes) {
            let nueva = "carcasaJuego_" + vieja.dropFirst(antes.count).replacingOccurrences(of: ".", with: "_")
            if ajustes.object(forKey: nueva) == nil { ajustes.set(tema, forKey: nueva) }
            ajustes.removeObject(forKey: vieja)
        }
        // Los que iban con la consola de piezas, que ya no se puede elegir, pasan a la básica
        for (clave, tema) in ajustes.dictionaryRepresentation() where clave.hasPrefix("carcasaJuego_") && (tema as? String)?.isEmpty == true {
            ajustes.set(Carcasas.basica, forKey: clave)
        }
    }

    /// nil: usa la de su consola
    static func de(_ juego: Juego) -> String? {
        guard let tema = UserDefaults.standard.string(forKey: clave(juego)) else { return nil }
        // Puede ser de una carcasa que ya no está en la app
        return tema == Carcasas.basica || Carcasas.hay(tema, consola: juego.consola) ? tema : nil
    }

    static func guardar(_ tema: String?, juego: Juego) {
        if let tema { UserDefaults.standard.set(tema, forKey: clave(juego)) } else { UserDefaults.standard.removeObject(forKey: clave(juego)) }
    }

    /// Dónde está guardada la carcasa con la que se juega. Si el juego tiene la suya, lo que se cambie jugando es solo para él.
    static func claveTema(_ juego: Juego?, consola: Consola) -> String {
        guard let juego, de(juego) != nil else { return consola.claveTema }
        return clave(juego)
    }
}

extension Consola {
    /// GBA y Game Boy empiezan con el filtro suave
    var pocosPixeles: Bool { self == .gba || self == .gb }
}

/// Los botones que solo usan algunos juegos de 3DS. Si en 20 minutos no se tocan, se pregunta si se ocultan
/// en ese juego (UnusedKeys en Android).
enum BotonesSinUsar {
    static let preguntarTras: TimeInterval = 20 * 60

    enum Boton: String, CaseIterable {
        case zl, zr, cstick

        var nombre: String {
            switch self {
            case .zl: "ZL"
            case .zr: "ZR"
            case .cstick: "C-Stick"
            }
        }
    }

    /// Los que se han tocado en esta partida
    @MainActor private(set) static var usados: Set<Boton> = []

    @MainActor static func empezar() { usados = [] }
    @MainActor static func usar(_ b: Boton) { usados.insert(b) }
    @MainActor static func usar(_ b: EmuBoton) {
        if b == .zl { usados.insert(.zl) }
        if b == .zr { usados.insert(.zr) }
    }

    private static func clave(_ juego: Juego) -> String { "botonesOcultos.\(juego.url.lastPathComponent)" }
    private static func clavePreguntado(_ juego: Juego) -> String { "botonesPreguntados.\(juego.url.lastPathComponent)" }

    static func ocultos(_ juego: Juego?) -> Set<Boton> {
        guard let juego, juego.consola == .tres else { return [] }
        return Set((UserDefaults.standard.stringArray(forKey: clave(juego)) ?? []).compactMap(Boton.init))
    }

    static func preguntado(_ juego: Juego) -> Bool { UserDefaults.standard.bool(forKey: clavePreguntado(juego)) }

    static func ocultar(_ botones: Set<Boton>, en juego: Juego) {
        UserDefaults.standard.set(ocultos(juego).union(botones).map(\.rawValue).sorted(), forKey: clave(juego))
        dejar(juego)
    }

    static func dejar(_ juego: Juego) { UserDefaults.standard.set(true, forKey: clavePreguntado(juego)) }
    static func mostrarTodos(_ juego: Juego) { UserDefaults.standard.removeObject(forKey: clave(juego)) }
}
