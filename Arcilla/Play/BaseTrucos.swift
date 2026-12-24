import Foundation

/// Trucos de DS importados de una base de datos en XML (la misma que usa la versión de Android).
/// La app no trae ninguna: el archivo lo elige la persona. Cada juego se guarda en su propio archivo para no leerlos todos.
enum BaseTrucos {
    struct Entrada: Codable, Identifiable, Hashable {
        var id = UUID()
        let nombre: String
        let nota: String?
        let codigo: String
    }

    struct Carpeta: Codable, Identifiable, Hashable {
        var id = UUID()
        let nombre: String
        let trucos: [Entrada]
    }

    enum Fallo: LocalizedError {
        case sinTrucos

        var errorDescription: String? { T("Ese archivo no tiene trucos que emusoto pueda leer. Tiene que ser una base de datos en XML.") }
    }

    private static let claveCuantos = "baseTrucosJuegos"

    private static var carpeta: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("emusoto/basetrucos", isDirectory: true)
    }

    /// Cuántos juegos hay en la base importada
    static var cuantos: Int { UserDefaults.standard.integer(forKey: claveCuantos) }

    /// Lee el archivo entero. Tarda con bases grandes: llamar fuera del hilo principal.
    /// Los trucos importados antes se cambian por los nuevos, pero solo si el archivo se ha leído bien.
    static func importar(_ origen: URL) throws -> Int {
        let acceso = origen.startAccessingSecurityScopedResource()
        defer { if acceso { origen.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let nueva = fm.temporaryDirectory.appendingPathComponent("trucos-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: nueva, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: nueva) }

        guard let flujo = InputStream(url: origen) else { throw Fallo.sinTrucos }
        let lector = LectorTrucos { juego, carpetas in
            guard let datos = try? JSONEncoder().encode(carpetas) else { return }
            try? datos.write(to: nueva.appendingPathComponent(juego + ".json"))
        }
        let analizador = XMLParser(stream: flujo)
        analizador.delegate = lector
        guard analizador.parse(), lector.juegos > 0 else { throw Fallo.sinTrucos }

        try fm.createDirectory(at: carpeta.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: carpeta.path) { try fm.removeItem(at: carpeta) }
        try fm.moveItem(at: nueva, to: carpeta)
        UserDefaults.standard.set(lector.juegos, forKey: claveCuantos)
        return lector.juegos
    }

    static func borrar() {
        try? FileManager.default.removeItem(at: carpeta)
        UserDefaults.standard.removeObject(forKey: claveCuantos)
    }

    /// Los trucos de un juego de DS, por carpetas.
    static func trucos(de juego: Juego) -> [Carpeta] {
        guard juego.consola == .ds, cuantos > 0, let clave = clave(de: juego.url),
              let datos = try? Data(contentsOf: carpeta.appendingPathComponent(clave + ".json")) else { return [] }
        return (try? JSONDecoder().decode([Carpeta].self, from: datos)) ?? []
    }

    /// Código del juego y suma de su cabecera, como vienen en la base («ABCD 1234ABCD»).
    static func clave(de url: URL) -> String? {
        guard let archivo = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? archivo.close() }
        guard let cabecera = try? archivo.read(upToCount: 0x200), cabecera.count == 0x200,
              let codigo = String(data: cabecera.subdata(in: 12..<16), encoding: .ascii) else { return nil }
        return clave(codigo: codigo, suma: String(format: "%08X", suma(cabecera)))
    }

    /// Solo letras y números: es el nombre de un archivo.
    static func clave(codigo: String, suma: String) -> String? {
        let limpia = { (t: String) in String(t.uppercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }) }
        let c = limpia(codigo)
        let s = limpia(suma)
        guard c.count == 4, s.count == 8 else { return nil }
        return "\(c)-\(s)"
    }

    /// CRC-32 sin el último paso de invertir, que es como lo guardan estas bases.
    static func suma(_ datos: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in datos {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return crc
    }

    /// Los códigos vienen todos seguidos: se ponen de dos en dos, una línea por cada parte.
    static func enLineas(_ codigos: String) -> String {
        let partes = codigos.split(whereSeparator: \.isWhitespace)
        return stride(from: 0, to: partes.count, by: 2)
            .map { partes[$0..<min($0 + 2, partes.count)].joined(separator: " ") }
            .joined(separator: "\n")
    }
}

/// Recorre el XML: codelist → game (name, gameid) → folder (name) → cheat (name, note, codes).
private final class LectorTrucos: NSObject, XMLParserDelegate {
    private(set) var juegos = 0
    private let alAcabarJuego: (String, [BaseTrucos.Carpeta]) -> Void

    private var texto = ""
    private var enTruco = false
    private var claveJuego: String?
    private var carpetas: [BaseTrucos.Carpeta] = []
    private var nombreCarpeta: String?
    private var enCarpeta = false
    private var deCarpeta: [BaseTrucos.Entrada] = []
    private var sueltos: [BaseTrucos.Entrada] = []
    private var nombre: String?
    private var nota: String?
    private var codigos: String?

    init(alAcabarJuego: @escaping (String, [BaseTrucos.Carpeta]) -> Void) {
        self.alAcabarJuego = alAcabarJuego
    }

    func parser(_ parser: XMLParser, didStartElement elemento: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        texto = ""
        switch elemento {
        case "game":
            claveJuego = nil
            carpetas = []
            sueltos = []
        case "folder":
            enCarpeta = true
            nombreCarpeta = nil
            deCarpeta = []
        case "cheat":
            enTruco = true
            nombre = nil
            nota = nil
            codigos = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters trozo: String) { texto += trozo }

    func parser(_ parser: XMLParser, foundCDATA bloque: Data) { texto += String(data: bloque, encoding: .utf8) ?? "" }

    func parser(_ parser: XMLParser, didEndElement elemento: String, namespaceURI: String?, qualifiedName: String?) {
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        texto = ""
        switch elemento {
        case "gameid":
            let partes = limpio.split(separator: " ").map(String.init)
            if partes.count >= 2 { claveJuego = BaseTrucos.clave(codigo: partes[0], suma: partes[1]) }
        case "name":
            if enTruco { nombre = limpio } else if enCarpeta { nombreCarpeta = limpio }
        case "note":
            if enTruco { nota = limpio.isEmpty ? nil : limpio }
        case "codes":
            if enTruco { codigos = limpio }
        case "cheat":
            enTruco = false
            guard let codigos, !codigos.isEmpty else { return }
            let entrada = BaseTrucos.Entrada(nombre: nombre ?? "?", nota: nota, codigo: BaseTrucos.enLineas(codigos))
            if enCarpeta { deCarpeta.append(entrada) } else { sueltos.append(entrada) }
        case "folder":
            enCarpeta = false
            if !deCarpeta.isEmpty { carpetas.append(.init(nombre: nombreCarpeta ?? "?", trucos: deCarpeta)) }
        case "game":
            if !sueltos.isEmpty { carpetas.insert(.init(nombre: T("Trucos"), trucos: sueltos), at: 0) }
            if let claveJuego, !carpetas.isEmpty {
                juegos += 1
                alAcabarJuego(claveJuego, carpetas)
            }
        default:
            break
        }
    }
}
