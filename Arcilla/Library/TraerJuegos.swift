import Foundation
import ZIPFoundation

/// Los juegos y las partidas que hay en la carpeta de otro emulador (GameImport en Android).
///
/// iOS no deja mirar dentro de otras apps: solo se ve la carpeta, o los archivos, que elige el jugador. De ahí solo se copia,
/// nunca se cambia ni se borra nada.
enum TraerJuegos {
    /// Lo que se ha encontrado de la partida de un juego.
    struct Partida {
        enum Clase {
            /// .sav, .srm o .dsv, de un cartucho de Game Boy, GBA o DS
            case cartucho(URL)
            /// Las carpetas de PSP/SAVEDATA de un mismo juego
            case psp([URL])
            /// La carpeta con lo que guarda un juego de 3DS, y su ficha
            case tres(titulo: UInt64, datos: URL, formato: URL?)
        }

        let clase: Clase
        let nombre: String
        let fecha: Date
        /// Solo se sabe en las copias de emusoto
        var consola: Consola?
    }

    enum Eleccion {
        case conservar, deCero, noTraer
    }

    struct Hallado: Identifiable {
        /// El archivo que hay que copiar a emusoto. nil: el juego ya está
        let archivo: URL?
        let destino: String
        let consola: Consola?
        let nombre: String
        let tamano: Int
        /// Con qué nombres se le puede reconocer una partida
        let nombres: [String]
        var partida: Partida?
        /// En emusoto ya hay una partida de este juego
        var conProgreso: Bool
        var eleccion: Eleccion
        /// Solo en las copias de emusoto: los de otro emulador no valen aquí
        var momentos: [CopiaPartidas.Momento] = []
        var id: String { destino }
        /// Los que ya estaban y no traen partida solo sirven para decir de quién es una suelta
        var seVe: Bool { archivo != nil || traeProgreso }
        var traeProgreso: Bool { partida != nil || !momentos.isEmpty }
        var fechaProgreso: Date? { ([partida?.fecha] + momentos.map { Optional($0.fecha) }).compactMap { $0 }.max() }

        mutating func poner(_ nueva: Partida) {
            partida = nueva
            // Lo que ya se ha jugado aquí no se cambia si no se pide
            eleccion = conProgreso ? .deCero : .conservar
        }
    }

    struct Resultado {
        var juegos: [Hallado] = []
        /// Partidas de cartucho que no se sabe de qué juego son
        var sueltas: [Partida] = []
        /// Partidas de PSP y 3DS cuyo juego no está
        var sinJuego: [String] = []
        /// Los guardados rápidos solo valen en el emulador que los hizo
        var momentos = 0
        /// Si es una copia de emusoto y no otro emulador
        var copia: CopiaPartidas.Abierta?
        /// Juegos de una copia de Android en los que nunca se guardó dentro del juego: aquí no se pueden recuperar
        var soloMomentos: [String] = []
        /// De los juegos de PSP y 3DS de una copia, por su código
        fileprivate var nombres: [String: String] = [:]
    }

    enum Problema: Error { case carpetaPropia }

    private static let deCartucho: Set<String> = ["sav", "srm", "dsv"]
    private static let maximoCartucho = 16 * 1024 * 1024
    private static var fm: FileManager { .default }

    // MARK: Buscar

    /// Tarda con carpetas grandes: fuera del hilo principal.
    static func buscar(en elegidos: [URL], biblioteca: [Juego], partidas: URL = raizPartidas, nombres: [String: String] = [:]) throws -> Resultado {
        let propia = Juegos.carpeta.resolvingSymlinksInPath().path
        var archivos: [URL] = []
        var tres: [Partida] = []
        for url in elegidos {
            let real = url.resolvingSymlinksInPath().path
            if real == propia || real.hasPrefix(propia + "/") { throw Problema.carpetaPropia }
            guard esCarpeta(url) else {
                archivos.append(url)
                continue
            }
            guard let lista = fm.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
            for case let cosa as URL in lista {
                // La de emusoto puede estar dentro de la elegida
                if cosa.resolvingSymlinksInPath().path == propia { lista.skipDescendants(); continue }
                if !esCarpeta(cosa) { archivos.append(cosa); continue }
                if let titulo = titulo3DS(cosa.path) {
                    if let partida = partidaTres(cosa, titulo) { tres.append(partida) }
                    lista.skipDescendants()
                }
            }
        }

        var hecho = Resultado()
        hecho.nombres = nombres
        var cartuchos: [Partida] = []
        var psp: [String: [URL]] = [:]
        for archivo in archivos {
            let ext = archivo.pathExtension.lowercased()
            if deCartucho.contains(ext) {
                if let partida = partidaCartucho(archivo) { cartuchos.append(partida) }
            } else if archivo.lastPathComponent.uppercased() == "PARAM.SFO" {
                let carpeta = archivo.deletingLastPathComponent()
                if let codigo = codigoPSP(carpeta.lastPathComponent) { psp[codigo, default: []].append(carpeta) }
            } else if esMomento(ext) {
                hecho.momentos += 1
            } else if let juego = juego(archivo, biblioteca, partidas), !hecho.juegos.contains(where: { $0.id == juego.id }) {
                hecho.juegos.append(juego)
            }
        }
        // También pueden ser de los que ya están en emusoto
        for juego in biblioteca {
            hecho.juegos.append(Hallado(archivo: nil, destino: juego.url.lastPathComponent, consola: juego.consola, nombre: juego.nombre, tamano: 0,
                                        nombres: [juego.nombre], partida: nil, conProgreso: conProgreso(juego, partidas), eleccion: .deCero))
        }
        repartir(cartuchos, &hecho)
        repartir(psp: psp, &hecho)
        repartir(tres: tres, &hecho)
        ordenar(&hecho.juegos)
        return hecho
    }

    private static func ordenar(_ juegos: inout [Hallado]) {
        juegos.sort { a, b in
            // Primero los que traen algo que decidir
            if a.traeProgreso != b.traeProgreso { return a.traeProgreso }
            return a.nombre.localizedCaseInsensitiveCompare(b.nombre) == .orderedAscending
        }
    }

    /// Lo que hay en una copia de emusoto, de iPhone o de Android. Tarda con copias grandes: fuera del hilo principal.
    static func buscarCopia(_ url: URL, biblioteca: [Juego]) throws -> Resultado {
        let copia = try CopiaPartidas.abrir(url)
        var hecho = try buscar(en: copia.carpetas, biblioteca: biblioteca, nombres: copia.ficha.names ?? [:])
        for i in hecho.juegos.indices {
            let juego = Juego(url: Juegos.carpeta.appendingPathComponent(hecho.juegos[i].destino))
            hecho.juegos[i].conProgreso = hecho.juegos[i].conProgreso || Momentos.ranuras(juego).contains(where: \.existe)
        }
        for grupo in copia.momentos {
            let posibles = hecho.juegos.indices.filter { hecho.juegos[$0].consola == grupo.consola }
            guard let i = cual(grupo.archivo, entre: posibles, hecho.juegos) else {
                hecho.sinJuego.append((grupo.archivo as NSString).deletingPathExtension)
                continue
            }
            if grupo.valen {
                hecho.juegos[i].momentos = grupo.momentos
            } else if hecho.juegos[i].partida == nil {
                hecho.soloMomentos.append(hecho.juegos[i].nombre)
            }
        }
        for i in hecho.juegos.indices {
            hecho.juegos[i].eleccion = hecho.juegos[i].traeProgreso && !hecho.juegos[i].conProgreso ? .conservar : .deCero
        }
        // Las que podrían ser de un juego con otro nombre se preguntan. Las demás basta con decirlas
        func suJuego(_ partida: Partida) -> String { ((partida.nombre as NSString).deletingPathExtension as NSString).deletingPathExtension }
        let juegos = hecho.juegos
        let sueltas = hecho.sueltas.filter { partida in juegos.contains { $0.partida == nil && puede(partida, $0) } }
        let preguntadas = Set(sueltas.map(suJuego))
        let faltan = hecho.sueltas.map(suJuego) + hecho.sinJuego
        hecho.sueltas = sueltas
        hecho.sinJuego = Set(faltan).subtracting(preguntadas).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        hecho.copia = copia
        ordenar(&hecho.juegos)
        return hecho
    }

    /// El mismo archivo, si está, o uno que se llame parecido.
    private static func cual(_ archivo: String, entre posibles: [Int], _ juegos: [Hallado]) -> Int? {
        if let igual = posibles.first(where: { igual(juegos[$0].destino, archivo) }) { return igual }
        // Emparejar espera el nombre de una partida
        let nombre = (archivo as NSString).deletingPathExtension + ".sav"
        return Emparejar.cual(nombre, entre: posibles.map { juegos[$0].nombres }).map { posibles[$0] }
    }

    private static func juego(_ archivo: URL, _ biblioteca: [Juego], _ partidas: URL) -> Hallado? {
        var destino = archivo.lastPathComponent
        let ext = archivo.pathExtension.lowercased()
        var nombres = [archivo.deletingPathExtension().lastPathComponent]
        var consola = Consola.de(archivo)
        /// Con qué nombres se quedan los juegos al traerlos: los de un .zip salen de él
        var deDentro: [String]?
        if destino.lowercased() == "eboot.pbp" {
            // Se llaman todos igual: los distingue su carpeta
            let madre = archivo.deletingLastPathComponent().lastPathComponent
            destino = madre + ".pbp"
            nombres = [madre]
        } else if ext == "zip" {
            // Los emuladores tienen muchos .zip que no son juegos
            guard let dentro = juegosDelZip(archivo), let primero = dentro.first else { return nil }
            consola = Consola.de(primero)
            nombres += dentro.map { $0.deletingPathExtension().lastPathComponent }
            deDentro = dentro.map(\.lastPathComponent)
            if dentro.contains(where: { d in biblioteca.contains { igual($0.url.lastPathComponent, d.lastPathComponent) } }) { return nil }
        } else if ext != "7z", consola == nil {
            return nil
        }
        if biblioteca.contains(where: { igual($0.url.lastPathComponent, destino) }) { return nil }
        return Hallado(archivo: archivo, destino: destino, consola: consola, nombre: (destino as NSString).deletingPathExtension,
                       tamano: medida(archivo), nombres: nombres, partida: nil,
                       // Se quitó el juego, pero no lo que tenía guardado
                       conProgreso: (deDentro ?? (ext == "7z" ? [] : [destino])).contains { conProgreso(Juego(url: Juegos.carpeta.appendingPathComponent($0)), partidas) },
                       eleccion: .deCero)
    }

    private static func juegosDelZip(_ url: URL) -> [URL]? {
        guard let zip = try? Archive(url: url, accessMode: .read) else { return nil }
        return zip.filter { $0.type == .file && !$0.path.hasPrefix("__MACOSX") }.map { URL(fileURLWithPath: "/" + $0.path) }
            .filter { Juegos.extensiones.contains($0.pathExtension.lowercased()) }
    }

    private static func partidaCartucho(_ url: URL) -> Partida? {
        let tamano = medida(url)
        guard tamano > 0, tamano <= maximoCartucho, let datos = leer(url), Cartucho.limpiar(datos, consola: nil) != nil else { return nil }
        return Partida(clase: .cartucho(url), nombre: url.lastPathComponent, fecha: fecha(url), consola: CopiaPartidas.consola(de: url))
    }

    private static func partidaTres(_ carpeta: URL, _ titulo: UInt64) -> Partida? {
        guard let dentro = try? fm.subpathsOfDirectory(atPath: carpeta.path), !dentro.isEmpty else { return nil }
        let formato = carpeta.appendingPathExtension("metadata")
        let ultima = dentro.map { fecha(carpeta.appendingPathComponent($0)) }.max()
        return Partida(clase: .tres(titulo: titulo, datos: carpeta, formato: fm.fileExists(atPath: formato.path) ? formato : nil),
                       nombre: String(format: "%016llX", titulo), fecha: ultima ?? fecha(carpeta))
    }

    /// …/title/00040000/00086300/data/00000001, como en la tarjeta de la consola.
    static func titulo3DS(_ ruta: String) -> UInt64? {
        let partes = ruta.split(separator: "/")
        guard partes.count >= 5, partes[partes.count - 1] == "00000001", partes[partes.count - 2] == "data", partes[partes.count - 5] == "title" else { return nil }
        let alto = partes[partes.count - 4], bajo = partes[partes.count - 3]
        guard alto.count == 8, bajo.count == 8 else { return nil }
        return UInt64(alto + bajo, radix: 16)
    }

    /// Las partidas de PSP van en carpetas que empiezan por el código del juego, como ULES01505DATA00.
    static func codigoPSP(_ carpeta: String) -> String? {
        let codigo = carpeta.prefix(9).uppercased()
        guard codigo.count == 9, codigo.prefix(4).allSatisfy({ $0.isASCII && $0.isLetter }), codigo.suffix(5).allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return codigo
    }

    /// Lo que guardan otros emuladores, y no el juego.
    static func esMomento(_ ext: String) -> Bool {
        ext.range(of: "^(state\\d*|ss\\d|svs|sgm|dst|ds\\d|ml\\d|ppst|cst)$", options: .regularExpression) != nil
    }

    // MARK: De quién es cada partida

    private static func repartir(_ cartuchos: [Partida], _ hecho: inout Resultado) {
        // Si hay varias de un juego vale la última que se jugó
        for partida in cartuchos.sorted(by: { $0.fecha > $1.fecha }) {
            let posibles = hecho.juegos.indices.filter { puede(partida, hecho.juegos[$0]) }
            let hallado: Int? = partida.consola == nil
                ? Emparejar.cual(partida.nombre, entre: posibles.map { hecho.juegos[$0].nombres }).map { posibles[$0] }
                : cual((partida.nombre as NSString).deletingPathExtension, entre: posibles, hecho.juegos)
            guard let suyo = hallado else {
                if !hecho.sueltas.contains(where: { $0.nombre == partida.nombre }) { hecho.sueltas.append(partida) }
                continue
            }
            if hecho.juegos[suyo].partida == nil { hecho.juegos[suyo].poner(partida) }
        }
        hecho.sueltas.sort { $0.nombre.localizedCaseInsensitiveCompare($1.nombre) == .orderedAscending }
    }

    /// Si una partida de cartucho puede ser de ese juego, por su consola.
    static func puede(_ partida: Partida, _ juego: Hallado) -> Bool {
        guard case .cartucho(let url) = partida.clase else { return false }
        if let suya = partida.consola { return juego.consola == suya }
        // Dentro de un .7z puede haber cualquiera
        guard let consola = juego.consola else { return true }
        return url.pathExtension.lowercased() == "dsv" ? consola == .ds : [.gb, .gba, .ds].contains(consola)
    }

    private static func repartir(psp: [String: [URL]], _ hecho: inout Resultado) {
        guard !psp.isEmpty else { return }
        var faltan = psp
        for i in hecho.juegos.indices where hecho.juegos[i].consola == .psp {
            let archivo = hecho.juegos[i].archivo ?? Juegos.carpeta.appendingPathComponent(hecho.juegos[i].destino)
            let codigos = PortadasDiscos.codigosPSP(de: archivo)
            guard let codigo = codigos.first(where: { faltan[$0] != nil }), let carpetas = faltan.removeValue(forKey: codigo) else { continue }
            hecho.juegos[i].poner(Partida(clase: .psp(carpetas), nombre: codigo, fecha: carpetas.map(fecha).max() ?? Date()))
        }
        hecho.sinJuego += faltan.keys.sorted().map { hecho.nombres[$0] ?? "PSP · \($0)" }
    }

    private static func repartir(tres: [Partida], _ hecho: inout Resultado) {
        guard !tres.isEmpty else { return }
        var faltan = tres
        for i in hecho.juegos.indices where hecho.juegos[i].consola == .tres {
            let archivo = hecho.juegos[i].archivo ?? Juegos.carpeta.appendingPathComponent(hecho.juegos[i].destino)
            guard let suyo = PortadasDiscos.titulo3DS(archivo) else { continue }
            func es(_ p: Partida) -> Bool { if case .tres(let t, _, _) = p.clase { return t == suyo } else { return false } }
            guard let mejor = faltan.filter(es).max(by: { $0.fecha < $1.fecha }) else { continue }
            faltan.removeAll(where: es)
            hecho.juegos[i].poner(mejor)
        }
        hecho.sinJuego += faltan.map { hecho.nombres[$0.nombre] ?? "3DS · \($0.nombre)" }.sorted()
    }

    // MARK: Traer

    /// Copia el juego, si no estaba, y su partida, si se quiere conservar.
    static func traer(_ hallado: Hallado, partidas: URL = raizPartidas, alDescomprimir: (Progress?) -> Void = { _ in }) throws {
        guard hallado.eleccion != .noTraer else { return }
        var puesto = hallado.destino
        if let archivo = hallado.archivo {
            let nombres = try Juegos.importar(archivo, como: hallado.destino, alDescomprimir: alDescomprimir)
            // En un archivo comprimido puede haber más de uno
            let suyo = hallado.partida.flatMap { p in
                Emparejar.cual(p.nombre, entre: nombres.map { [($0 as NSString).deletingPathExtension] }).map { nombres[$0] }
            }
            guard let nombre = suyo ?? nombres.first else { return }
            puesto = nombre
        }
        guard hallado.eleccion == .conservar, hallado.traeProgreso else { return }
        let juego = Juego(url: Juegos.carpeta.appendingPathComponent(puesto))
        if let partida = hallado.partida { try poner(partida, en: juego, partidas) }
        // Volver a donde se dejó traería la partida de antes, que el juego tenía en su memoria
        Momentos.guardarAnterior(juego)
        Momentos.borrar(Momentos.rapida(juego))
        for momento in hallado.momentos { try poner(momento, en: juego, partidas) }
    }

    private static func poner(_ momento: CopiaPartidas.Momento, en juego: Juego, _ raiz: URL) throws {
        let carpeta = Momentos.carpeta(juego)
        try fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let viejos = Ranura(numero: momento.numero, estado: carpeta.appendingPathComponent("\(momento.numero).state"),
                            foto: carpeta.appendingPathComponent("\(momento.numero).png"))
        try copiaDe([viejos.estado, viejos.foto, viejos.logros], juego, raiz)
        Momentos.borrar(viejos)
        // El momento, el último: sin él, lo demás no se usa
        for archivo in momento.archivos.sorted(by: { a, _ in a.pathExtension != "state" }) {
            try fm.copyItem(at: archivo, to: carpeta.appendingPathComponent(archivo.lastPathComponent))
        }
        try? fm.setAttributes([.modificationDate: momento.fecha], ofItemAtPath: viejos.estado.path)
    }

    private struct NoVale: Error {}

    private static func poner(_ partida: Partida, en juego: Juego, _ raiz: URL) throws {
        switch partida.clase {
        case .cartucho(let url):
            guard [.gb, .gba, .ds].contains(juego.consola), let datos = leer(url),
                  let limpia = Cartucho.limpiar(datos, consola: juego.consola) else { throw NoVale() }
            let destino = memoria(juego, raiz)
            let reloj = destino.deletingPathExtension().appendingPathExtension("rtc")
            try fm.createDirectory(at: destino.deletingLastPathComponent(), withIntermediateDirectories: true)
            try copiaDe([destino, reloj], juego, raiz)
            try limpia.partida.write(to: destino, options: .atomic)
            // El de antes contaba para la otra partida
            try? fm.removeItem(at: reloj)
            try limpia.reloj?.write(to: reloj, options: .atomic)
            // Con su fecha: por ella se sabe si un momento es de antes o de después (Momentos.sePuedeSeguir)
            if partida.consola != nil { try? fm.setAttributes([.modificationDate: partida.fecha], ofItemAtPath: destino.path) }
        case .psp(let carpetas):
            guard juego.consola == .psp else { throw NoVale() }
            let todas = raiz.appendingPathComponent("PSP/SAVEDATA", isDirectory: true)
            try fm.createDirectory(at: todas, withIntermediateDirectories: true)
            for carpeta in carpetas {
                let destino = todas.appendingPathComponent(carpeta.lastPathComponent, isDirectory: true)
                // Primero se copia entera aparte: si falla, la que había sigue bien
                let parte = fm.temporaryDirectory.appendingPathComponent("psp-\(UUID().uuidString)", isDirectory: true)
                defer { try? fm.removeItem(at: parte) }
                try fm.copyItem(at: carpeta, to: parte)
                try copiaDe([destino], juego, raiz)
                if fm.fileExists(atPath: destino.path) { try fm.removeItem(at: destino) }
                try fm.moveItem(at: parte, to: destino)
            }
        case .tres(let titulo, let datos, let formato):
            guard juego.consola == .tres else { throw NoVale() }
            let suya = PartidaTres(titulo: titulo, partidas: raiz)
            try suya.aplicar(suya.entera(datos, formato: formato))
        }
    }

    /// Lo que había se queda en Partidas → Copias.
    private static func copiaDe(_ cosas: [URL], _ juego: Juego, _ raiz: URL) throws {
        let hay = cosas.filter { fm.fileExists(atPath: $0.path) }
        guard !hay.isEmpty else { return }
        let formato = DateFormatter()
        formato.locale = Locale(identifier: "en_US_POSIX")
        formato.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let copia = raiz.appendingPathComponent("Copias/\(juego.url.pathExtension.lowercased())/\(juego.nombre)/\(formato.string(from: Date()))", isDirectory: true)
        try fm.createDirectory(at: copia, withIntermediateDirectories: true)
        for cosa in hay { try fm.copyItem(at: cosa, to: copia.appendingPathComponent(cosa.lastPathComponent)) }
    }

    // MARK: Lo que ya hay en emusoto

    static var raizPartidas: URL { Juegos.carpeta.appendingPathComponent("Partidas", isDirectory: true) }

    /// La misma ruta que usa EmuCore.
    static func memoria(_ juego: Juego, _ raiz: URL) -> URL {
        raiz.appendingPathComponent("\(juego.url.pathExtension.lowercased())/\(juego.nombre).srm")
    }

    private static func conProgreso(_ juego: Juego, _ raiz: URL) -> Bool {
        switch juego.consola {
        case .gb, .gba, .ds:
            // Los motores la escriben en blanco al abrir el juego, antes de que se guarde nada
            guard let datos = try? Data(contentsOf: memoria(juego, raiz)) else { return false }
            return !Cartucho.vacia(datos)
        case .psp:
            let hay = (try? fm.contentsOfDirectory(atPath: raiz.appendingPathComponent("PSP/SAVEDATA").path)) ?? []
            guard !hay.isEmpty else { return false }
            let codigos = PortadasDiscos.codigosPSP(de: juego.url)
            return hay.contains { carpeta in codigoPSP(carpeta).map(codigos.contains) ?? false }
        case .tres:
            return PortadasDiscos.titulo3DS(juego.url).map { !PartidaTres(titulo: $0, partidas: raiz).archivos().isEmpty } ?? false
        }
    }

    // MARK: Archivos

    private static func esCarpeta(_ url: URL) -> Bool {
        var es: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &es) && es.boolValue
    }

    private static func medida(_ url: URL) -> Int {
        ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    private static func fecha(_ url: URL) -> Date {
        (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? Date(timeIntervalSince1970: 0)
    }

    private static func igual(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }

    /// Si está en iCloud o Drive, espera a que se descargue.
    private static func leer(_ url: URL) -> Data? {
        var datos: Data?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [.withoutChanges], error: &error) { datos = try? Data(contentsOf: $0) }
        return datos
    }
}

/// Las partidas de cartucho: cada emulador les añade algo suyo al final (SaveCleaner en Android).
enum Cartucho {
    /// Lo que puede medir la memoria de un cartucho de Game Boy o GBA
    private static let medidas: Set<Int> = [512, 2048, 8192, 32768, 65536, 131072]
    private static let pieDeSmuME = 122

    /// La memoria del cartucho tal cual, y su reloj si lo trae. nil: no hay nada guardado, o no se entiende.
    /// - Parameter consola: nil si aún no se sabe
    static func limpiar(_ datos: Data, consola: Consola?) -> (partida: Data, reloj: Data?)? {
        var partida = Data(datos)
        var reloj: Data?
        // no$gba la comprime a su manera
        if partida.starts(with: Data("NocashGbaBackupMediaSavDataFile".utf8)) { return nil }
        if partida.count > pieDeSmuME, partida.suffix(16) == Data("|-DESMUME SAVE-|".utf8) {
            partida = Data(partida.dropLast(pieDeSmuME))
        } else if consola == .gb, let pie = [48, 44].first(where: { medidas.contains(partida.count - $0) }) {
            // El reloj de Pokémon Oro, Plata y Cristal. Los emuladores antiguos escriben la hora más corta
            reloj = Data(partida.suffix(pie)) + Data(count: 48 - pie)
            partida = Data(partida.dropLast(pie))
        } else if consola == .gba, medidas.contains(partida.count - 16) {
            partida = Data(partida.dropLast(16))
        }
        return vacia(partida) ? nil : (partida, reloj)
    }

    /// Si se puede poner detrás de la memoria para que `limpiar` lo sepa sacar.
    static func cabeReloj(_ partida: Data, _ reloj: Data) -> Bool { reloj.count == 48 && medidas.contains(partida.count) }

    /// Todos los bytes iguales: el juego aún no ha guardado.
    static func vacia(_ datos: Data) -> Bool {
        guard let primero = datos.first else { return true }
        return datos.allSatisfy { $0 == primero }
    }
}

/// De qué juego es una partida, por su nombre (SaveMatcher en Android).
enum Emparejar {
    /// - Parameter juegos: los nombres de cada uno, sin extensión
    /// - Returns: cuál es. nil si no es de ninguno, o si puede ser de varios
    static func cual(_ partida: String, entre juegos: [[String]]) -> Int? {
        let nombre = sinExtension(partida)
        // De más seguro a menos: igual, sin el «(1)» de las copias, y sin la región
        for forma in [igualado, sinCopia, sinRegion] {
            let buscado = forma(nombre)
            guard !buscado.isEmpty else { continue }
            let hallados = juegos.indices.filter { i in juegos[i].contains { forma($0) == buscado } }
            if hallados.count == 1 { return hallados[0] }
            if hallados.count > 1 { return nil }
        }
        return nil
    }

    /// «Juego.sav» y «Juego.gba.sav»
    private static func sinExtension(_ archivo: String) -> String {
        let nombre = (archivo as NSString).deletingPathExtension
        return Juegos.extensiones.contains((nombre as NSString).pathExtension.lowercased()) ? (nombre as NSString).deletingPathExtension : nombre
    }

    private static func igualado(_ nombre: String) -> String {
        nombre.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func sinCopia(_ nombre: String) -> String {
        igualado(nombre).replacingOccurrences(of: "\\s*\\(\\d+\\)$", with: "", options: .regularExpression)
    }

    private static func sinRegion(_ nombre: String) -> String {
        igualado(nombre).replacingOccurrences(of: "\\s*[\\[(][^\\])]*[\\])]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}
