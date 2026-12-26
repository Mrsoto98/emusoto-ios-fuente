import Foundation
import ZIPFoundation

/// El progreso de todos los juegos en un solo .zip, sin los juegos (ProgressBackup en Android, que hace y abre los mismos:
/// si cambia el formato, hay que cambiarlo en las dos apps).
///
/// Lo que guardan los juegos va como en la carpeta de cualquier emulador, así que lo encuentra TraerJuegos y sirve para otros:
/// - `cartridges/GB/Juego.gbc.sav`, con su reloj al final si lo tiene
/// - `PSP/SAVEDATA/ULES01505DATA00/…`
/// - `3ds/title/00040000/00086300/data/00000001/…` y `00000001.metadata`
///
/// Los momentos van en `moments/ios/GB/Juego.gbc/0.state`, y solo valen en la app que los hizo.
enum CopiaPartidas {
    struct Ficha: Codable {
        let format: Int
        let app: String
        /// De cada archivo, en milisegundos: las de un .zip dependen de la zona horaria
        var dates: [String: Int64]?
        /// Lo jugado a cada juego, en milisegundos
        var times: [String: Int64]?
        /// De los juegos de PSP y 3DS, por su código, porque sus partidas no lo llevan
        var names: [String: String]?
    }

    struct Momento {
        let numero: Int
        /// N.state, N.png y N.state.logros
        let archivos: [URL]
        let fecha: Date
    }

    struct MomentosJuego {
        let consola: Consola
        let archivo: String
        /// Los de Android no valen en iPhone
        let valen: Bool
        let momentos: [Momento]
    }

    struct Abierta {
        let ficha: Ficha
        /// Donde están las partidas, para TraerJuegos
        let carpetas: [URL]
        let momentos: [MomentosJuego]

        func segundos(_ juego: Juego) -> TimeInterval {
            TimeInterval(ficha.times?[clave(juego.consola, juego.url.lastPathComponent)] ?? 0) / 1000
        }
    }

    enum Problema: Error {
        case noEsCopia
        /// La hizo una versión más nueva de la app
        case masNueva
    }

    private static let plataforma = "ios"
    private static let formato = 1
    private static let archivoFicha = "emusoto.json"
    private static let deCartucho = "cartridges"
    private static let deMomentos = "moments"
    private static let dePSP = "PSP/SAVEDATA"
    private static let deTres = "3ds/title"
    /// Mucho más de lo que ocupan todas las partidas de nadie, pero menos de lo que llenaría el móvil por error
    private static let maximo: UInt64 = 24 * 1024 * 1024 * 1024
    private static var fm: FileManager { .default }
    private static var trabajo: URL { fm.temporaryDirectory.appendingPathComponent("copia-partidas", isDirectory: true) }

    /// Los nombres de las consolas en Android
    private static let consolas: [(String, Consola)] = [("GB", .gb), ("GBA", .gba), ("NDS", .ds), ("PSP", .psp), ("N3DS", .tres)]

    private static func clave(_ consola: Consola, _ archivo: String) -> String {
        (consolas.first { $0.1 == consola }?.0 ?? "") + "/" + archivo
    }

    // MARK: Hacer

    /// Tarda: fuera del hilo principal y sin ningún juego abierto.
    /// - Returns: el archivo y cuántos juegos lleva. nil: aún no hay nada guardado
    static func hacer(biblioteca: [Juego], alPasar: (String) -> Void) throws -> (url: URL, juegos: Int)? {
        limpiar()
        // Copiar dentro del móvil no ocupa más, y así nada cambia mientras se comprime
        let todo = trabajo.appendingPathComponent("todo", isDirectory: true)
        defer { try? fm.removeItem(at: todo) }
        try fm.createDirectory(at: todo, withIntermediateDirectories: true)
        let raiz = TraerJuegos.raizPartidas
        var ficha = Ficha(format: formato, app: plataforma)
        var tiempos: [String: Int64] = [:]
        var nombres: [String: String] = [:]

        let psp = raiz.appendingPathComponent(dePSP, isDirectory: true)
        let codigos = Set(((try? fm.contentsOfDirectory(atPath: psp.path)) ?? []).compactMap(TraerJuegos.codigoPSP))
        if !codigos.isEmpty { try copiar(psp, a: todo.appendingPathComponent(dePSP, isDirectory: true)) }
        let titulos = try copiarTres(raiz, a: todo.appendingPathComponent(deTres, isDirectory: true))

        var juegos = 0
        for juego in biblioteca {
            alPasar(juego.nombre)
            let suya = clave(juego.consola, juego.url.lastPathComponent)
            var hay = false
            switch juego.consola {
            case .gb, .gba, .ds:
                hay = try copiarCartucho(juego, raiz, a: todo.appendingPathComponent("\(deCartucho)/\(suya).sav"))
            case .psp:
                if !codigos.isEmpty, let codigo = PortadasDiscos.codigosPSP(de: juego.url).first(where: codigos.contains) {
                    nombres[codigo] = juego.nombre
                    hay = true
                }
            case .tres:
                if !titulos.isEmpty, let titulo = PortadasDiscos.titulo3DS(juego.url), titulos.contains(titulo) {
                    nombres[String(format: "%016llX", titulo)] = juego.nombre
                    hay = true
                }
            }
            // Lo que había antes de empezar de nuevo no es progreso
            for ranura in Momentos.ranuras(juego) where ranura.existe && ranura.numero != Momentos.anterior {
                let carpeta = todo.appendingPathComponent("\(deMomentos)/\(plataforma)/\(suya)", isDirectory: true)
                for archivo in [ranura.estado, ranura.foto, ranura.logros] where fm.fileExists(atPath: archivo.path) {
                    try copiar(archivo, a: carpeta.appendingPathComponent(archivo.lastPathComponent))
                }
                hay = true
            }
            guard hay else { continue }
            juegos += 1
            let segundos = Historial.segundos(juego)
            if segundos > 0 { tiempos[suya] = Int64(segundos * 1000) }
        }
        guard juegos > 0 || !codigos.isEmpty || !titulos.isEmpty else { return nil }

        ficha.dates = fechas(todo)
        ficha.times = tiempos
        ficha.names = nombres
        try JSONEncoder().encode(ficha).write(to: todo.appendingPathComponent(archivoFicha))
        let hoy = DateFormatter()
        hoy.locale = Locale(identifier: "en_US_POSIX")
        hoy.dateFormat = "yyyy-MM-dd"
        let destino = trabajo.appendingPathComponent("emusoto-partidas-\(hoy.string(from: Date())).zip")
        try fm.zipItem(at: todo, to: destino, shouldKeepParent: false, compressionMethod: .deflate)
        return (destino, max(juegos, 1))
    }

    /// Lo que se hizo para dar o recuperar una copia ya no hace falta.
    static func limpiar() { try? fm.removeItem(at: trabajo) }

    private static func copiar(_ origen: URL, a destino: URL) throws {
        try fm.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: origen, to: destino)
    }

    private static func copiarCartucho(_ juego: Juego, _ raiz: URL, a destino: URL) throws -> Bool {
        let memoria = TraerJuegos.memoria(juego, raiz)
        guard fm.fileExists(atPath: memoria.path) else { return false }
        var datos = try Data(contentsOf: memoria)
        // Los motores la escriben en blanco al abrir el juego, antes de que se guarde nada
        guard !Cartucho.vacia(datos) else { return false }
        if juego.consola == .gb, let reloj = try? Data(contentsOf: memoria.deletingPathExtension().appendingPathExtension("rtc")),
           Cartucho.cabeReloj(datos, reloj) { datos += reloj }
        try fm.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
        try datos.write(to: destino)
        if let fecha = try fm.attributesOfItem(atPath: memoria.path)[.modificationDate] {
            try fm.setAttributes([.modificationDate: fecha], ofItemAtPath: destino.path)
        }
        return true
    }

    /// - Returns: los números de los juegos con algo guardado
    private static func copiarTres(_ raiz: URL, a destino: URL) throws -> Set<UInt64> {
        let sinNumero = String(repeating: "0", count: 32)
        let tarjeta = raiz.appendingPathComponent("Azahar/sdmc/Nintendo 3DS/\(sinNumero)/\(sinNumero)/title", isDirectory: true)
        var titulos: Set<UInt64> = []
        for alto in (try? fm.contentsOfDirectory(atPath: tarjeta.path)) ?? [] {
            for bajo in (try? fm.contentsOfDirectory(atPath: tarjeta.appendingPathComponent(alto).path)) ?? [] {
                guard let titulo = UInt64(alto + bajo, radix: 16), !PartidaTres(titulo: titulo).archivos().isEmpty else { continue }
                titulos.insert(titulo)
                let datos = "\(alto)/\(bajo)/data"
                for cosa in ["00000001", "00000001.metadata"] {
                    let origen = tarjeta.appendingPathComponent("\(datos)/\(cosa)")
                    if fm.fileExists(atPath: origen.path) { try copiar(origen, a: destino.appendingPathComponent("\(datos)/\(cosa)")) }
                }
            }
        }
        return titulos
    }

    private static func fechas(_ carpeta: URL) -> [String: Int64] {
        var fechas: [String: Int64] = [:]
        for ruta in (try? fm.subpathsOfDirectory(atPath: carpeta.path)) ?? [] {
            let datos = try? fm.attributesOfItem(atPath: carpeta.appendingPathComponent(ruta).path)
            guard datos?[.type] as? FileAttributeType == .typeRegular, let fecha = datos?[.modificationDate] as? Date else { continue }
            fechas[ruta] = Int64(fecha.timeIntervalSince1970 * 1000)
        }
        return fechas
    }

    // MARK: Abrir

    static func esCopia(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "zip", let zip = try? Archive(url: url, accessMode: .read) else { return false }
        return zip.contains { $0.path == archivoFicha }
    }

    /// Lo que se saca se queda en la carpeta temporal hasta `limpiar`.
    static func abrir(_ url: URL) throws -> Abierta {
        limpiar()
        try fm.createDirectory(at: trabajo, withIntermediateDirectories: true)
        // Puede estar en la nube: así se espera a que llegue entera
        let copia = trabajo.appendingPathComponent("copia.zip")
        var error: NSError?
        var alCopiar: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [.withoutChanges], error: &error) { leida in
            do { try fm.copyItem(at: leida, to: copia) } catch { alCopiar = error }
        }
        if let fallo = error ?? alCopiar { throw fallo }
        defer { try? fm.removeItem(at: copia) }

        guard let zip = try? Archive(url: copia, accessMode: .read) else { throw Problema.noEsCopia }
        var total: UInt64 = 0
        var conFicha = false
        // Antes de escribir nada: un .zip pequeño puede ocupar muchísimo al abrirlo
        for entrada in zip {
            let (suma, seSale) = total.addingReportingOverflow(UInt64(entrada.uncompressedSize))
            guard !seSale, suma <= maximo else { throw Problema.noEsCopia }
            total = suma
            if entrada.path == archivoFicha { conFicha = true }
        }
        guard conFicha else { throw Problema.noEsCopia }
        let todo = trabajo.appendingPathComponent("todo", isDirectory: true)
        try fm.createDirectory(at: todo, withIntermediateDirectories: true)
        // Rechaza las rutas que se salen de la carpeta y los archivos estropeados
        try fm.unzipItem(at: copia, to: todo)

        guard let ficha = try? JSONDecoder().decode(Ficha.self, from: Data(contentsOf: todo.appendingPathComponent(archivoFicha))) else { throw Problema.noEsCopia }
        guard ficha.format <= formato else { throw Problema.masNueva }
        for (ruta, fecha) in ficha.dates ?? [:] where !ruta.split(separator: "/").contains("..") {
            let archivo = todo.appendingPathComponent(ruta)
            try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: TimeInterval(fecha) / 1000)], ofItemAtPath: archivo.path)
        }
        let carpetas = [deCartucho, "PSP", "3ds"].map { todo.appendingPathComponent($0, isDirectory: true) }.filter { fm.fileExists(atPath: $0.path) }
        return Abierta(ficha: ficha, carpetas: carpetas, momentos: momentos(todo.appendingPathComponent(deMomentos, isDirectory: true)))
    }

    /// De qué consola es una partida de cartucho, por la carpeta en la que está. nil: no es de una copia
    static func consola(de partida: URL) -> Consola? {
        let carpeta = partida.deletingLastPathComponent()
        guard carpeta.deletingLastPathComponent().lastPathComponent == deCartucho,
              carpeta.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == trabajo.lastPathComponent else { return nil }
        return consolas.first { $0.0 == carpeta.lastPathComponent }?.1
    }

    private static func momentos(_ carpeta: URL) -> [MomentosJuego] {
        func dentro(_ url: URL) -> [URL] { (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] }
        var hechos: [MomentosJuego] = []
        for app in dentro(carpeta) {
            for deConsola in dentro(app) {
                guard let consola = consolas.first(where: { $0.0 == deConsola.lastPathComponent })?.1 else { continue }
                for juego in dentro(deConsola) {
                    let archivos = dentro(juego)
                    let momentos: [Momento] = archivos.filter { $0.pathExtension == "state" }.compactMap { estado in
                        guard let numero = Int(estado.deletingPathExtension().lastPathComponent), 0...Momentos.ultima ~= numero else { return nil }
                        let nombres = ["\(numero).state", "\(numero).png", "\(numero).state.logros"]
                        let fecha = (try? fm.attributesOfItem(atPath: estado.path))?[.modificationDate] as? Date
                        return Momento(numero: numero, archivos: archivos.filter { nombres.contains($0.lastPathComponent) }, fecha: fecha ?? Date())
                    }
                    guard !momentos.isEmpty else { continue }
                    hechos.append(MomentosJuego(consola: consola, archivo: juego.lastPathComponent, valen: app.lastPathComponent == plataforma, momentos: momentos))
                }
            }
        }
        return hechos
    }
}
