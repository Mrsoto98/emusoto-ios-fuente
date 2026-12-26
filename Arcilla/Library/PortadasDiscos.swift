import Compression
import Foundation
import UIKit

/// Las portadas que hay de DS, 3DS y PSP (Resources/Portadas/portadas.txt, de arte/scripts/mkportadas.py en Android; BoxArts y GameCodes allí).
enum PortadasDiscos {
    private struct Ficha {
        let nombre: String
        let palabras: Set<String>
    }

    private struct Lista {
        var fichas: [Ficha] = []
        var porCodigo: [Substring: String] = [:]
    }

    private static let listas: [Consola: Lista] = {
        guard let url = Bundle.main.url(forResource: "portadas", withExtension: "txt", subdirectory: "Portadas"),
              let texto = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var listas: [Consola: Lista] = [:]
        var consola = Consola.ds
        for linea in texto.split(separator: "\n") {
            if linea.hasPrefix("#") {
                consola = Consola(rawValue: String(linea.dropFirst())) ?? .ds
                continue
            }
            let partes = linea.split(separator: "\t", omittingEmptySubsequences: false)
            guard partes.count == 2 else { continue }
            let nombre = String(partes[1])
            for codigo in partes[0].split(separator: ",") { listas[consola, default: Lista()].porCodigo[codigo] = nombre }
            listas[consola, default: Lista()].fichas.append(Ficha(nombre: nombre, palabras: JuegosGameBoy.palabras(nombre)))
        }
        return listas
    }()

    /// Dónde está la portada de un juego: por el código que lleva dentro y, si no, por el nombre del archivo. nil si no hay.
    static func buscar(_ juego: URL, _ consola: Consola) -> (carpeta: String, nombre: String)? {
        let carpeta: String
        switch consola {
        case .ds: carpeta = "Nintendo_-_Nintendo_DS"
        case .tres: carpeta = "Nintendo_-_Nintendo_3DS"
        case .psp: carpeta = "Sony_-_PlayStation_Portable"
        case .gb, .gba: return nil
        }
        guard let lista = listas[consola] else { return nil }
        for codigo in codigos(juego, consola) {
            if let nombre = lista.porCodigo[Substring(codigo)] { return (carpeta, nombre) }
        }
        return porNombre(juego.deletingPathExtension().lastPathComponent, lista.fichas).map { (carpeta, $0) }
    }

    private static func porNombre(_ nombre: String, _ fichas: [Ficha]) -> String? {
        let buscadas = JuegosGameBoy.palabras(nombre.replacingOccurrences(of: "_", with: " "))
        var halladas = fichas.filter { $0.palabras == buscadas }
        if halladas.isEmpty, buscadas.count >= 2 {
            // Basta con parte del título, si no es una palabra cualquiera
            let largas = fichas.filter { $0.palabras.count - buscadas.count <= 3 && $0.palabras.isSuperset(of: buscadas) }
            let menos = largas.map(\.palabras.count).min()
            halladas = largas.filter { $0.palabras.count == menos }
        }
        let region = JuegosGameBoy.region(de: nombre)
        func nota(_ f: Ficha) -> [Int] {
            let suya: Bool = region.map { f.nombre.contains($0) } ?? false
            return [suya ? 0 : 1, JuegosGameBoy.preferencia(f.nombre), f.nombre.count]
        }
        return halladas.min { nota($0).lexicographicallyPrecedes(nota($1)) }?.nombre
    }

    /// La portada se ve en un cuadrado: lo que se quita es la tira con el nombre de la consola, y no el título.
    static func recortada(_ imagen: UIImage, _ consola: Consola) -> UIImage {
        guard let dibujo = imagen.cgImage else { return imagen }
        let lado = min(dibujo.width, dibujo.height)
        let x: Int
        switch consola {
        case .ds: x = dibujo.width - lado
        case .tres: x = 0
        default: x = (dibujo.width - lado) / 2
        }
        let zona = CGRect(x: x, y: (dibujo.height - lado) / 5, width: lado, height: lado)
        return dibujo.cropping(to: zona).map { UIImage(cgImage: $0) } ?? imagen
    }

    // MARK: - El código del juego

    /// El código de un disco de PSP está cerca del principio
    private static let principio = 100_000
    private static let tope = 4 * 1024 * 1024

    private static func codigos(_ juego: URL, _ consola: Consola) -> [String] {
        guard let archivo = try? FileHandle(forReadingFrom: juego) else { return [] }
        defer { try? archivo.close() }
        switch consola {
        case .ds: return leer(archivo, 0x0C, 4).map { [texto($0)] } ?? []
        case .tres: return codigo3DS(archivo).map { [$0] } ?? []
        case .psp: return codigosPSP(archivo, juego.pathExtension.lowercased())
        case .gb, .gba: return []
        }
    }

    /// Los códigos de un juego de PSP, como ULES01505. Su partida va en una carpeta que empieza por el suyo.
    static func codigosPSP(de juego: URL) -> [String] { codigos(juego, .psp) }

    /// Como CTR-P-AMKP, del que solo se usa el final. Se puede leer aunque el juego esté cifrado.
    private static func codigo3DS(_ archivo: FileHandle) -> String? {
        guard let inicio = leer(archivo, 0x100, 0x60) else { return nil }
        let bytes: [UInt8]
        switch texto(Array(inicio[0..<4])) {
        case "NCSD":
            guard let suyos = leer(archivo, UInt64(u32(inicio, 0x20)) * 0x200 + 0x150, 16) else { return nil }
            bytes = suyos
        case "NCCH": bytes = Array(inicio[0x50..<0x60])
        default: return nil
        }
        return texto(bytes.filter { $0 != 0 }).split(separator: "-").last.map(String.init)
    }

    /// El número de cada juego de 3DS, con el que la consola guarda su partida. Se puede leer aunque el juego esté cifrado.
    static func titulo3DS(_ juego: URL) -> UInt64? {
        guard let archivo = try? FileHandle(forReadingFrom: juego) else { return nil }
        defer { try? archivo.close() }
        guard let inicio = leer(archivo, 0x100, 0x60) else { return nil }
        let bytes: [UInt8]
        switch texto(Array(inicio[0..<4])) {
        case "NCSD":
            guard let suyos = leer(archivo, UInt64(u32(inicio, 0x20)) * 0x200 + 0x118, 8) else { return nil }
            bytes = suyos
        case "NCCH": bytes = Array(inicio[0x18..<0x20])
        default: return nil
        }
        let numero: UInt64 = UInt64(u32(bytes, 0)) | UInt64(u32(bytes, 4)) << 32
        return numero == 0 ? nil : numero
    }

    private static func codigosPSP(_ archivo: FileHandle, _ tipo: String) -> [String] {
        let datos: [UInt8]?
        switch tipo {
        case "iso": datos = leer(archivo, 0, principio)
        case "cso": datos = inicioCSO(archivo)
        case "pbp":
            // Lo primero que lleva dentro es la ficha del juego
            guard let cabecera = leer(archivo, 0, 40) else { return [] }
            let desde = u32(cabecera, 8)
            let hasta = u32(cabecera, 12)
            datos = hasta > desde && Int(hasta - desde) <= tope ? leer(archivo, UInt64(desde), Int(hasta - desde)) : nil
        default: datos = nil
        }
        return datos.map(codigos(en:)) ?? []
    }

    /// Cuatro letras y cinco cifras, con un guion en medio o sin él.
    private static func codigos(en datos: [UInt8]) -> [String] {
        func letra(_ b: UInt8) -> Bool { (65...90).contains(b) }
        func cifra(_ b: UInt8) -> Bool { (48...57).contains(b) }
        var hallados: [String] = []
        var i = 0
        while i + 9 <= datos.count {
            guard letra(datos[i]), letra(datos[i + 1]), letra(datos[i + 2]), letra(datos[i + 3]) else {
                i += 1
                continue
            }
            let j = datos[i + 4] == 45 ? i + 5 : i + 4
            if j + 5 <= datos.count, datos[j..<(j + 5)].allSatisfy(cifra) {
                hallados.append(texto(Array(datos[i..<(i + 4)]) + Array(datos[j..<(j + 5)])))
            }
            i += 1
        }
        return hallados
    }

    /// El disco va cortado en bloques, y cada uno comprimido por su cuenta.
    private static func inicioCSO(_ archivo: FileHandle) -> [UInt8]? {
        guard let cabecera = leer(archivo, 0, 24), texto(Array(cabecera[0..<4])) == "CISO" else { return nil }
        let bloque = Int(u32(cabecera, 16))
        let salto = Int(cabecera[21])
        guard (512...tope).contains(bloque), salto <= 16 else { return nil }
        let cuantos = principio / bloque + 1
        guard let indice = leer(archivo, 24, (cuantos + 1) * 4) else { return nil }
        var disco: [UInt8] = []
        for i in 0..<cuantos {
            let marca = u32(indice, i * 4)
            let desde = UInt64(marca & 0x7FFF_FFFF) << UInt64(salto)
            let hasta = UInt64(u32(indice, i * 4 + 4) & 0x7FFF_FFFF) << UInt64(salto)
            guard hasta > desde, hasta - desde <= UInt64(tope), let datos = leer(archivo, desde, Int(hasta - desde)) else { return nil }
            if marca & 0x8000_0000 != 0 {
                // Este se quedó como estaba
                disco += datos.prefix(bloque)
                continue
            }
            var salida = [UInt8](repeating: 0, count: bloque)
            let hechos = compression_decode_buffer(&salida, bloque, datos, datos.count, nil, COMPRESSION_ZLIB)
            disco += salida.prefix(hechos)
        }
        return disco
    }

    private static func leer(_ archivo: FileHandle, _ desde: UInt64, _ cuantos: Int) -> [UInt8]? {
        guard (try? archivo.seek(toOffset: desde)) != nil, let datos = try? archivo.read(upToCount: cuantos), datos.count == cuantos else { return nil }
        return [UInt8](datos)
    }

    private static func texto(_ bytes: [UInt8]) -> String { String(decoding: bytes, as: UTF8.self) }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        let bajos: UInt32 = UInt32(b[i]) | UInt32(b[i + 1]) << 8
        let altos: UInt32 = UInt32(b[i + 2]) | UInt32(b[i + 3]) << 8
        return bajos | altos << 16
    }
}
