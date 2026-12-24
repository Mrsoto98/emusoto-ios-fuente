import Foundation
import UIKit

/// Las consolas de la familia Game Boy. La app juega las dos primeras como la misma, pero en la estantería se distinguen (GameBoyModel en Android).
enum ModeloGameBoy: String {
    case gb, gbc, gba

    var etiqueta: String { rawValue.uppercased() }

    var carpeta: String {
        switch self {
        case .gb: "Nintendo_-_Game_Boy"
        case .gbc: "Nintendo_-_Game_Boy_Color"
        case .gba: "Nintendo_-_Game_Boy_Advance"
        }
    }
}

/// Los juegos conocidos (Resources/Portadas/juegos.txt), para saber cuál es cada archivo (GameBoyGames en Android).
final class JuegosGameBoy: @unchecked Sendable {
    struct Ficha {
        let modelo: ModeloGameBoy
        let nombre: String
        let codigos: [Substring]
        let palabras: Set<String>
        /// Los prototipos y las copias pirata se llaman igual, pero casi nunca tienen portada
        let raro: Bool
    }

    struct Hallazgo {
        /// La consola del juego encontrado, que es la de su portada
        let modelo: ModeloGameBoy
        /// Es ese juego exacto, y no uno que se le parece
        let exacto: Bool
        /// Nombres que puede tener su portada, del más al menos probable
        let nombres: [String]
    }

    private var fichas: [Ficha] = []
    private var porCRC: [Substring: Int] = [:]

    init(texto: String) {
        var modelo = ModeloGameBoy.gb
        for linea in texto.split(separator: "\n") {
            if linea.hasPrefix("#") {
                modelo = ModeloGameBoy(rawValue: String(linea.dropFirst())) ?? .gb
                continue
            }
            let partes = linea.split(separator: "\t", omittingEmptySubsequences: false)
            guard partes.count == 3 else { continue }
            let nombre = String(partes[2])
            for crc in partes[0].split(separator: ",") { porCRC[crc] = fichas.count }
            fichas.append(Ficha(modelo: modelo, nombre: nombre, codigos: partes[1].split(separator: ","), palabras: Self.palabras(nombre),
                                raro: Self.rarezas.contains { nombre.contains($0) }))
        }
    }

    /// - crc: del juego entero, con 8 cifras hexadecimales
    /// - codigo: el de la cabecera, que las traducciones y otras copias cambiadas conservan
    func buscar(crc: String, codigo: String?, archivo: String, modelo: ModeloGameBoy) -> Hallazgo? {
        if let i = porCRC[Substring(crc)] { return hallazgo(fichas[i], archivo: archivo, exacto: true) }
        let mismas = fichas.filter { modelo == .gba ? $0.modelo == .gba : $0.modelo != .gba }
        let buscadas = Self.palabras(archivo.replacingOccurrences(of: "_", with: " "))
        var candidatas = mismas.filter { $0.palabras == buscadas }
        if candidatas.isEmpty, buscadas.count >= 2 {
            // Basta con parte del título, si no es una palabra cualquiera
            let largas = mismas.filter { $0.palabras.count - buscadas.count <= 3 && $0.palabras.isSuperset(of: buscadas) }
            let menos = largas.filter { !$0.raro }.map(\.palabras.count).min()
            candidatas = largas.filter { $0.palabras.count == menos }
        }
        if candidatas.isEmpty, let codigo {
            candidatas = fichas.filter { $0.modelo == modelo && $0.codigos.contains(Substring(codigo)) }
        }
        guard let mejor = ordenadas(candidatas, modelo: modelo, pista: archivo).first else { return nil }
        return hallazgo(mejor, archivo: archivo, exacto: false)
    }

    private func hallazgo(_ ficha: Ficha, archivo: String, exacto: Bool) -> Hallazgo {
        let hermanas = fichas.filter { $0.modelo == ficha.modelo && $0.nombre != ficha.nombre && !$0.raro && $0.palabras == ficha.palabras }
        let orden = ordenadas(hermanas, modelo: ficha.modelo, pista: ficha.nombre + archivo)
        return Hallazgo(modelo: ficha.modelo, exacto: exacto, nombres: Array(([ficha] + orden).map(\.nombre).prefix(6)))
    }

    private func ordenadas(_ lista: [Ficha], modelo: ModeloGameBoy, pista: String) -> [Ficha] {
        let region = Self.region(de: pista)
        func nota(_ f: Ficha) -> [Int] {
            let suya: Bool = region.map { f.nombre.contains($0) } ?? false
            return [f.raro ? 1 : 0, f.modelo == modelo ? 0 : 1, suya ? 0 : 1, Self.preferencia(f.nombre), f.nombre.count]
        }
        return lista.map { (nota($0), $0) }.sorted { $0.0.lexicographicallyPrecedes($1.0) }.map { $0.1 }
    }

    private static let rarezas = ["(Proto", "(Beta", "(Demo", "(Sample", "(Pirate", "(Unl", "(Aftermarket", "(Debug", "(Program", "[BIOS]", "Virtual Console"]
    private static let regiones: [(nombre: String, marcas: [String])] = [
        ("Spain", ["(Spain", "(S)", "(Es)", "(Esp)", "Español", "[S]"]),
        ("Europe", ["(Europe", "(E)", "(EU)"]),
        ("USA", ["(USA", "(U)", "(US)", "(UE)"]),
        ("Japan", ["(Japan", "(J)"]),
    ]
    private static let preferidas = ["Europe", "USA", "World", "Spain", "Japan"]
    private static let sinPeso: Set<String> = ["the", "a", "an", "of", "and", "el", "la", "los", "las", "de", "del", "y", "version", "versione", "edition", "edicion",
                                               "gb", "gbc", "gba"]

    /// La región que dice el nombre de un archivo, si la dice
    static func region(de nombre: String) -> String? {
        regiones.first { $0.marcas.contains { nombre.range(of: $0, options: .caseInsensitive) != nil } }?.nombre
    }

    /// Cuanto más baja, mejor, si nada dice qué región se quiere
    static func preferencia(_ nombre: String) -> Int { preferidas.firstIndex { nombre.contains($0) } ?? preferidas.count }

    /// Las palabras del título, sin la región ni lo demás que va entre paréntesis.
    static func palabras(_ nombre: String) -> Set<String> {
        var limpio = ""
        var dentro = false
        for c in nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")) {
            if c == "(" || c == "[" {
                dentro = true
            } else if c == ")" || c == "]" {
                dentro = false
                limpio.append(" ")
            } else if !dentro, c != "'", c != "’", c != "." {
                limpio.append(c.isLetter || c.isNumber ? c : " ")
            }
        }
        let todas = limpio.split(separator: " ").map(String.init)
        let utiles = todas.filter { !sinPeso.contains($0) }
        return Set(utiles.isEmpty ? todas : utiles)
    }

    /// Las imágenes no pueden llevar estos signos en el nombre.
    static func nombreImagen(_ nombre: String) -> String {
        String(nombre.map { "&*/:`<>?\\|\"".contains($0) ? "_" : $0 })
    }
}

/// Reconoce cada juego y descarga su portada (OnlineCovers en Android). Los de DS, 3DS y PSP se buscan en PortadasDiscos.
/// Las portadas son las de libretro, desde GitHub: thumbnails.libretro.com dejó de tenerlas en 2026. Solo se envía el nombre del juego.
enum PortadasGameBoy {
    private static let servidor = "https://raw.githubusercontent.com/libretro-thumbnails"
    private static let claveModelos = "modelosGameBoy"
    private static let claveSinPortada = "sinPortadaGameBoy"
    /// Cada cierto tiempo se añaden portadas, así que se vuelve a mirar
    private static let esperaSinPortada: Double = 14 * 24 * 60 * 60
    private static let turnos = Turnos()
    private static let permitidos = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")

    private static let juegos: JuegosGameBoy? = {
        guard let url = Bundle.main.url(forResource: "juegos", withExtension: "txt", subdirectory: "Portadas"),
              let texto = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return JuegosGameBoy(texto: texto)
    }()

    /// nil si no es de Game Boy
    static func modelo(de juego: URL) -> ModeloGameBoy? {
        guard let porNombre = ModeloGameBoy(rawValue: juego.pathExtension.lowercased()) else { return nil }
        let sabidos = UserDefaults.standard.dictionary(forKey: claveModelos) as? [String: String]
        return sabidos?[juego.lastPathComponent].flatMap(ModeloGameBoy.init(rawValue:)) ?? porNombre
    }

    /// Descarga la portada de un juego. nil si no tiene o si no hay conexión.
    static func descargar(_ juego: URL) async -> UIImage? {
        let nombre = juego.lastPathComponent
        let faltan = UserDefaults.standard.dictionary(forKey: claveSinPortada) as? [String: Double]
        if let vez = faltan?[nombre], Date().timeIntervalSince1970 - vez < esperaSinPortada { return nil }

        guard await turnos.entrar() else { return nil }
        let (imagen, sinConexion) = await buscar(juego)
        await turnos.salir(sinConexion: sinConexion)
        if imagen == nil, !sinConexion, !Task.isCancelled { await turnos.apuntar(Date().timeIntervalSince1970, de: nombre, en: claveSinPortada) }
        return imagen
    }

    enum Resultado {
        case descargada(UIImage)
        case noHay
        case sinConexion
    }

    /// La busca ya, sin esperar turno y sin mirar lo que pasó la última vez.
    static func descargarYa(_ juego: URL) async -> Resultado {
        let (imagen, sinConexion) = await buscar(juego)
        if let imagen { return .descargada(imagen) }
        return sinConexion ? .sinConexion : .noHay
    }

    static func olvidar(_ juego: URL) {
        for clave in [claveModelos, claveSinPortada] {
            guard var datos = UserDefaults.standard.dictionary(forKey: clave), datos.removeValue(forKey: juego.lastPathComponent) != nil else { continue }
            UserDefaults.standard.set(datos, forKey: clave)
        }
    }

    /// La imagen y si ha faltado la conexión
    private static func buscar(_ juego: URL) async -> (UIImage?, Bool) {
        guard let porNombre = ModeloGameBoy(rawValue: juego.pathExtension.lowercased()) else {
            guard let consola = Consola.de(juego), let suya = PortadasDiscos.buscar(juego, consola) else { return (nil, false) }
            let (imagen, sinConexion) = await bajar(suya.carpeta, [("Named_Boxarts", suya.nombre)])
            return (imagen.map { PortadasDiscos.recortada($0, consola) }, sinConexion)
        }
        guard let datos = try? Data(contentsOf: juego, options: .mappedIfSafe), let juegos else { return (nil, false) }
        // Los juegos solo para la Color lo dicen en la cabecera, aunque el archivo sea .gb
        let soloColor = porNombre == .gb && datos.count > 0x143 && datos[0x143] & 0xC0 == 0xC0
        let modelo: ModeloGameBoy = soloColor ? .gbc : porNombre
        let hallazgo = juegos.buscar(crc: crc32(datos), codigo: codigo(datos, modelo), archivo: juego.deletingPathExtension().lastPathComponent, modelo: modelo)
        let sabido: ModeloGameBoy = hallazgo.map { $0.exacto ? $0.modelo : modelo } ?? modelo
        await turnos.apuntar(sabido.rawValue, de: juego.lastPathComponent, en: claveModelos)
        guard let hallazgo else { return (nil, false) }
        var direcciones = hallazgo.nombres.map { ("Named_Boxarts", JuegosGameBoy.nombreImagen($0)) }
        // Sin portada, la pantalla de título es mejor que nada
        if let primero = hallazgo.nombres.first { direcciones.append(("Named_Titles", JuegosGameBoy.nombreImagen(primero))) }
        return await bajar(hallazgo.modelo.carpeta, direcciones)
    }

    /// La primera de las imágenes que haya, y si ha faltado la conexión
    private static func bajar(_ carpeta: String, _ direcciones: [(String, String)]) async -> (UIImage?, Bool) {
        for (tipo, nombre) in direcciones {
            func pedir(_ archivo: String) async throws -> (Data, Int) {
                let ruta = [carpeta, "master", tipo, archivo]
                    .compactMap { $0.addingPercentEncoding(withAllowedCharacters: permitidos) }
                    .joined(separator: "/")
                guard let url = URL(string: "\(servidor)/\(ruta)") else { return (Data(), 404) }
                let peticion = URLRequest(url: url, timeoutInterval: 8)
                func intentar() async throws -> (Data, Int) {
                    let (cuerpo, respuesta) = try await URLSession.shared.data(for: peticion)
                    return (cuerpo, (respuesta as? HTTPURLResponse)?.statusCode ?? 0)
                }
                // Puede fallar por casualidad: se prueba otra vez antes de rendirse, que los demás juegos también tendrían que esperar
                if let primera = try? await intentar(), primera.1 == 200 || primera.1 == 404 { return primera }
                try await Task.sleep(for: .seconds(1.5))
                return try await intentar()
            }
            do {
                var (cuerpo, estado) = try await pedir(nombre + ".png")
                if estado == 200, cuerpo.count <= 400, UIImage(data: cuerpo) == nil {
                    // Algunas imágenes son solo un enlace: un texto con el nombre del archivo de otra
                    let destino = String(decoding: cuerpo, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    (cuerpo, estado) = try await pedir(destino.split(separator: "/").last.map(String.init) ?? destino)
                }
                if estado == 200, let imagen = UIImage(data: cuerpo) { return (reducida(imagen), false) }
                if estado != 200, estado != 404 { return (nil, true) }
            } catch {
                // Si se ha cancelado no es que falte la conexión
                return (nil, !Task.isCancelled)
            }
        }
        return (nil, false)
    }

    static func reducida(_ imagen: UIImage) -> UIImage {
        let lado = max(imagen.size.width, imagen.size.height)
        // Las fotos tumbadas se enderezan, porque el PNG no guarda cómo están giradas
        guard lado > 512 || imagen.imageOrientation != .up else { return imagen }
        let escala = min(1, 512 / lado)
        let medida = CGSize(width: imagen.size.width * escala, height: imagen.size.height * escala)
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        return UIGraphicsImageRenderer(size: medida, format: formato).image { _ in imagen.draw(in: CGRect(origin: .zero, size: medida)) }
    }

    private static func codigo(_ datos: Data, _ modelo: ModeloGameBoy) -> String? {
        let en = modelo == .gba ? 0xAC : 0x13F
        guard datos.count >= en + 4 else { return nil }
        let letras = [UInt8](datos[en..<(en + 4)])
        guard letras.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) }) else { return nil }
        return String(decoding: letras, as: UTF8.self)
    }

    private static let tablaCRC: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    private static func crc32(_ datos: Data) -> String {
        let tabla = tablaCRC
        var c: UInt32 = 0xFFFF_FFFF
        datos.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for b in bytes { c = tabla[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return String(format: "%08X", c ^ 0xFFFF_FFFF)
    }

    /// De pocos en pocos, para no frenar la app si hay muchos juegos. Sin conexión se espera un minuto antes de volver a probar.
    private actor Turnos {
        private var dentro = 0
        private var cola: [CheckedContinuation<Void, Never>] = []
        private var sinConexionDesde: Date?

        func entrar() async -> Bool {
            if dentro >= 3 {
                await withCheckedContinuation { cola.append($0) }
            } else {
                dentro += 1
            }
            if let desde = sinConexionDesde, Date().timeIntervalSince(desde) < 60 {
                pasar()
                return false
            }
            return true
        }

        func salir(sinConexion: Bool) {
            sinConexionDesde = sinConexion ? Date() : nil
            pasar()
        }

        /// El turno pasa al siguiente de la cola, si hay alguien
        private func pasar() {
            if cola.isEmpty { dentro -= 1 } else { cola.removeFirst().resume() }
        }

        func apuntar(_ valor: Any, de nombre: String, en clave: String) {
            var datos = UserDefaults.standard.dictionary(forKey: clave) ?? [:]
            datos[nombre] = valor
            UserDefaults.standard.set(datos, forKey: clave)
        }
    }
}
