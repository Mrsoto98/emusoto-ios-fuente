import Foundation

/// Los nombres que el juego escribe dentro de sus textos. El traductor recibe un nombre corriente en su lugar, para que la
/// frase tenga sentido (GameNames.kt en Android).
enum NombresJuego {
    private static let suplentes: [(Character, String)] = [
        (TextosJuego.jugador, "Max"), (TextosJuego.rival, "Leo"), (TextosJuego.otro, "Tom"),
    ]
    private static let mayusculas = Patron("\\p{Lu}[\\p{Lu}é]+")
    private static let intocables: Set<String> = ["PC", "TM", "HM", "HP", "PP", "TV", "OK", "PKMN", "ID", "NO", "II", "III", "EXP", "TMs", "HMs"]

    /// Los juegos gritan los nombres de las cosas, y lo escrito en mayúsculas se traduce mal
    static func paraTraducir(_ texto: String) -> String {
        let t = conSuplentes(texto)
        let letras = t.filter(\.isLetter)
        if Float(letras.filter(\.isUppercase).count) > Float(letras.count) * 0.8 { return inicial(t.lowercased()) }
        return mayusculas.cambiar(t) { intocables.contains($0) ? $0 : String($0.prefix(1)) + $0.dropFirst().lowercased() }
    }

    static func conSuplentes(_ texto: String) -> String { suplentes.reduce(texto) { $0.replacingOccurrences(of: String($1.0), with: $1.1) } }

    private static func inicial(_ t: String) -> String { t.prefix(1).uppercased() + t.dropFirst() }

    static func deVuelta(_ original: String, _ traduccion: String) -> String {
        var t = traduccion
        for (hueco, nombre) in suplentes where original.contains(hueco) {
            t = Patron("\\b\(nombre)\\b", mayusculasIgual: true).cambiar(t, por: String(hueco))
        }
        return t
    }

    /// El punto de «Prof.» no acaba la frase
    private static let frases = Patron("(?:\\b(?:Sr|Sra|Srta|Prof|Dr|Dra|St|Mr|Mrs|Ms|Mt)\\.|[^.!?…])+[.!?…]*\\s*")
    private static let repetidos = Patron("([¡¿])\\1+")
    private static let tresPuntos = Patron("\\s*\\.{3}")

    /// El traductor se deja a menudo el primer signo de las preguntas y exclamaciones
    static func pulirEspanol(_ texto: String) -> String {
        frases.cambiar(repetidos.cambiar(tresPuntos.cambiar(texto, por: "…"), por: "$1")) { frase in
            let final = frase.last { !$0.isWhitespace }
            // También pone signos donde no hay nada que los cierre
            let limpia = final == "!" || final == "?" ? frase : frase.filter { $0 != "¡" && $0 != "¿" }
            let signo: String? = final == "!" ? "¡" : (final == "?" ? "¿" : nil)
            guard let signo, !limpia.contains("¡"), !limpia.contains("¿") else { return limpia }
            return signo + limpia
        }
    }

    /// Mira en la pantalla qué ha escrito el juego en cada hueco del texto
    static func leer(_ original: String, _ pantalla: String) -> [Character: String] {
        // En japonés, los espacios del juego no se leen en la imagen
        if Japones.esta(en: original), original.contains(" ") || pantalla.contains(" ") {
            return leer(original.filter { !$0.isWhitespace }, pantalla.filter { !$0.isWhitespace })
        }
        var hallados: [Character: String] = [:]
        let letras = Array(original)
        for (i, c) in letras.enumerated() where TextosJuego.esHueco(c) && hallados[c] == nil {
            let antes = String(letras[..<i].reversed().prefix { !TextosJuego.esHueco($0) }.prefix(8).reversed())
            let despues = String(letras[(i + 1)...].prefix { !TextosJuego.esHueco($0) }.prefix(6))
            if antes.allSatisfy(\.isWhitespace), despues.allSatisfy(\.isWhitespace) { continue }
            // Al principio de un texto no hay nada antes del nombre
            let desde = antes.isEmpty ? "^" : NSRegularExpression.escapedPattern(for: antes)
            let hasta = despues.isEmpty ? "$" : NSRegularExpression.escapedPattern(for: despues)
            let nombre = Patron("\(desde)(.{1,14}?)\(hasta)").grupos(pantalla)?.first?.trimmingCharacters(in: .whitespaces)
            if let nombre, !nombre.isEmpty { hallados[c] = nombre }
        }
        return hallados
    }

    static func rellenar(_ traduccion: String, _ nombres: [Character: String]) -> String {
        suplentes.reduce(traduccion) { $0.replacingOccurrences(of: String($1.0), with: nombres[$1.0] ?? "…") }
    }
}

/// Las traducciones de todos los textos de un juego. Cada una se escribe en cuanto está hecha, para que no se pierda nada si
/// se cierra la app (GameDictionary.kt en Android).
final class DiccionarioJuego {
    private let archivo: URL
    private var traducciones: [String: String] = [:]
    private static let fin = "."
    private static let espacios = Patron("\\s+")

    init(_ archivo: URL) {
        self.archivo = archivo
        guard let texto = try? String(contentsOf: archivo, encoding: .utf8) else { return }
        for linea in texto.split(separator: "\n") {
            let partes = linea.components(separatedBy: "\t")
            // La última línea puede estar a medio escribir
            if partes.count == 3, partes[2] == Self.fin { traducciones[partes[0]] = partes[1] }
        }
    }

    subscript(texto: String) -> String? { traducciones[texto] }

    func anadir(_ pares: [(String, String)]) {
        var lineas = ""
        for (texto, traduccion) in pares {
            traducciones[texto] = traduccion
            lineas += "\(texto)\t\(Self.espacios.cambiar(traduccion, por: " "))\t\(Self.fin)\n"
        }
        let datos = Data(lineas.utf8)
        if let mano = try? FileHandle(forWritingTo: archivo) {
            defer { try? mano.close() }
            _ = try? mano.seekToEnd()
            try? mano.write(contentsOf: datos)
        } else {
            try? FileManager.default.createDirectory(at: archivo.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? datos.write(to: archivo)
        }
    }
}
