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

    /// Lo que se ve de una pantalla de la consola. `origen`: qué trozo es de la imagen del juego
    struct Pantalla {
        let origen: CGRect
        let imagen: ImagenJuego
    }

    /// Lo que va encima de una pantalla
    struct Puestos: Equatable {
        let origen: CGRect
        var rotulos: [Rotulo]
    }

    @Published private(set) var estado = Estado.leyendo
    /// En el que está el juego. nil hasta que se averigua
    @Published private(set) var idioma: IdiomaJuego?
    @Published private(set) var puestos: [Puestos] = []
    /// Las pantallas que se ven, sin nada encima
    var pantallas: (() -> [Pantalla])?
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
    private var consola = Consola.gb
    private var detector = DetectorIdioma(nil, conJapones: false)
    /// Ya se puede traducir lo que hay en la pantalla
    private var preparado = false
    /// El último texto del juego que se ha visto. Los siguientes suelen ir detrás
    private var ultimoHallado = 0
    /// El tiempo de la traducción también cuenta el de juego
    private var jugado = false

    private static let maximoJuego = 64 * 1024 * 1024
    /// El texto que hay en la pantalla espera a que acaben estos, así que no pueden ser muchos
    private static let deUnaVez = 4
    /// Cuántos textos se preparan por adelantado mientras se juega
    private static let siguientes = 40
    private static let quieto: TimeInterval = 0.4
    /// Con menos letras, muchos textos del juego se parecen
    private static let corto = 25
    private static let cortoJapones = 10
    /// La fila de la pantalla de la primera línea de un diálogo, y las letras que caben en una
    private static let primeraFila = 14
    private static let lineaLarga = 26
    /// Una línea que ya no se va a escribir más, pero cuyo nombre o últimas letras no se reconocieron
    private static let casi: Float = 0.7

    func empezar(_ juego: Juego) {
        guard !encendido else { return }
        estado = .leyendo
        preparado = false
        jugado = false
        detector = DetectorIdioma(idioma, conJapones: Traductor.leeJapones)
        consola = juego.consola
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
        puestos = []
        ultimos = [:]
        vistas = []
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
        try await prepararIdioma()
        try Task.checkCancellation()
        // Buscar los textos de un juego grande tarda, y mientras ya se puede traducir lo que hay en la pantalla
        let deCartucho = juego.consola == .gb || juego.consola == .gba
        preparado = !deCartucho
        estado = .leyendo
        if textos == nil {
            let carpeta = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Traducciones")
            let nombre = "\(juego.consola.rawValue)-\(juego.nombre)"
            let archivo = carpeta.appendingPathComponent("\(nombre)-\(Traductor.idioma ?? "").tsv")
            let url = juego.url
            let maximo = Self.maximoJuego
            let comprime = juego.consola == .gba
            let leido = await Task.detached(priority: .userInitiated) { () -> (TextosJuego, IndiceTextos)? in
                let hallados: TextosJuego?
                if deCartucho {
                    let tam = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    guard tam <= maximo, let datos = try? Data(contentsOf: url) else { return nil }
                    let bytes = [UInt8](datos)
                    hallados = TextosJuego.leer(bytes) ?? (comprime ? ArchivosJuego.leer(bytes) : nil)
                } else {
                    hallados = TextosJuego.leer(url, guardarEn: carpeta, nombre: nombre)
                }
                return hallados.map { ($0, IndiceTextos($0.textos, escritos: $0.escritos)) }
            }.value
            try Task.checkCancellation()
            if let (t, i) = leido {
                diccionario = DiccionarioJuego(archivo)
                indice = i
                seguidor = SeguidorDialogo(i)
                textos = t
            }
        }
        // Si tiene los textos de los dos, se ve jugando cuáles enseña
        if idioma == nil, let idiomas = textos?.idiomas, idiomas.count == 1, let suyo = idiomas.first {
            detector = DetectorIdioma(suyo, conJapones: Traductor.leeJapones)
            idioma = suyo
        }
        try await prepararIdioma()
        preparado = true
        guard let todos = textos?.textos, let diccionario else {
            estado = .soloPantalla
            return
        }
        // Los del idioma que el juego no enseña no se traducen, si es que ya se sabe cuál es
        let japoneses = todos.map(Japones.esta)
        var suyos = todos.indices.filter { japoneses[$0] == (idioma == .japones) }
        if suyos.isEmpty { suyos = Array(todos.indices) }
        if suyos.contains(where: { japoneses[$0] }) {
            guard Traductor.leeJapones else {
                estado = .soloPantalla
                return
            }
            try await Traductor.prepararJapones { self.estado = .descargando }
        }
        var faltan = Set(suyos.filter { diccionario[todos[$0]] == nil })
        // Por dónde va la vuelta a todos los textos
        var vuelta = 0
        let inicio = Date()
        var hechos = 0
        while !faltan.isEmpty {
            // Primero, lo que va detrás del texto que se está viendo
            var algunos = Array((ultimoHallado...(ultimoHallado + Self.siguientes)).filter(faltan.contains).prefix(Self.deUnaVez))
            if algunos.isEmpty {
                // La 3DS y la PSP no le dejan nada al traductor: el resto espera a que se deje de jugar
                if consola.conGPU, jugando {
                    estado = .traduciendo(hechos: suyos.count - faltan.count, total: suyos.count, quedan: nil)
                    try await Task.sleep(nanoseconds: 300_000_000)
                    continue
                }
                while algunos.count < Self.deUnaVez, vuelta < todos.count {
                    if faltan.contains(vuelta) { algunos.append(vuelta) }
                    vuelta += 1
                }
                // No puede pasar, pero sin esto no acabaría nunca
                if algunos.isEmpty { break }
            }
            let sinCuenta = hechos < 50 || (consola.conGPU && jugado)
            let quedan = sinCuenta ? nil : Int(-inicio.timeIntervalSinceNow * Double(faltan.count) / Double(hechos))
            estado = .traduciendo(hechos: suyos.count - faltan.count, total: suyos.count, quedan: quedan)
            let originales = algunos.map { todos[$0] }
            let traducidos = try await Traductor.traducir(originales)
            try Task.checkCancellation()
            diccionario.anadir(Array(zip(originales, traducidos)))
            faltan.subtract(algunos)
            hechos += algunos.count
        }
        estado = .listo
    }

    private func prepararIdioma() async throws {
        if detector.lector == .japones {
            try await Traductor.prepararJapones { self.estado = .descargando }
        } else {
            try await Traductor.preparar { self.estado = .descargando }
        }
    }

    // MARK: Lo que hay en la pantalla

    private func mirar() async throws {
        var pokemon = PantallaPokemon()
        while !Task.isCancelled {
            guard jugando, estado != .descargando else {
                if !puestos.isEmpty { puestos = [] }
                vistas = []
                try await Task.sleep(nanoseconds: 200_000_000)
                continue
            }
            jugado = true
            var bloques: [PantallaPokemon.Bloque]?
            if textos?.alfabeto == .pokemonGB, let memoria = EmuCore.shared.memoria() { bloques = pokemon.leer([UInt8](memoria)) }
            var nuevos: [Puestos]?
            if let bloques {
                if let pantalla = pantallas?().first {
                    nuevos = [Puestos(origen: pantalla.origen, rotulos: try await rotular(bloques, pantalla))]
                } else {
                    nuevos = []
                }
            } else if preparado {
                nuevos = try await rotularImagen()
            }
            try Task.checkCancellation()
            // Mientras se traducía se ha podido abrir el menú
            if let nuevos, jugando, nuevos != puestos { puestos = nuevos }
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

    private static func termina(_ texto: String) -> Bool { texto.last.map { ".!?…。！？」".contains($0) } ?? false }

    /// El juego está escribiendo en el cuadro donde habla la gente, y la traducción tiene que ir a su ritmo
    private var escribiendo = false
    private var dialogoTapado = false

    /// Lo que va en el cuadro donde habla la gente
    private struct Contenido {
        /// La línea más larga de todo el texto, que decide el tamaño de las letras
        var masLarga = ""
        var lineas: [Rotulo.Linea] = []
    }

    private func rotular(_ bloques: [PantallaPokemon.Bloque], _ pantalla: Pantalla) async throws -> [Rotulo] {
        let ahora = Date()
        recordar(bloques.map(\.texto), ahora)
        let imagen = pantalla.imagen
        let dialogo = bloques.first(where: \.esDialogo)
        escribiendo = dialogo.map { !acabado($0.texto, ahora) } ?? false
        var nuevos: [Rotulo] = []
        if let dialogo {
            let caja = Self.caja(dialogo.area)
            let tinte = colores(imagen, caja)
            // El traductor tarda, y mientras no se tiene que ver la frase anterior
            let contenido = try await contenido(dialogo, acabado: acabado(dialogo.texto, ahora)) {
                self.puestos = [Puestos(origen: pantalla.origen, rotulos: [Rotulo(caja: caja, colores: tinte, filas: 2, texto: "", lineas: [])])]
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
            guard bienLeido(dialogo.texto) else { return nil }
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

    /// Lo que se vio en cada pantalla la última vez
    private struct Vista {
        let origen: CGRect
        let pixeles: [UInt32]
        let bloques: [TextoLeido]
        var rotulos: [Rotulo]
    }

    private var vistas: [Vista] = []

    private func rotularImagen() async throws -> [Puestos] {
        // Cada pantalla tiene sus textos, y juntas se mezclarían
        var nuevas: [(vista: Vista, imagen: ImagenJuego)] = []
        for p in pantallas?() ?? [] {
            let vieja = vistas.first { $0.origen == p.origen }
            // Leer es lo que más tarda, y muchas veces una de las pantallas está quieta
            let bloques: [TextoLeido]
            if let vieja, vieja.pixeles == p.imagen.pixeles { bloques = vieja.bloques } else { bloques = try await p.imagen.leerTextos(detector.lector) }
            nuevas.append((Vista(origen: p.origen, pixeles: p.imagen.pixeles, bloques: bloques, rotulos: vieja?.rotulos ?? []), p.imagen))
        }
        let distinta = nuevas.contains { n in vistas.first { $0.origen == n.vista.origen }?.pixeles != n.vista.pixeles }
        if distinta, try await averiguar(nuevas.map(\.imagen), nuevas.flatMap { $0.vista.bloques.map(\.texto) }) {
            vistas = []
            return []
        }
        let ahora = Date()
        recordar(nuevas.flatMap { $0.vista.bloques.map(\.texto) }, ahora)
        for i in nuevas.indices {
            var hechos: [Rotulo] = []
            for b in nuevas[i].vista.bloques { hechos += try await rotulos(b, nuevas[i].imagen, ahora) }
            // La caja sale un poco distinta cada vez, y se vería temblar
            let viejos = nuevas[i].vista.rotulos
            nuevas[i].vista.rotulos = hechos.map { nuevo in viejos.first { $0.parecido(a: nuevo) } ?? nuevo }
        }
        vistas = nuevas.map(\.vista)
        return vistas.map { Puestos(origen: $0.origen, rotulos: $0.rotulos) }
    }

    /// Dice si el juego ha resultado estar en el otro idioma, y hay que volver a leer la imagen
    private func averiguar(_ imagenes: [ImagenJuego], _ leidos: [String]) async throws -> Bool {
        let mirarOtro = detector.ver(leidos)
        if mirarOtro {
            let antes = detector.lector
            var otros: [String] = []
            for i in imagenes { otros += try await i.leerTextos(detector.otro).map(\.texto) }
            detector.comparar(otros)
            if detector.lector != antes {
                // El diccionario del japonés solo se baja cuando hace falta
                if detector.lector == .japones {
                    let estadoAntes = estado
                    defer { if estado == .descargando { estado = estadoAntes } }
                    try await Traductor.prepararJapones {
                        self.estado = .descargando
                        self.puestos = []
                    }
                }
                idioma = detector.hallado
                return true
            }
        }
        if let hallado = detector.hallado, hallado != idioma { idioma = hallado }
        return false
    }

    private func rotulos(_ b: TextoLeido, _ imagen: ImagenJuego, _ ahora: Date) async throws -> [Rotulo] {
        // Las opciones de un menú van una debajo de otra, pero cada una por su cuenta
        let menu = b.lineas.compactMap { l in palabraDeMenu(l.texto).map { Rotulo(imagen, caja: l.caja, filas: 1, texto: $0, corto: Japones.esta(en: l.texto)) } }
        if !menu.isEmpty { return menu }
        return [try await rotulo(b, imagen, acabado: acabado(b.texto, ahora))].compactMap { $0 }
    }

    private func rotulo(_ b: TextoLeido, _ imagen: ImagenJuego, acabado: Bool) async throws -> Rotulo? {
        let japones = Japones.esta(en: b.texto)
        let minimo: Float = b.texto.count < (japones ? Self.cortoJapones : Self.corto) ? 0.75 : 0.5
        let hecha = acabado && Traductor.idioma == "es" && FrasesHechas.alEspanol(b.texto) != nil
        guard !hecha, let indice, let hallado = await buscar(b.texto, minimo, acabado) else {
            let enJapones = Traductor.leeJapones && Japones.mereceTraducir(b.texto)
            let traducirYa = enJapones || TextosJuego.esIngles(b.texto) || (textos?.alfabeto.esPokemon != true && TextosJuego.esLetrero(b.texto))
            return try await traduccion(de: b.texto, minimo: minimo, acabado: acabado, traducirYa: traducirYa)
                .map { Rotulo(imagen, caja: b.caja, filas: b.lineas.count, texto: $0, corto: japones) }
        }
        ultimoHallado = hallado.sitio
        nombres.merge(NombresJuego.leer(hallado.texto, b.texto)) { $1 }
        let guardada: String
        if let g = diccionario?[hallado.texto] { guardada = g } else { guardada = try await Traductor.traducir(hallado.texto) }
        let lineas = indice.lineas(hallado.sitio)
        // Muchos juegos cortan ellos solos las líneas al escribirlas. Entonces solo hay una, o no son las de la pantalla
        guard let sitios = LineasTexto.localizar(lineas, b.lineas.map(\.texto), maximo: 0.3)?.sitios else {
            let parte = NombresJuego.rellenar(LineasTexto.parte(hallado.texto, b.texto, guardada), nombres)
            return Rotulo(imagen, caja: b.caja, filas: b.lineas.count, texto: parte, corto: japones)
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
        guard Traductor.idioma == "es" else { return Japones.esta(en: texto) ? PalabrasJapones.especie(texto) : nil }
        if let palabra = PalabrasMenu.alEspanol(texto) { return texto.hasSuffix("/") ? palabra + "/" : palabra }
        // Los ataques, los tipos y los objetos solo son de los Pokémon
        return textos?.alfabeto.esPokemon == true ? NombresPokemon.alEspanol(texto) : nil
    }

    /// De los Pokémon se conocen todos los textos: lo que lleva otras palabras se leyó mal. De los demás puede haber algunos sin encontrar
    private func bienLeido(_ texto: String) -> Bool { textos?.alfabeto.esPokemon != true || indice?.bienLeido(texto) != false }

    /// La traducción de un texto que se ve entero. nil si es mejor esperar o no traducirlo
    private func traduccion(de texto: String, minimo: Float, acabado: Bool, traducirYa: Bool) async throws -> String? {
        if acabado, Traductor.idioma == "es", let hecha = FrasesHechas.alEspanol(texto) { return hecha }
        if let hallado = await buscar(texto, minimo, acabado) {
            ultimoHallado = hallado.sitio
            nombres.merge(NombresJuego.leer(hallado.texto, texto)) { $1 }
            let guardada: String
            if let g = diccionario?[hallado.texto] { guardada = g } else { guardada = try await Traductor.traducir(hallado.texto) }
            return NombresJuego.rellenar(LineasTexto.parte(hallado.texto, texto, guardada), nombres)
        }
        guard acabado, traducirYa, bienLeido(texto) else { return nil }
        return try await Traductor.traducir(texto)
    }
}
