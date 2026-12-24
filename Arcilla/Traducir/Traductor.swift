import Foundation

/// Traduce del inglés al idioma del móvil, en el propio móvil (GameTranslator.kt en Android).
@MainActor
enum Traductor {
    private static var firefox: TraductorFirefox?
    /// Lo puede pedir a la vez quien traduce el juego entero y quien mira la pantalla
    private static var abriendo: Task<TraductorFirefox, Error>?
    /// Lo ya traducido, para no repetir el mismo diálogo cada vez que se mira la pantalla
    private static var hechas: [String: String] = [:]
    private static var orden: [String] = []
    private static let maximo = 400

    /// nil si el móvil está en inglés
    static var idioma: String? {
        let codigo = Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? "es"
        return codigo == "en" ? nil : codigo
    }

    /// Hay que llamarlo antes de traducir
    static func preparar(alDescargar: @escaping @MainActor () -> Void = {}) async throws {
        guard let idioma, firefox?.abierto != true else { return }
        let tarea = abriendo ?? Task { try await TraductorFirefox.abrir(idioma, alDescargar: alDescargar) }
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

    /// Libera la memoria. Hay que volver a prepararlo antes de traducir
    static func cerrar() {
        abriendo?.cancel()
        abriendo = nil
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
            let ingles = faltan.map(NombresJuego.paraTraducir)
            let resultados: [String]
            do {
                try await preparar()
                guard let firefox else { return textos }
                resultados = try await firefox.traducir(ingles)
            } catch TraductorFirefox.Fallo.cerrado {
                // iOS lo cierra a veces si falta memoria. Se abre otra vez, si es que todavía hace falta
                try Task.checkCancellation()
                try await preparar()
                guard let firefox else { return textos }
                resultados = try await firefox.traducir(ingles)
            }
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

    /// Todos los textos de una imagen, traducidos y listos para pintarse
    static func traducir(_ imagen: ImagenJuego, alDescargar: @escaping @MainActor () -> Void) async throws -> [Rotulo] {
        guard idioma != nil else { return [] }
        let bloques = try await imagen.leerTextos()
        guard !bloques.isEmpty else { return [] }
        try await preparar(alDescargar: alDescargar)
        let traducciones = try await traducir(bloques.map(\.texto))
        return zip(bloques, traducciones).map { Rotulo(imagen, caja: $0.caja, filas: $0.lineas.count, texto: $1) }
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
