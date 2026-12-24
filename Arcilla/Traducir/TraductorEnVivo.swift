import CoreGraphics
import Foundation

/// «Traducir juego»: primero se traducen y se guardan todos los textos del juego. Después, mientras se juega, se busca el que hay
/// en la pantalla y se pone encima su traducción. Lo que no está entre ellos se traduce cuando sale (LiveTranslator.kt en Android).
@MainActor
final class TraductorEnVivo: ObservableObject {
    enum Estado: Equatable {
        case leyendo
        case descargando
        /// `quedan`: segundos, o nil mientras no se pueda calcular
        case traduciendo(hechos: Int, total: Int, quedan: Int?)
        /// El juego entero está traducido
        case listo
        /// Los textos de este juego no se pueden sacar: solo se traducen cuando salen
        case soloPantalla
    }

    @Published private(set) var estado = Estado.leyendo
    @Published private(set) var rotulos: [Rotulo] = []
    /// Se ve el juego, sin menús encima
    var jugando = false
    var alFallar: ((String) -> Void)?
    var encendido: Bool { mirando != nil }

    private var preparando: Task<Void, Never>?
    private var mirando: Task<Void, Never>?
    private var diccionario: DiccionarioJuego?
    private var textos: TextosJuego?
    private var indice: IndiceTextos?
    private var seguidor: SeguidorDialogo?
    private var nombres: [Character: String] = [:]

    private static let maximoJuego = 64 * 1024 * 1024
    /// El texto que hay en la pantalla espera a que acaben estos, así que no pueden ser muchos
    private static let deUnaVez = 4
    private static let quieto: TimeInterval = 0.4
    /// Con menos letras, muchos textos del juego se parecen
    private static let corto = 25
    /// La fila de la pantalla de la primera línea de un diálogo, y las letras que caben en una
    private static let primeraFila = 14
    private static let lineaLarga = 26
    /// Una línea que ya no se va a escribir más, pero cuyo nombre o últimas letras no se reconocieron
    private static let casi: Float = 0.7

    func empezar(_ juego: Juego) {
        guard !encendido else { return }
        estado = .leyendo
        EmuCore.shared.leerMemoria = juego.consola == .gb
        mirando = Task { [weak self] in await self?.vigilar { try await $0.mirar() } }
        preparando = Task { [weak self] in await self?.vigilar { try await $0.traducirTodo(juego) } }
    }

    func parar() {
        guard encendido else { return }
        preparando?.cancel()
        mirando?.cancel()
        preparando = nil
        mirando = nil
        rotulos = []
        ultimos = [:]
        EmuCore.shared.leerMemoria = false
        Traductor.cerrar()
    }

    private func vigilar(_ trabajo: (TraductorEnVivo) async throws -> Void) async {
        do {
            try await trabajo(self)
        } catch {
            // Al pararlo a propósito no hay nada que contar
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            parar()
            alFallar?(Traductor.explicar(error))
        }
    }

    // MARK: El juego entero

    private func traducirTodo(_ juego: Juego) async throws {
        try await Traductor.preparar { self.estado = .descargando }
        try Task.checkCancellation()
        estado = .leyendo
        if textos == nil {
            let archivo = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Traducciones/\(juego.consola.rawValue)-\(juego.nombre)-\(Traductor.idioma ?? "").tsv")
            let url = juego.url
            let maximo = Self.maximoJuego
            let leido = await Task.detached(priority: .userInitiated) { () -> (TextosJuego, IndiceTextos)? in
                let tam = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                guard tam <= maximo, let datos = try? Data(contentsOf: url), let t = TextosJuego.leer([UInt8](datos)) else { return nil }
                return (t, IndiceTextos(t.textos, escritos: t.escritos))
            }.value
            try Task.checkCancellation()
            if let (t, i) = leido {
                diccionario = DiccionarioJuego(archivo)
                indice = i
                seguidor = SeguidorDialogo(i)
                textos = t
            }
        }
        guard let todos = textos?.textos, let diccionario else {
            estado = .soloPantalla
            return
        }
        let faltan = todos.filter { diccionario[$0] == nil }
        let inicio = Date()
        for i in stride(from: 0, to: faltan.count, by: Self.deUnaVez) {
            let quedan = i < 50 ? nil : Int(-inicio.timeIntervalSinceNow * Double(faltan.count - i) / Double(i))
            estado = .traduciendo(hechos: todos.count - faltan.count + i, total: todos.count, quedan: quedan)
            let algunos = Array(faltan[i..<min(i + Self.deUnaVez, faltan.count)])
            let traducidos = try await Traductor.traducir(algunos)
            try Task.checkCancellation()
            diccionario.anadir(Array(zip(algunos, traducidos)))
        }
        estado = .listo
    }

    // MARK: Lo que hay en la pantalla

    private func mirar() async throws {
        var pokemon = PantallaPokemon()
        while !Task.isCancelled {
            guard jugando, estado != .descargando else {
                if !rotulos.isEmpty { rotulos = [] }
                try await Task.sleep(nanoseconds: 200_000_000)
                continue
            }
            var bloques: [PantallaPokemon.Bloque]?
            if textos?.alfabeto == .pokemonGB, let memoria = EmuCore.shared.memoria() { bloques = pokemon.leer([UInt8](memoria)) }
            let nuevos: [Rotulo]?
            if let bloques {
                nuevos = try await rotular(bloques)
            } else {
                nuevos = estado == .leyendo ? nil : try await rotularImagen()
            }
            try Task.checkCancellation()
            // Mientras se traducía se ha podido abrir el menú
            if let nuevos, jugando, nuevos != rotulos { rotulos = nuevos }
            // Hasta que un diálogo diga dónde está la pantalla, se lee la imagen como en cualquier otro juego
            try await Task.sleep(nanoseconds: bloques == nil ? 350_000_000 : (escribiendo ? 40_000_000 : 100_000_000))
        }
    }

    /// Los textos de la última vez y desde cuándo están. El que sigue igual ya se ha escrito entero.
    private var ultimos: [String: Date] = [:]

    private func recordar(_ textos: [String], _ ahora: Date) {
        ultimos = textos.reduce(into: [:]) { $0[$1] = ultimos[$1] ?? ahora }
    }

    /// Después de un punto puede que no venga nada más, y los mensajes de los combates duran poco
    private func acabado(_ texto: String, _ ahora: Date) -> Bool {
        ahora.timeIntervalSince(ultimos[texto] ?? ahora) >= (Self.termina(texto) ? 0.15 : Self.quieto)
    }

    private static func termina(_ texto: String) -> Bool { texto.last.map { ".!?…".contains($0) } ?? false }

    private func imagen() -> ImagenJuego? { EmuCore.shared.marcoActual().flatMap(ImagenJuego.init) }

    /// El juego está escribiendo en el cuadro donde habla la gente, y la traducción tiene que ir a su ritmo
    private var escribiendo = false
    private var dialogoTapado = false

    /// Lo que va en el cuadro donde habla la gente
    private struct Contenido {
        /// La línea más larga de todo el texto, que decide el tamaño de las letras
        var masLarga = ""
        var lineas: [Rotulo.Linea] = []
    }

    private func rotular(_ bloques: [PantallaPokemon.Bloque]) async throws -> [Rotulo] {
        let ahora = Date()
        recordar(bloques.map(\.texto), ahora)
        guard let imagen = imagen() else { return [] }
        let dialogo = bloques.first(where: \.esDialogo)
        escribiendo = dialogo.map { !acabado($0.texto, ahora) } ?? false
        var nuevos: [Rotulo] = []
        if let dialogo {
            let caja = Self.caja(dialogo.area)
            let tinte = colores(imagen, caja)
            // El traductor tarda, y mientras no se tiene que ver la frase anterior
            let contenido = try await contenido(dialogo, acabado: acabado(dialogo.texto, ahora)) {
                self.rotulos = [Rotulo(caja: caja, colores: tinte, filas: 2, texto: "", lineas: [])]
            }
            dialogoTapado = contenido != nil
            if let c = contenido { nuevos.append(Rotulo(caja: caja, colores: tinte, filas: 2, texto: c.masLarga, lineas: c.lineas, flecha: dialogo.flecha)) }
        }
        var palabras: [PantallaPokemon.Casillas] = []
        for b in bloques where !b.esDialogo && b.filas == 1 {
            guard let palabra = palabraDeMenu(b.texto) else { continue }
            palabras.append(b.area)
            let caja = Self.caja(b.area)
            nuevos.append(Rotulo(caja: caja, colores: colores(imagen, caja), filas: 1, texto: palabra,
                                 lineas: [Rotulo.Linea(arriba: caja.minY, abajo: caja.maxY, texto: palabra)]))
        }
        for b in bloques where !b.esDialogo && b.filas > 1 {
            // Una lista con sus palabras ya traducidas no es un texto
            if palabras.contains(where: { $0.izquierda == b.area.izquierda && $0.arriba >= b.area.arriba && $0.arriba < b.area.abajo }) { continue }
            guard let traducido = try await traduccion(de: b.texto, minimo: 0.85, acabado: acabado(b.texto, ahora), traducirYa: false) else { continue }
            let caja = Self.caja(b.area)
            nuevos.append(Rotulo(caja: caja, colores: colores(imagen, caja), filas: b.filas, texto: traducido))
        }
        return nuevos
    }

    private static func caja(_ a: PantallaPokemon.Casillas) -> CGRect {
        CGRect(x: CGFloat(a.izquierda) / 20, y: CGFloat(a.arriba) / 18, width: CGFloat(a.derecha - a.izquierda) / 20, height: CGFloat(a.abajo - a.arriba) / 18)
    }

    private var tintes: [(caja: CGRect, colores: Rotulo.Colores, desde: Date)] = []

    private func colores(_ imagen: ImagenJuego, _ caja: CGRect) -> Rotulo.Colores {
        let ahora = Date()
        let viejo = tintes.first { $0.caja == caja }
        if let viejo, ahora.timeIntervalSince(viejo.desde) < 1.5 { return viejo.colores }
        let nuevo = Rotulo.colores(imagen, caja).oCasiIgual(viejo?.colores)
        tintes.removeAll { $0.caja == caja || ahora.timeIntervalSince($0.desde) > 3 }
        tintes.append((caja, nuevo, ahora))
        return nuevo
    }

    /// nil si tiene que verse el original
    private func contenido(_ dialogo: PantallaPokemon.Bloque, acabado: Bool, alTraducir: () -> Void) async throws -> Contenido? {
        // Entre una página y otra. Si no se tapara, se verían un momento las primeras letras del original
        guard !dialogo.lineas.isEmpty else { return dialogoTapado ? Contenido() : nil }
        // Las frases hechas están enteras: su última marca dice que se han acabado
        if acabado || Self.termina(dialogo.texto), Traductor.idioma == "es", let hecha = FrasesHechas.alEspanol(dialogo.texto) { return contenido(dialogo, hecha) }
        let filas = dialogo.lineas.map(\.texto)
        let seguidor = seguidor
        let resultado = await Task.detached(priority: .userInitiated) { seguidor?.seguir(filas, acabado: acabado) }.value
        switch resultado {
        case .esperando: return Contenido()
        case let .hallado(h):
            nombres.merge(NombresJuego.leer(h.texto, dialogo.texto)) { $1 }
            let guardada: String
            if let g = diccionario?[h.texto] { guardada = g } else { guardada = try await traducirAhora(h.texto, alTraducir) }
            guard let sitios = h.sitios else {
                return contenido(dialogo, NombresJuego.rellenar(LineasTexto.parte(h.texto, dialogo.texto, guardada), nombres))
            }
            let lineas = cortar(h.texto, h.lineas, guardada).map { NombresJuego.rellenar($0, nombres) }
            var puestas: [Rotulo.Linea] = []
            for (i, s) in sitios.enumerated() {
                let entera = acabado && i == sitios.count - 1 && s.avance > Self.casi
                puestas.append(Self.linea(dialogo.lineas[i].fila, lineas[s.linea], entera ? 1 : s.avance))
            }
            return Contenido(masLarga: Self.masLarga(lineas), lineas: puestas)
        case nil:
            // Se traducirá cuando esté acabado
            guard acabado else { return indice == nil ? nil : Contenido() }
            guard indice?.bienLeido(dialogo.texto) != false else { return nil }
            return contenido(dialogo, try await traducirAhora(dialogo.texto, alTraducir))
        }
    }

    /// Una traducción de solo lo que hay en la pantalla
    private func contenido(_ dialogo: PantallaPokemon.Bloque, _ traduccion: String) -> Contenido {
        var filas = dialogo.lineas
        // Suele haber una línea vacía debajo
        if filas.count == 1, filas[0].fila <= Self.primeraFila, traduccion.count > Self.lineaLarga {
            let (fila, texto) = filas[0]
            filas = [(fila, String(texto.prefix(texto.count / 2))), (fila + 2, String(texto.dropFirst(texto.count / 2)))]
        }
        let lineas = LineasTexto.cortar(filas.map(\.texto), traduccion)
        return Contenido(masLarga: Self.masLarga(lineas), lineas: zip(filas, lineas).map { Self.linea($0.fila, $1, 1) })
    }

    private static func masLarga(_ lineas: [String]) -> String { lineas.max { $0.count < $1.count } ?? "" }

    private static func linea(_ fila: Int, _ texto: String, _ avance: Float) -> Rotulo.Linea {
        Rotulo.Linea(arriba: CGFloat(fila) / 18, abajo: CGFloat(fila + 1) / 18, texto: texto, avance: avance)
    }

    private func traducirAhora(_ texto: String, _ alTraducir: () -> Void) async throws -> String {
        if let hecha = Traductor.hecha(texto) { return hecha }
        alTraducir()
        return try await Traductor.traducir(texto)
    }

    private var ultimoCorte: (texto: String, traduccion: String, lineas: [String])?

    /// El mismo texto se mira muchas veces mientras se escribe
    private func cortar(_ texto: String, _ lineas: [String], _ traduccion: String) -> [String] {
        if let u = ultimoCorte, u.texto == texto, u.traduccion == traduccion { return u.lineas }
        let nuevo = LineasTexto.cortar(lineas, traduccion)
        ultimoCorte = (texto, traduccion, nuevo)
        return nuevo
    }

    private func rotularImagen() async throws -> [Rotulo] {
        guard let imagen = imagen() else { return [] }
        let bloques = try await imagen.leerTextos()
        let ahora = Date()
        recordar(bloques.map(\.texto), ahora)
        var nuevos: [Rotulo] = []
        for b in bloques {
            // Las opciones de un menú van una debajo de otra, pero cada una por su cuenta
            let menu = b.lineas.compactMap { l in palabraDeMenu(l.texto).map { Rotulo(imagen, caja: l.caja, filas: 1, texto: $0) } }
            if !menu.isEmpty {
                nuevos += menu
                continue
            }
            if let r = try await rotulo(b, imagen, acabado: acabado(b.texto, ahora)) { nuevos.append(r) }
        }
        // La caja sale un poco distinta cada vez, y se vería temblar
        return nuevos.map { nuevo in rotulos.first { $0.parecido(a: nuevo) } ?? nuevo }
    }

    private func rotulo(_ b: TextoLeido, _ imagen: ImagenJuego, acabado: Bool) async throws -> Rotulo? {
        let minimo: Float = b.texto.count < Self.corto ? 0.75 : 0.5
        let hecha = acabado && Traductor.idioma == "es" && FrasesHechas.alEspanol(b.texto) != nil
        guard !hecha, let indice, let hallado = await buscar(b.texto, minimo, acabado) else {
            return try await traduccion(de: b.texto, minimo: minimo, acabado: acabado, traducirYa: TextosJuego.esIngles(b.texto))
                .map { Rotulo(imagen, caja: b.caja, filas: b.lineas.count, texto: $0) }
        }
        nombres.merge(NombresJuego.leer(hallado.texto, b.texto)) { $1 }
        let guardada: String
        if let g = diccionario?[hallado.texto] { guardada = g } else { guardada = try await Traductor.traducir(hallado.texto) }
        let lineas = indice.lineas(hallado.sitio)
        // Muchos juegos cortan ellos solos las líneas al escribirlas. Entonces solo hay una, o no son las de la pantalla
        guard let sitios = LineasTexto.localizar(lineas, b.lineas.map(\.texto), maximo: 0.3)?.sitios else {
            let parte = NombresJuego.rellenar(LineasTexto.parte(hallado.texto, b.texto, guardada), nombres)
            return Rotulo(imagen, caja: b.caja, filas: b.lineas.count, texto: parte)
        }
        let cortadas = cortar(hallado.texto, lineas, guardada).map { NombresJuego.rellenar($0, nombres) }
        let puestas = zip(b.lineas, sitios).map { l, s in
            Rotulo.Linea(arriba: l.caja.minY, abajo: l.caja.maxY, texto: cortadas[s.linea], avance: acabado && s.avance > Self.casi ? 1 : s.avance)
        }
        return Rotulo(imagen, caja: b.caja, masLarga: Self.masLarga(cortadas), lineas: puestas)
    }

    private func buscar(_ texto: String, _ minimo: Float, _ acabado: Bool) async -> IndiceTextos.Hallazgo? {
        let indice = indice
        return await Task.detached(priority: .userInitiated) { indice?.buscar(texto, minimo: minimo, acabado: acabado) }.value
    }

    /// Las palabras y frases hechas solo están en español
    private func palabraDeMenu(_ texto: String) -> String? {
        guard Traductor.idioma == "es" else { return nil }
        if let palabra = PalabrasMenu.alEspanol(texto) { return texto.hasSuffix("/") ? palabra + "/" : palabra }
        // Los ataques, los tipos y los objetos solo son de los Pokémon
        let alfabeto = textos?.alfabeto
        return alfabeto == .pokemonGB || alfabeto == .pokemonGBA ? NombresPokemon.alEspanol(texto) : nil
    }

    /// La traducción de un texto que se ve entero. nil si es mejor esperar o no traducirlo
    private func traduccion(de texto: String, minimo: Float, acabado: Bool, traducirYa: Bool) async throws -> String? {
        if acabado, Traductor.idioma == "es", let hecha = FrasesHechas.alEspanol(texto) { return hecha }
        if let hallado = await buscar(texto, minimo, acabado) {
            nombres.merge(NombresJuego.leer(hallado.texto, texto)) { $1 }
            let guardada: String
            if let g = diccionario?[hallado.texto] { guardada = g } else { guardada = try await Traductor.traducir(hallado.texto) }
            return NombresJuego.rellenar(LineasTexto.parte(hallado.texto, texto, guardada), nombres)
        }
        guard acabado, traducirYa, indice?.bienLeido(texto) != false else { return nil }
        return try await Traductor.traducir(texto)
    }
}
