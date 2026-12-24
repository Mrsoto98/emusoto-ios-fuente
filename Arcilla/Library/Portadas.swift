import UIKit

/// Portadas de la lista. Se descargan; si no hay, en 3DS, DS y PSP queda el icono del propio juego (en 3DS, del bloque SMDH del ExeFS).
/// Se guardan en Application Support/emusoto/portadas como PNG para no leer el juego cada vez.
enum Portadas {
    private static let cache = NSCache<NSURL, UIImage>()

    private static var carpeta: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("emusoto/portadas", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Lee la portada (tarda la primera vez: llamar fuera del hilo principal).
    static func portada(de juego: URL) -> UIImage? {
        if let hecha = cache.object(forKey: juego as NSURL) { return hecha }
        // La que ha elegido el jugador manda sobre la descargada, y esa sobre la del juego
        for guardada in [archivoPropio(juego), archivoDescargado(juego), archivoGuardado(juego)] {
            if let datos = try? Data(contentsOf: guardada), let imagen = UIImage(data: datos) {
                cache.setObject(imagen, forKey: juego as NSURL)
                return imagen
            }
        }
        let consola = Consola.de(juego)
        let suya: UIImage?
        switch consola {
        case .ds: suya = iconoDS(de: juego)
        case .tres: suya = iconoSMDH(de: juego)
        case .psp: suya = iconoPSP(de: juego)
        default: suya = nil
        }
        guard let imagen = suya else { return nil }
        guardar(imagen, de: juego, en: archivoGuardado(juego))
        return imagen
    }

    /// La busca en internet si aún no se ha descargado. nil si no hay ninguna nueva.
    static func descarga(de juego: URL) async -> UIImage? {
        if tienePropia(juego) || FileManager.default.fileExists(atPath: archivoDescargado(juego).path) { return nil }
        guard let imagen = await PortadasGameBoy.descargar(juego) else { return nil }
        // Puede que se haya borrado mientras tanto
        if FileManager.default.fileExists(atPath: juego.path) { guardar(imagen, de: juego, en: archivoDescargado(juego)) }
        // O que el jugador haya elegido la suya
        return portada(de: juego) ?? imagen
    }

    /// Vuelve a buscar la portada porque lo pide el jugador. Solo si la encuentra quita la que hubiera, también la elegida por él.
    static func descargarOtraVez(_ juego: URL) async -> PortadasGameBoy.Resultado {
        let resultado = await PortadasGameBoy.descargarYa(juego)
        if case .descargada(let imagen) = resultado {
            guardar(imagen, de: juego, en: archivoDescargado(juego))
            quitarPropia(juego)
        }
        return resultado
    }

    // MARK: - La imagen elegida por el jugador

    static func tienePropia(_ juego: URL) -> Bool { FileManager.default.fileExists(atPath: archivoPropio(juego).path) }

    /// false si la imagen no se puede abrir
    static func ponerPropia(_ datos: Data, a juego: URL) -> Bool {
        guard let imagen = UIImage(data: datos) else { return false }
        guardar(PortadasGameBoy.reducida(imagen), de: juego, en: archivoPropio(juego))
        return tienePropia(juego)
    }

    /// El juego vuelve a enseñar lo que tenía antes.
    static func quitarPropia(_ juego: URL) {
        try? FileManager.default.removeItem(at: archivoPropio(juego))
        cache.removeObject(forKey: juego as NSURL)
    }

    private static func archivoPropio(_ juego: URL) -> URL {
        carpeta.appendingPathComponent("propia-" + archivoGuardado(juego).lastPathComponent)
    }

    /// En Game Boy y GBA es la única que hay; en las demás va aparte del icono del juego.
    private static func archivoDescargado(_ juego: URL) -> URL {
        let guardado = archivoGuardado(juego)
        if PortadasGameBoy.modelo(de: juego) != nil { return guardado }
        return carpeta.appendingPathComponent("descargada-" + guardado.lastPathComponent)
    }

    private static func guardar(_ imagen: UIImage, de juego: URL, en guardada: URL) {
        if let png = imagen.pngData() {
            // Primero como .part y luego se renombra: así nunca queda una portada a medias
            let parcial = guardada.appendingPathExtension("\(UUID().uuidString).part")
            if (try? png.write(to: parcial)) != nil {
                try? FileManager.default.removeItem(at: guardada)
                try? FileManager.default.moveItem(at: parcial, to: guardada)
            }
        }
        // La próxima vez se lee la que mande, que puede ser otra
        cache.removeObject(forKey: juego as NSURL)
    }

    /// Borra la portada guardada (al quitar o sustituir un juego).
    static func olvidar(_ juego: URL) {
        cache.removeObject(forKey: juego as NSURL)
        try? FileManager.default.removeItem(at: archivoGuardado(juego))
        try? FileManager.default.removeItem(at: archivoDescargado(juego))
        try? FileManager.default.removeItem(at: archivoPropio(juego))
        PortadasGameBoy.olvidar(juego)
    }

    private static func archivoGuardado(_ juego: URL) -> URL {
        let prefijo: String
        switch Consola.de(juego) {
        case .gb, .gba: prefijo = juego.pathExtension.uppercased()
        case .ds: prefijo = "NDS"
        case .psp: prefijo = "PSP"
        default: prefijo = "3DS"
        }
        return carpeta.appendingPathComponent("\(prefijo)-\(juego.deletingPathExtension().lastPathComponent).png")
    }

    // MARK: - Icono de DS (banner: 32x32 a 4 bits en tiras de 8x8 y 16 colores)

    private static func iconoDS(de juego: URL) -> UIImage? {
        guard let archivo = try? FileHandle(forReadingFrom: juego) else { return nil }
        defer { try? archivo.close() }
        guard let cabecera = leer(archivo, 0x68, 4) else { return nil }
        let banner = UInt64(u32(cabecera, 0))
        guard banner > 0, let datos = leer(archivo, banner, 0x240) else { return nil }
        let bytes = [UInt8](datos)
        // Paleta: 16 colores de 15 bits (el 0 es transparente)
        var paleta = [UInt32](repeating: 0, count: 16)
        for i in 0..<16 {
            let bajo = UInt32(bytes[0x220 + i * 2])
            let alto = UInt32(bytes[0x221 + i * 2])
            let c = bajo | (alto << 8)
            let r = (c & 0x1F) << 3
            let g = ((c >> 5) & 0x1F) << 3
            let b = ((c >> 10) & 0x1F) << 3
            let alfa: UInt32 = i == 0 ? 0 : 0xFF
            paleta[i] = (alfa << 24) | (b << 16) | (g << 8) | r
        }
        var pixeles = [UInt32](repeating: 0, count: 32 * 32)
        for y in 0..<32 {
            for x in 0..<32 {
                let tira = (y / 8) * 4 + x / 8
                let indice = 0x20 + tira * 32 + (y % 8) * 4 + (x % 8) / 2
                let byte = bytes[indice]
                let color: Int = x % 2 == 0 ? Int(byte & 0x0F) : Int(byte >> 4)
                pixeles[y * 32 + x] = paleta[color]
            }
        }
        // Todo transparente: no hay icono
        if !pixeles.contains(where: { $0 != 0 }) { return nil }
        let espacio = CGColorSpaceCreateDeviceRGB()
        // En memoria: R, G, B, A (cada número se guarda con el byte bajo primero)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        var premultiplicados = pixeles
        for i in 0..<premultiplicados.count where premultiplicados[i] >> 24 == 0 { premultiplicados[i] = 0 }
        let imagen: CGImage? = premultiplicados.withUnsafeMutableBytes { buffer in
            guard let contexto = CGContext(data: buffer.baseAddress, width: 32, height: 32, bitsPerComponent: 8,
                                           bytesPerRow: 32 * 4, space: espacio, bitmapInfo: info) else { return nil }
            return contexto.makeImage()
        }
        guard let imagen else { return nil }
        return UIImage(cgImage: imagen)
    }

    // MARK: - Icono de PSP (ICON0.PNG, dentro del disco o del .pbp)

    private static func iconoPSP(de juego: URL) -> UIImage? {
        // Los .cso y los .chd van comprimidos: se quedan con el cartucho dibujado
        guard ["iso", "pbp"].contains(juego.pathExtension.lowercased()),
              let archivo = try? FileHandle(forReadingFrom: juego) else { return nil }
        defer { try? archivo.close() }
        let datos = juego.pathExtension.lowercased() == "pbp" ? iconoPBP(archivo) : iconoISO(archivo)
        return datos.flatMap(UIImage.init(data:))
    }

    /// Lo más que se lee de una vez, por si el archivo está roto
    private static let tope = 4 * 1024 * 1024

    private static func iconoPBP(_ archivo: FileHandle) -> Data? {
        guard let cabecera = leer(archivo, 0, 40), u32(cabecera, 0) == 0x5042_5000 else { return nil }
        let desde = Int(u32(cabecera, 12))
        let tam = Int(u32(cabecera, 16)) - desde
        guard tam > 0, tam <= tope else { return nil }
        return leer(archivo, UInt64(desde), tam)
    }

    /// Una carpeta o un archivo del disco (ISO 9660): el sector donde empieza y sus bytes.
    private struct EnDisco {
        let sector: UInt32
        let tam: Int
    }

    private static func iconoISO(_ archivo: FileHandle) -> Data? {
        guard let volumen = leer(archivo, 16 * 2048, 2048) else { return nil }
        let raiz = EnDisco(sector: u32(volumen, 156 + 2), tam: Int(u32(volumen, 156 + 10)))
        guard let carpeta = buscar("PSP_GAME", en: raiz, archivo), let icono = buscar("ICON0.PNG", en: carpeta, archivo),
              icono.tam > 0, icono.tam <= tope else { return nil }
        return leer(archivo, UInt64(icono.sector) * 2048, icono.tam)
    }

    private static func buscar(_ nombre: String, en carpeta: EnDisco, _ archivo: FileHandle) -> EnDisco? {
        guard carpeta.tam > 0, carpeta.tam <= tope, let lista = leer(archivo, UInt64(carpeta.sector) * 2048, carpeta.tam) else { return nil }
        let bytes = [UInt8](lista)
        var i = 0
        while i < bytes.count {
            let largo = Int(bytes[i])
            if largo == 0 {
                // Las fichas no pasan de un sector a otro
                i = (i / 2048 + 1) * 2048
                continue
            }
            guard largo > 33, i + largo <= bytes.count else { return nil }
            let letras = Int(bytes[i + 32])
            guard letras <= largo - 33 else { return nil }
            let suyo = String(decoding: bytes[(i + 33)..<(i + 33 + letras)], as: UTF8.self).split(separator: ";").first ?? ""
            if suyo.uppercased() == nombre { return EnDisco(sector: u32(lista, i + 2), tam: Int(u32(lista, i + 10))) }
            i += largo
        }
        return nil
    }

    // MARK: - Lectura del juego

    private static func leer(_ archivo: FileHandle, _ desde: UInt64, _ cuantos: Int) -> Data? {
        do {
            try archivo.seek(toOffset: desde)
            let datos = try archivo.read(upToCount: cuantos) ?? Data()
            return datos.count == cuantos ? datos : nil
        } catch {
            return nil
        }
    }

    private static func u32(_ d: Data, _ i: Int) -> UInt32 {
        let b = [UInt8](d.subdata(in: (d.startIndex + i)..<(d.startIndex + i + 4)))
        let b0 = UInt32(b[0])
        let b1 = UInt32(b[1]) << 8
        let b2 = UInt32(b[2]) << 16
        let b3 = UInt32(b[3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func texto(_ d: Data, _ i: Int, _ n: Int) -> String {
        String(decoding: d.subdata(in: i..<(i + n)), as: UTF8.self)
    }

    /// Busca el icono grande (48x48) del juego: .3ds/.cci (NCSD) o .cxi (NCCH).
    static func iconoSMDH(de url: URL) -> UIImage? {
        guard let archivo = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? archivo.close() }
        let unidad: UInt64 = 0x200

        // NCSD: la primera partición es el juego; NCCH: el juego empieza en 0
        var ncch: UInt64 = 0
        guard let cabecera = leer(archivo, 0, 0x200) else { return nil }
        if texto(cabecera, 0x100, 4) == "NCSD" {
            ncch = UInt64(u32(cabecera, 0x120)) * unidad
        }
        guard let n = leer(archivo, ncch, 0x200), texto(n, 0x100, 4) == "NCCH" else { return nil }
        // Juego cifrado (sin la marca «NoCrypto»): el icono no se puede leer
        guard n[n.startIndex + 0x18F] & 0x04 != 0 else { return nil }
        let exefs = UInt64(u32(n, 0x1A0)) * unidad
        guard exefs > 0, let tabla = leer(archivo, ncch + exefs, 0x200) else { return nil }

        // Cabecera del ExeFS: 10 archivos de 16 bytes (nombre, posición, tamaño); los datos empiezan tras 0x200
        for i in 0..<10 {
            let base = i * 16
            let nombre = String(decoding: tabla.subdata(in: base..<(base + 8)), as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            guard nombre == "icon" else { continue }
            let pos = ncch + exefs + 0x200 + UInt64(u32(tabla, base + 8))
            let tam = Int(u32(tabla, base + 12))
            guard tam >= 0x36C0, let smdh = leer(archivo, pos, 0x36C0), texto(smdh, 0, 4) == "SMDH" else { return nil }
            return imagen(smdh, desde: 0x24C0, lado: 48)
        }
        return nil
    }

    /// Los iconos van en RGB565 por baldosas de 8x8, cada una en orden Morton (zeta).
    private static func imagen(_ d: Data, desde: Int, lado: Int) -> UIImage? {
        var pixeles = [UInt8](repeating: 255, count: lado * lado * 4)
        let baldosas = lado / 8
        let bytes = [UInt8](d)
        var i = desde
        for ty in 0..<baldosas {
            for tx in 0..<baldosas {
                for k in 0..<64 {
                    let x: Int = (k & 1) | ((k >> 1) & 2) | ((k >> 2) & 4)
                    let y: Int = ((k >> 1) & 1) | ((k >> 2) & 2) | ((k >> 3) & 4)
                    let bajo = UInt16(bytes[i])
                    let alto = UInt16(bytes[i + 1]) << 8
                    let v: UInt16 = bajo | alto
                    i += 2
                    let r = UInt8((v >> 11) & 0x1F)
                    let g = UInt8((v >> 5) & 0x3F)
                    let b = UInt8(v & 0x1F)
                    let o: Int = ((ty * 8 + y) * lado + tx * 8 + x) * 4
                    pixeles[o] = (r << 3) | (r >> 2)
                    pixeles[o + 1] = (g << 2) | (g >> 4)
                    pixeles[o + 2] = (b << 3) | (b >> 2)
                    pixeles[o + 3] = 255
                }
            }
        }
        // Un juego cifrado da basura: si todo es del mismo color, no hay icono
        var colores = Set<UInt8>()
        for o in stride(from: 0, to: pixeles.count, by: 148) { colores.insert(pixeles[o]) }
        if colores.count < 3 { return nil }
        guard let proveedor = CGDataProvider(data: Data(pixeles) as CFData),
              let cg = CGImage(width: lado, height: lado, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: lado * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: proveedor, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cg)
    }
}
