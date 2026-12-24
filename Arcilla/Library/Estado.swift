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

    /// Al salir de una partida.
    static func apuntar(_ juego: Juego, desde inicio: Date) {
        var t = todo
        var datos = t[juego.url.lastPathComponent] ?? [:]
        datos["ultima"] = Date().timeIntervalSince1970
        datos["segundos"] = (datos["segundos"] ?? 0) + max(0, Date().timeIntervalSince(inicio))
        t[juego.url.lastPathComponent] = datos
        todo = t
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

    /// Sin marco: un cartucho con los colores de la portada. Es lo primero que se ve, como en Android
    static let cartucho = "cartucho"

    static let estilos: [Estilo] = [
        Estilo(id: cartucho, nombre: T("Cartucho")),
        Estilo(id: "fisico", nombre: T("Clásico")), Estilo(id: "neon", nombre: T("Neón")), Estilo(id: "arcade", nombre: T("Arcade")),
        Estilo(id: "circuito", nombre: T("Circuito")), Estilo(id: "esmalte", nombre: T("Esmalte")), Estilo(id: "titanio", nombre: T("Titanio")),
    ]

    private static let zonas: [String: [Double]] = {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "json", subdirectory: "Marcos"),
              let datos = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: datos) as? [String: [Double]] else { return [:] }
        return json
    }()

    static func archivo(_ estilo: String, consola: Consola = .tres) -> String { "\(consola.marco)-\(estilo)" }

    /// La Game Boy Color tiene su marco, con su nombre
    static func archivo(_ estilo: String, juego: Juego) -> String {
        "\(PortadasGameBoy.modelo(de: juego.url)?.rawValue ?? juego.consola.marco)-\(estilo)"
    }

    static func zona(_ estilo: String, juego: Juego) -> [Double] { zonas[archivo(estilo, juego: juego)] ?? sinZona }

    private static let sinZona = [0.19, 0.19, 0.81, 0.81, 0.055]

    /// Dónde va la portada (izquierda, arriba, derecha, abajo y esquina), en fracciones del marco.
    static func zona(_ estilo: String, consola: Consola = .tres) -> [Double] {
        zonas[archivo(estilo, consola: consola)] ?? sinZona
    }
}
