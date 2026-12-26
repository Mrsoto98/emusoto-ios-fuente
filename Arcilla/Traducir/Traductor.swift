import Foundation

/// Traduce del inglés y del japonés al idioma del móvil, en el propio móvil (GameTranslator.kt en Android).
@MainActor
enum Traductor {
    private static var firefox: TraductorFirefox?
    /// Lo puede pedir a la vez quien traduce el juego entero y quien mira la pantalla
    private static var abriendo: Task<TraductorFirefox, Error>?
    /// Lo ya traducido, para no repetir el mismo diálogo cada vez que se mira la pantalla
    private static var hechas: [String: String] = [:]
    private static var orden: [String] = []
    private static let maximo = 400
    /// Se prepara la primera vez que hace falta
    private static var japones: TextosJapones?
    private static var abriendoJapones: Task<Void, Error>?
    private static let delJapones = TraductorFirefox.Par(de: "ja", a: "en")

    /// Los textos en japonés hay que traducirlos. Quien tiene el móvil en japonés no lo necesita
    static var leeJapones: Bool { idioma != "ja" }

    /// nil si el móvil está en inglés
    static var idioma: String? {
        let codigo = Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? "es"
        return codigo == "en" ? nil : codigo
    }

    /// Hay que llamarlo antes de traducir
    static func preparar(alDescargar: @escaping @MainActor () -> Void = {}) async throws {
        guard let idioma, firefox?.abierto != true else { return }
        let tarea = abriendo ?? Task { try await TraductorFirefox.abrir(.init(de: "en", a: idioma), alDescargar: alDescargar) }
        abriendo = tarea
        defer { if abriendo == tarea { abriendo = nil } }
        let nuevo = try await tarea.value
        // Lo han cerrado mientras se abría
        guard abriendo == tarea || firefox === nuevo else {
            nuevo.cerrar()
            throw CancellationError()
        }
        firefox = nuevo
    }

    /// Hay que llamarlo antes de traducir un texto en japonés
    static func prepararJapones(alDescargar: @escaping @MainActor () -> Void = {}) async throws {
        try await preparar(alDescargar: alDescargar)
        if japones == nil { japones = await Task.detached(priority: .userInitiated) { TextosJapones.abrir() }.value }
        guard japones != nil else { throw TraductorFirefox.Fallo.motor("kanji") }
        guard let firefox, !firefox.pares.contains(delJapones) else { return }
        let tarea = abriendoJapones ?? Task { try await firefox.anadir(delJapones, alDescargar: alDescargar) }
        abriendoJapones = tarea
        defer { if abriendoJapones == tarea { abriendoJapones = nil } }
        try await tarea.value
    }

    /// Libera la memoria. Hay que volver a prepararlo antes de traducir
    static func cerrar() {
        abriendo?.cancel()
        abriendo = nil
        abriendoJapones?.cancel()
        abriendoJapones = nil
        firefox?.cerrar()
        firefox = nil
    }

    /// La traducción de un texto si se hizo hace poco
    static func hecha(_ texto: String) -> String? { hechas[texto] }

    static func traducir(_ texto: String) async throws -> String { try await traducir([texto])[0] }

    /// Los huecos del texto (ver TextosJuego) están también en la traducción
    static func traducir(_ textos: [String]) async throws -> [String] {
        var listas = textos.reduce(into: [String: String]()) { $0[$1] = hechas[$1] }
        var vistos = Set<String>()
        let faltan = textos.filter { listas[$0] == nil && vistos.insert($0).inserted }
        if !faltan.isEmpty {
            guard let idioma else { return textos }
            let ingles = try await alIngles(faltan)
            let resultados = try await pedir(.init(de: "en", a: idioma), faltan.map { NombresJuego.paraTraducir(ingles[$0] ?? $0) })
            for (texto, resultado) in zip(faltan, resultados) {
                let pulido = idioma == "es" ? NombresJuego.pulirEspanol(resultado) : resultado
                let hecha = NombresJuego.deVuelta(texto, pulido)
                listas[texto] = hecha
                if hechas.updateValue(hecha, forKey: texto) == nil { orden.append(texto) }
            }
            while orden.count > maximo { hechas[orden.removeFirst()] = nil }
        }
        return textos.map { listas[$0] ?? $0 }
    }

    /// Los que están en japonés, en inglés
    private static func alIngles(_ textos: [String]) async throws -> [String: String] {
        let suyos = textos.filter(Japones.esta)
        guard !suyos.isEmpty, let japones else { return [:] }
        let frases = await Task.detached(priority: .userInitiated) { suyos.map(japones.paraTraducir) }.value
        // Los puntos y las marcas que van solos no son para el traductor
        var vistas = Set<String>()
        let todas = frases.joined().filter { $0.contains(where: \.isLetter) && vistas.insert($0).inserted }
        guard !todas.isEmpty else { return [:] }
        let hechas = Dictionary(uniqueKeysWithValues: zip(todas, try await pedir(delJapones, todas)))
        return zip(suyos, frases).reduce(into: [:]) { listas, par in
            listas[par.0] = japones.deVuelta(par.0, par.1.map { hechas[$0] ?? Japones.marcasNormales($0) })
        }
    }

    private static func pedir(_ par: TraductorFirefox.Par, _ textos: [String]) async throws -> [String] {
        func pedirlo() async throws -> [String] {
            if par == delJapones { try await prepararJapones() } else { try await preparar() }
            guard let firefox else { throw CancellationError() }
            return try await firefox.traducir(par, textos)
        }
        do {
            return try await pedirlo()
        } catch TraductorFirefox.Fallo.cerrado {
            // iOS lo cierra a veces si falta memoria. Se abre otra vez, si es que todavía hace falta
            try Task.checkCancellation()
            return try await pedirlo()
        }
    }

    /// Qué se le dice a quien juega. La conexión solo tiene la culpa si falla la descarga
    static func explicar(_ error: Error) -> String {
        switch error {
        case TraductorFirefox.Fallo.descarga, is URLError: T("No se pudo traducir. La primera vez necesita internet.")
        case TraductorFirefox.Fallo.sinIdioma: T("Todavía no hay traductor para el idioma de tu móvil.")
        case TraductorFirefox.Fallo.tarda: aviso("tarda")
        case TraductorFirefox.Fallo.cerrado: aviso("cerrado")
        case let TraductorFirefox.Fallo.motor(cual): aviso(String(cual.prefix(60)))
        default: aviso("\(type(of: error))")
        }
    }

    private static func aviso(_ cual: String) -> String { String(format: T("No se pudo traducir: ha fallado la app (%@)"), cual) }
}
