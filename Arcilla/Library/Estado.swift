import Foundation

/// Lo que la app recuerda de cada juego: cuándo se jugó por última vez y cuánto tiempo.
enum Historial {
    private static let clave = "historial3ds"

    private static var todo: [String: [String: Double]] {
        get { UserDefaults.standard.dictionary(forKey: clave) as? [String: [String: Double]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: clave) }
    }

    static func ultimaVez(_ juego: Juego) -> Date? {
        todo[juego.url.lastPathComponent]?["ultima"].map { Date(timeIntervalSince1970: $0) }
    }

    static func segundos(_ juego: Juego) -> Double {
        todo[juego.url.lastPathComponent]?["segundos"] ?? 0
    }

    /// Al salir de una partida, y también al dejar de verse la app: iOS la puede cerrar sin volver a avisar.
    /// - Parameter segundos: lo jugado desde la última vez que se apuntó
    static func apuntar(_ juego: Juego, segundos: TimeInterval) {
        var t = todo
        var datos = t[juego.url.lastPathComponent] ?? [:]
        datos["ultima"] = Date().timeIntervalSince1970
        datos["segundos"] = (datos["segundos"] ?? 0) + segundos
        t[juego.url.lastPathComponent] = datos
        todo = t
    }

    /// Lo que se jugó en otro móvil, al recuperar una copia (CopiaPartidas). Si aquí se ha jugado más, no cambia.
    static func recuperar(_ juego: Juego, segundos: TimeInterval) {
        guard segundos > Self.segundos(juego) else { return }
        todo[juego.url.lastPathComponent, default: [:]]["segundos"] = segundos
    }

    /// «12 min jugados», «2 h 5 min jugados» o nada si aún no se ha jugado.
    static func textoTiempo(_ juego: Juego) -> String? {
        let minutos = Int(segundos(juego) / 60)
        if minutos < 1 { return nil }
        if minutos < 60 { return String(format: T("%d min jugados"), minutos) }
        return String(format: T("%d h %d min jugados"), minutos / 60, minutos % 60)
    }
}

/// Marcos de los juegos de la estantería (Resources/Marcos).
enum Marcos {
    struct Estilo: Identifiable {
        let id: String
        let nombre: String
    }

    /// El de quien no ha elegido ninguno, como en Android
    static let inicial = "fisico"

    static let estilos: [Estilo] = [
        Estilo(id: "fisico", nombre: T("Clásico")), Estilo(id: "original", nombre: T("Original")),
        Estilo(id: "transparente", nombre: T("Transparente")), Estilo(id: "neon", nombre: T("Neón")), Estilo(id: "arcade", nombre: T("Arcade")),
        Estilo(id: "circuito", nombre: T("Circuito")), Estilo(id: "esmalte", nombre: T("Esmalte")), Estilo(id: "titanio", nombre: T("Titanio")),
    ]

    /// El marco guardado, o el inicial si es uno que ya no está
    static func valido(_ guardado: String) -> String { estilos.contains { $0.id == guardado } ? guardado : inicial }

    private static let zonas: [String: [Double]] = {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "json", subdirectory: "Marcos"),
              let datos = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: datos) as? [String: [Double]] else { return [:] }
        return json
    }()

    static func archivo(_ estilo: String, consola: Consola = .tres) -> String { "\(consola.marco)-\(estilo)" }

    /// La Game Boy Color tiene su marco, con su nombre
    static func consola(_ juego: Juego) -> String { PortadasGameBoy.modelo(de: juego.url)?.rawValue ?? juego.consola.marco }

    static func archivo(_ estilo: String, juego: Juego) -> String { "\(consola(juego))-\(valido(estilo))" }

    static func zona(_ estilo: String, juego: Juego) -> [Double] { zonas[archivo(estilo, juego: juego)] ?? sinZona }

    private static let sinZona = [0.19, 0.19, 0.81, 0.81, 0.055]

    /// Dónde va la portada (izquierda, arriba, derecha, abajo y esquina), en fracciones del marco.
    static func zona(_ estilo: String, consola: Consola = .tres) -> [Double] {
        zonas[archivo(estilo, consola: consola)] ?? sinZona
    }
}
