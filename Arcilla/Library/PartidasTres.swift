import Foundation
import ZIPFoundation

/// Lo que guarda un juego de 3DS (garden.dat, main…): sacarlo, cambiarlo y volver a como estaba (ThreeDsSave en Android).
///
/// El motor lo guarda en una carpeta con el número del juego, igual que la tarjeta de la consola.
/// Las copias valen en las dos apps. Nada de esto se puede usar con el juego abierto, ni en el hilo principal.
struct PartidaTres {
    struct Archivo: Identifiable {
        let ruta: String
        let tamano: Int
        let fecha: Date
        var id: String { ruta }
        var nombre: String { (ruta as NSString).lastPathComponent }
    }

    struct Copia: Identifiable {
        let url: URL
        let fecha: Date
        let tamano: Int
        let esAutomatica: Bool
        var id: String { url.lastPathComponent }
    }

    enum Problema: Error {
        /// Es una copia de otro juego
        case otroJuego
        /// Nada de lo que lleva se parece a lo que guarda este juego
        case desconocido
        /// El juego tiene que crear sus archivos antes de poder cambiarlos
        case nadaGuardado
        case demasiadoGrande
    }

    /// Lo que se va a poner en la partida.
    struct Cambio {
        fileprivate let carpeta: URL
        let rutas: [String]
        fileprivate let formato: URL?
        /// No queda nada de lo que había. Si no, solo cambian `rutas`
        let esEntera: Bool
        /// Algún archivo no mide lo mismo que el que había, y puede que no valga
        let mideDistinto: Bool
    }

    private static let sinNumero = String(repeating: "0", count: 32)
    private static let carpetaPropia = "emusoto"
    private static let archivoTitulo = "title.txt"
    private static let archivoFormato = "format.bin"
    private static let marcaAutomatica = "-auto"
    private static let maximoAutomaticas = 10
    /// Más de lo que puede guardar ningún juego
    private static let tamanoMaximo: UInt64 = 512 * 1024 * 1024

    private let titulo: String
    private let padre: URL
    private let carpeta: URL
    /// El tamaño que pidió el juego para su partida. Sin él, algunos la dan por estropeada
    private let formato: URL
    private let carpetaCopias: URL
    private let nueva: URL
    private let anterior: URL
    private let trabajo: URL
    private var fm: FileManager { .default }

    /// - Parameter titulo: el número del juego (PortadasDiscos.titulo3DS)
    init(titulo numero: UInt64, partidas: URL? = nil) {
        let raiz: URL = partidas ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Partidas", isDirectory: true)
        let escrito = String(numero, radix: 16)
        let entero = String(repeating: "0", count: 16 - escrito.count) + escrito
        titulo = entero
        let tarjeta: URL = raiz.appendingPathComponent("Azahar/sdmc/Nintendo 3DS/\(Self.sinNumero)/\(Self.sinNumero)/title", isDirectory: true)
        padre = tarjeta.appendingPathComponent("\(entero.prefix(8))/\(entero.suffix(8))/data", isDirectory: true)
        carpeta = padre.appendingPathComponent("00000001", isDirectory: true)
        formato = padre.appendingPathComponent("00000001.metadata")
        nueva = padre.appendingPathComponent("00000001.next", isDirectory: true)
        anterior = padre.appendingPathComponent("00000001.previous", isDirectory: true)
        carpetaCopias = raiz.appendingPathComponent("Copias/3ds/\(entero)", isDirectory: true)
        trabajo = FileManager.default.temporaryDirectory.appendingPathComponent("partida", isDirectory: true)
        // La app se cerró justo mientras se cambiaba la partida
        if existe(anterior), !existe(carpeta) { try? fm.moveItem(at: anterior, to: carpeta) }
    }

    // MARK: Lo que hay

    func archivos() -> [Archivo] { Self.archivos(en: carpeta) }

    private static func archivos(en carpeta: URL) -> [Archivo] {
        rutas(en: carpeta).compactMap { ruta -> Archivo? in
            let datos = try? FileManager.default.attributesOfItem(atPath: carpeta.appendingPathComponent(ruta).path)
            guard let datos, datos[.type] as? FileAttributeType == .typeRegular else { return nil }
            return Archivo(ruta: ruta, tamano: (datos[.size] as? NSNumber)?.intValue ?? 0, fecha: datos[.modificationDate] as? Date ?? Date())
        }
    }

    /// Todo lo de dentro, carpetas incluidas, por orden.
    private static func rutas(en carpeta: URL) -> [String] {
        ((try? FileManager.default.subpathsOfDirectory(atPath: carpeta.path)) ?? []).sorted()
    }

    // MARK: Exportar

    /// Una copia de un archivo, con su mismo nombre, para darla a otra app.
    func sacar(_ ruta: String) throws -> URL {
        let destino = try vaciar("exportar").appendingPathComponent((ruta as NSString).lastPathComponent)
        try fm.copyItem(at: carpeta.appendingPathComponent(ruta), to: destino)
        return destino
    }

    /// Todos los archivos en un .zip.
    func sacarTodo(nombre: String) throws -> URL {
        let limpio = nombre.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|")).joined(separator: " ")
        let destino = try vaciar("exportar").appendingPathComponent("\(limpio).zip")
        try comprimir(en: destino)
        return destino
    }

    private func comprimir(en destino: URL) throws {
        guard !archivos().isEmpty else { throw Problema.nadaGuardado }
        let todo = try vaciar("comprimir")
        defer { try? fm.removeItem(at: todo) }
        // Con las carpetas vacías: algunos juegos se paran si les falta una
        for cosa in try fm.contentsOfDirectory(atPath: carpeta.path) {
            try fm.copyItem(at: carpeta.appendingPathComponent(cosa), to: todo.appendingPathComponent(cosa))
        }
        let propia = todo.appendingPathComponent(Self.carpetaPropia, isDirectory: true)
        try fm.createDirectory(at: propia, withIntermediateDirectories: true)
        try Data(titulo.utf8).write(to: propia.appendingPathComponent(Self.archivoTitulo))
        if existe(formato) { try fm.copyItem(at: formato, to: propia.appendingPathComponent(Self.archivoFormato)) }
        try fm.zipItem(at: todo, to: destino, shouldKeepParent: false, compressionMethod: .deflate)
    }

    // MARK: Importar

    /// Averigua qué es un archivo y qué cambiaría, sin cambiar nada todavía.
    /// - Parameter destino: el archivo del juego al que sustituye, o nil para averiguarlo
    func preparar(_ origen: URL, destino: String? = nil) throws -> Cambio {
        let dentro = try vaciar("importar")
        let nombre = origen.lastPathComponent
        let suelto = dentro.appendingPathComponent("suelto")
        let tamano = (try? fm.attributesOfItem(atPath: origen.path)[.size] as? NSNumber)?.uint64Value ?? 0
        guard tamano <= Self.tamanoMaximo else { throw Problema.demasiadoGrande }
        try fm.copyItem(at: origen, to: suelto)
        let abierto = dentro.appendingPathComponent("archivos", isDirectory: true)
        try fm.createDirectory(at: abierto, withIntermediateDirectories: true)
        let viejos = archivos()
        if destino == nil, Self.esZip(suelto) {
            try descomprimir(suelto, en: abierto)
            return try prepararZip(abierto, formato: dentro.appendingPathComponent(Self.archivoFormato), viejos)
        }

        guard !viejos.isEmpty else { throw Problema.nadaGuardado }
        let hallado: Archivo? = destino.map { d in viejos.first { $0.ruta == d } } ?? Self.buscar(nombre, viejos)
        guard let hallado else { throw Problema.desconocido }
        let sitio = abierto.appendingPathComponent(hallado.ruta)
        try fm.createDirectory(at: sitio.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: suelto, to: sitio)
        return Cambio(carpeta: abierto, rutas: [hallado.ruta], formato: nil, esEntera: false, mideDistinto: Int(tamano) != hallado.tamano)
    }

    /// La partida de otro emulador, que la guarda en carpetas iguales que las de aquí.
    func entera(_ carpeta: URL, formato: URL?) -> Cambio {
        Cambio(carpeta: carpeta, rutas: Self.archivos(en: carpeta).map(\.ruta), formato: formato, esEntera: true, mideDistinto: false)
    }

    private func prepararZip(_ abierto: URL, formato nuevoFormato: URL, _ viejos: [Archivo]) throws -> Cambio {
        let propia = abierto.appendingPathComponent(Self.carpetaPropia, isDirectory: true)
        if let escrito = try? String(contentsOf: propia.appendingPathComponent(Self.archivoTitulo), encoding: .utf8) {
            guard escrito.trimmingCharacters(in: .whitespacesAndNewlines) == titulo else { throw Problema.otroJuego }
            let suFormato = propia.appendingPathComponent(Self.archivoFormato)
            let conFormato = existe(suFormato)
            if conFormato { try fm.moveItem(at: suFormato, to: nuevoFormato) }
            try fm.removeItem(at: propia)
            let rutas = Self.archivos(en: abierto).map(\.ruta)
            guard !rutas.isEmpty else { throw Problema.desconocido }
            return Cambio(carpeta: abierto, rutas: rutas, formato: conFormato ? nuevoFormato : nil, esEntera: true, mideDistinto: false)
        }

        // Lo ha hecho otro programa, o alguien a mano. Puede estar dentro de alguna carpeta
        guard !viejos.isEmpty else { throw Problema.nadaGuardado }
        let dentro = Self.archivos(en: abierto).map(\.ruta)
        var prefijo: String?
        for viejo in viejos {
            guard let suyo = dentro.first(where: { $0 == viejo.ruta || $0.hasSuffix("/" + viejo.ruta) }) else { continue }
            prefijo = String(suyo.dropLast(viejo.ruta.count))
            break
        }
        guard let prefijo else { throw Problema.desconocido }
        let raiz = prefijo.isEmpty ? abierto : abierto.appendingPathComponent(prefijo, isDirectory: true)
        let suyos = Self.archivos(en: raiz)
        let distinto = suyos.contains { suyo in viejos.contains { $0.ruta == suyo.ruta && $0.tamano != suyo.tamano } }
        return Cambio(carpeta: raiz, rutas: suyos.map(\.ruta), formato: nil, esEntera: false, mideDistinto: distinto)
    }

    /// «garden (1).dat» y «garden-2.dat» también son «garden.dat», si el juego no tiene uno que se llame así.
    private static func buscar(_ nombre: String, _ viejos: [Archivo]) -> Archivo? {
        func llamados(_ buscado: String) -> [Archivo] { viejos.filter { $0.nombre.lowercased() == buscado.lowercased() } }
        var hallados = llamados(nombre)
        if hallados.isEmpty {
            let base = (nombre as NSString).deletingPathExtension
            let sinNumero = base.replacingOccurrences(of: "\\s*\\(\\d+\\)$|[\\s-]\\d+$", with: "", options: .regularExpression)
            hallados = llamados(sinNumero + String(nombre.dropFirst(base.count)))
        }
        return hallados.count == 1 ? hallados[0] : nil
    }

    /// Pone el cambio en la partida, después de hacer una copia de lo que había. Si falla, se queda como estaba.
    func aplicar(_ cambio: Cambio) throws {
        if !archivos().isEmpty { try copiar(automatica: true) }
        // Se prepara todo al lado de la partida, para cambiarla de golpe
        try borrar(nueva)
        try borrar(anterior)
        do {
            try fm.createDirectory(at: padre, withIntermediateDirectories: true)
            if !cambio.esEntera, existe(carpeta) {
                try fm.copyItem(at: carpeta, to: nueva)
            } else {
                try fm.createDirectory(at: nueva, withIntermediateDirectories: true)
            }
            for ruta in Self.rutas(en: cambio.carpeta) {
                let origen = cambio.carpeta.appendingPathComponent(ruta)
                let destino = nueva.appendingPathComponent(ruta)
                var esCarpeta: ObjCBool = false
                _ = fm.fileExists(atPath: origen.path, isDirectory: &esCarpeta)
                if esCarpeta.boolValue {
                    try fm.createDirectory(at: destino, withIntermediateDirectories: true)
                } else {
                    try borrar(destino)
                    try fm.copyItem(at: origen, to: destino)
                }
            }
        } catch {
            try? borrar(nueva)
            throw error
        }
        let habia = existe(carpeta)
        if habia { try fm.moveItem(at: carpeta, to: anterior) }
        do {
            try fm.moveItem(at: nueva, to: carpeta)
        } catch {
            if habia { try? fm.moveItem(at: anterior, to: carpeta) }
            throw error
        }
        if let suyo = cambio.formato { try Data(contentsOf: suyo).write(to: formato, options: .atomic) }
        try? borrar(anterior)
    }

    // MARK: Copias de seguridad

    func copias() -> [Copia] {
        let nombres = (try? fm.contentsOfDirectory(atPath: carpetaCopias.path)) ?? []
        return nombres.filter { $0.hasSuffix(".zip") }.sorted(by: >).map { nombre in
            let url = carpetaCopias.appendingPathComponent(nombre)
            let datos = try? fm.attributesOfItem(atPath: url.path)
            return Copia(url: url, fecha: datos?[.modificationDate] as? Date ?? Date(), tamano: (datos?[.size] as? NSNumber)?.intValue ?? 0,
                         esAutomatica: nombre.hasSuffix("\(Self.marcaAutomatica).zip"))
        }
    }

    /// - Parameter automatica: solo se quedan las últimas de estas. Las demás no se borran nunca solas
    func copiar(automatica: Bool) throws {
        try fm.createDirectory(at: carpetaCopias, withIntermediateDirectories: true)
        let formatoFecha = DateFormatter()
        formatoFecha.locale = Locale(identifier: "en_US_POSIX")
        formatoFecha.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let nombre = formatoFecha.string(from: Date()) + (automatica ? Self.marcaAutomatica : "")
        // Entera o nada: solo cuenta cuando se llama .zip
        let parte = carpetaCopias.appendingPathComponent("\(nombre).part")
        defer { try? borrar(parte) }
        try comprimir(en: parte)
        try fm.moveItem(at: parte, to: carpetaCopias.appendingPathComponent("\(nombre).zip"))
        if automatica {
            for vieja in copias().filter(\.esAutomatica).dropFirst(Self.maximoAutomaticas) { try? fm.removeItem(at: vieja.url) }
        }
    }

    // MARK: Archivos

    private func existe(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    private func borrar(_ url: URL) throws {
        if existe(url) { try fm.removeItem(at: url) }
    }

    private func vaciar(_ nombre: String) throws -> URL {
        let url = trabajo.appendingPathComponent(nombre, isDirectory: true)
        try borrar(url)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Lo que se ha sacado o descomprimido para importar.
    func limpiar() { try? borrar(trabajo) }

    private static func esZip(_ url: URL) -> Bool {
        guard let archivo = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? archivo.close() }
        return (try? archivo.read(upToCount: 4)) == Data([0x50, 0x4B, 3, 4])
    }

    private func descomprimir(_ zip: URL, en destino: URL) throws {
        // Antes de escribir nada: un .zip pequeño puede ocupar muchísimo al abrirlo
        let archivo = try Archive(url: zip, accessMode: .read)
        var total: UInt64 = 0
        for entrada in archivo {
            let (suma, seSale) = total.addingReportingOverflow(UInt64(entrada.uncompressedSize))
            guard !seSale, suma <= Self.tamanoMaximo else { throw Problema.demasiadoGrande }
            total = suma
        }
        // Rechaza las rutas que se salen de la carpeta
        try fm.unzipItem(at: zip, to: destino)
        // Lo que añade macOS
        try borrar(destino.appendingPathComponent("__MACOSX", isDirectory: true))
        for ruta in Self.rutas(en: destino) where (ruta as NSString).lastPathComponent == ".DS_Store" {
            try borrar(destino.appendingPathComponent(ruta))
        }
    }
}
