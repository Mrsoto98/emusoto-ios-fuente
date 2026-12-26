#if canImport(Compression)
import Compression
#endif
import Foundation

/// El archivo de un juego, que puede ser demasiado grande para tenerlo en la memoria
protocol FuenteJuego {
    var tam: Int { get }
    /// Menos de lo pedido si el archivo acaba antes
    func leer(_ sitio: Int, _ cuantos: Int) -> [UInt8]
}

/// Saca los textos de los juegos de DS, 3DS y PSP, y de los de Game Boy Advance que los comprimen (GameFiles.kt en Android).
///
/// A diferencia de los de Game Boy, están llenos de archivos, casi siempre metidos dentro de otros y comprimidos. Se abren todos, y
/// con lo que hay dentro se prueba cada tipo de texto.
final class ArchivosJuego {
    private struct Parte {
        let fuente: FuenteJuego
        let inicio: Int
        let tam: Int

        func leer(_ sitio: Int, _ cuantos: Int) -> [UInt8] {
            guard sitio >= 0, sitio < tam, cuantos > 0 else { return [] }
            return fuente.leer(inicio + sitio, min(cuantos, tam - sitio))
        }

        func parte(_ sitio: Int, _ cuantos: Int) -> Parte? {
            guard sitio >= 0, cuantos > 0, sitio <= tam, cuantos <= tam - sitio else { return nil }
            return Parte(fuente: fuente, inicio: inicio + sitio, tam: cuantos)
        }
    }

    private struct Memoria: FuenteJuego {
        let datos: [UInt8]
        var tam: Int { datos.count }
        func leer(_ sitio: Int, _ cuantos: Int) -> [UInt8] { Array(datos[sitio..<min(sitio + cuantos, datos.count)]) }
    }

    private struct Archivo: FuenteJuego {
        let mano: FileHandle
        let tam: Int

        func leer(_ sitio: Int, _ cuantos: Int) -> [UInt8] {
            guard (try? mano.seek(toOffset: UInt64(sitio))) != nil, let datos = try? mano.read(upToCount: cuantos) else { return [] }
            return [UInt8](datos)
        }
    }

    private static let maximoTextos = 50_000
    private static let unidad = 0x200
    private static let sector = 2048
    private static let maximoArchivo = 16 * 1024 * 1024
    private static let ventana = 8 * 1024 * 1024
    private static let solape = 256 * 1024
    private static let pequeno = 256 * 1024
    private static let maximoSuelto = 4 * 1024 * 1024
    private static let minimoSuelto = 48
    private static let maximoFondo = 4
    private static let muestras = 32
    private static let grupo = 30
    /// En inglés, casi la mitad de las palabras de un diálogo son muy corrientes. En los otros idiomas, menos de una de cada diez lo parece
    private static let minimoCorrientes: Float = 0.2

    /// Sonidos, modelos, dibujos y vídeos
    private static let inutiles: Set<String> = [
        "SDAT", "SWAR", "SBNK", "SSEQ", "STRM", "SWAV", "RGCN", "RCSN", "RLCN", "RECN", "RNAN", "BMD0", "BTX0", "BCA0", "BTA0", "BTP0", "BMA0", "BVA0", "MODS", "VXDS",
        "CWAV", "CSTM", "CSAR", "FWAV", "FSTM", "CGFX", "BCH\0", "CLYT", "CLIM", "FLIM", "RIFF", "PSMF", "OggS", "\u{89}PNG", "MIG.", "VAGp", "OMG.",
    ]

    private let juego: FuenteJuego
    private let limite: Date
    private var vistos = Set<String>()
    private var textos: [String] = []
    private var escritos: [String] = []
    private var japoneses: [String] = []
    private var japonesesEscritos: [String] = []
    private var vistosJaponeses = Set<String>()
    private var cuantos: Int { textos.count + japoneses.count }
    private var conPokemon = false
    private var tarde: Bool { cuantos >= Self.maximoTextos || Date() > limite }

    private init(_ juego: FuenteJuego, limite: Date) {
        self.juego = juego
        self.limite = limite
    }

    /// nil si no hay ninguno, o si están guardados de una forma que no se conoce
    static func leer(_ juego: FuenteJuego, segundos: TimeInterval = 90) -> TextosJuego? {
        let a = ArchivosJuego(juego, limite: Date().addingTimeInterval(segundos))
        a.leerTodo()
        let (textos, escritos) = a.elegidos()
        guard textos.count >= 20 else { return nil }
        return TextosJuego(textos: textos, escritos: escritos, alfabeto: a.conPokemon ? .pokemonNuevo : .archivos)
    }

    /// Un juego que ya está en la memoria
    static func leer(_ juego: [UInt8]) -> TextosJuego? { leer(Memoria(datos: juego)) }

    static func leer(_ url: URL) -> TextosJuego? {
        guard let mano = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? mano.close() }
        guard let tam = try? mano.seekToEnd() else { return nil }
        return leer(Archivo(mano: mano, tam: Int(tam)))
    }

    // MARK: Consolas

    private func leerTodo() {
        let entero = Parte(fuente: juego, inicio: 0, tam: juego.tam)
        // Los textos nunca están en los más grandes, que son los vídeos y la música
        let archivos = archivosDe3DS(entero) ?? archivosDeDisco(entero) ?? archivosDeDS(entero) ?? [entero]
        for (_, a) in archivos.enumerated().sorted(by: { ($0.element.tam, $0.offset) < ($1.element.tam, $1.offset) }) {
            if tarde { return }
            abrir(a)
        }
    }

    private func archivosDeDS(_ juego: Parte) -> [Parte]? {
        let cabecera = juego.leer(0, 0x200)
        guard cabecera.count == 0x200, (0x200...0x4000).contains(cabecera.entero(0x84)) else { return nil }
        let tabla = cabecera.entero(0x48)
        let cuantos = cabecera.entero(0x4C) / 8
        guard (1...0x10000).contains(cuantos), tabla + cuantos * 8 <= juego.tam else { return nil }
        let sitios = juego.leer(tabla, cuantos * 8)
        guard sitios.count == cuantos * 8 else { return nil }
        let programa = juego.parte(cabecera.entero(0x20), cabecera.entero(0x2C))
        return [programa].compactMap { $0 } + (0..<cuantos).compactMap { i in
            juego.parte(sitios.entero(i * 8), sitios.entero(i * 8 + 4) - sitios.entero(i * 8))
        }
    }

    /// Ninguno si está cifrado
    private func archivosDe3DS(_ juego: Parte) -> [Parte]? {
        let inicio = juego.leer(0x100, 0x100)
        let particion: Int
        switch inicio.marca(0) {
        case "NCSD": particion = inicio.count < 0x24 ? 0 : inicio.entero(0x20) * Self.unidad
        case "NCCH": particion = 0
        default: return nil
        }
        let cabecera = juego.leer(particion, 0x200)
        guard cabecera.count == 0x200, cabecera.marca(0x100) == "NCCH" else { return nil }
        guard let archivos = juego.parte(particion + cabecera.entero(0x1B0) * Self.unidad, cabecera.entero(0x1B4) * Self.unidad) else { return [] }
        let arbol = archivos.leer(0, 0x60)
        guard arbol.count == 0x60, arbol.marca(0) == "IVFC" else { return [] }
        let bloque = 1 << min(max(arbol.entero(0x4C), 9), 16)
        let nivel = (0x60 + arbol.entero(0x08) + bloque - 1) / bloque * bloque
        let tabla = archivos.leer(nivel, 0x28)
        guard tabla.count == 0x28, tabla.entero(0) == 0x28, tabla.entero(0x20) <= Self.maximoArchivo else { return [] }
        let fichas = archivos.leer(nivel + tabla.entero(0x1C), tabla.entero(0x20))
        let datos = nivel + tabla.entero(0x24)
        var hallados: [Parte] = []
        var i = 0
        while i + 0x20 <= fichas.count {
            // Ningún archivo pasa de los 4 GB
            if fichas.entero(i + 12) == 0, fichas.entero(i + 0x14) == 0, let p = archivos.parte(datos + fichas.entero(i + 8), fichas.entero(i + 0x10)) { hallados.append(p) }
            i += 0x20 + (min(fichas.entero(i + 0x1C), 0x400) + 3) / 4 * 4
        }
        return hallados
    }

    /// El disco de una PSP
    private func archivosDeDisco(_ juego: Parte) -> [Parte]? {
        let cabecera = juego.leer(16 * Self.sector, Self.sector)
        guard cabecera.count == Self.sector, cabecera[1...5].elementsEqual(Array("CD001".utf8)) else { return nil }
        var hallados: [Parte] = []
        var carpetas = [(cabecera.entero(158), cabecera.entero(166))]
        var vistas = Set<Int>()
        while !carpetas.isEmpty, hallados.count < 50_000 {
            let (sitio, tam) = carpetas.removeFirst()
            guard vistas.insert(sitio).inserted, (1...Self.maximoArchivo).contains(tam) else { continue }
            let fichas = juego.leer(sitio * Self.sector, tam)
            var i = 0
            while i + 34 <= fichas.count {
                let largo = Int(fichas[i])
                if largo == 0 {
                    // No pasan de un sector a otro
                    i = (i / Self.sector + 1) * Self.sector
                    continue
                }
                let esElla = fichas[i + 32] == 1 && fichas[i + 33] < 2
                if !esElla {
                    if fichas[i + 25] & 2 != 0 {
                        carpetas.append((fichas.entero(i + 2), fichas.entero(i + 10)))
                    } else if let p = juego.parte(fichas.entero(i + 2) * Self.sector, fichas.entero(i + 10)) {
                        hallados.append(p)
                    }
                }
                i += largo
            }
        }
        return hallados
    }

    // MARK: Archivos

    private func abrir(_ archivo: Parte) {
        let cabeza = archivo.leer(0, 0x40)
        guard cabeza.count >= 16, !Self.inutiles.contains(cabeza.marca(0)) else { return }
        if cabeza.marca(0) == "CRAG" { return abrirTodos(garc(archivo, cabeza)) }
        if archivo.tam <= Self.ventana { return abrir(archivo.leer(0, archivo.tam), 0) }
        // Es demasiado grande para ser una sola cosa: se mira a trozos
        var sitio = 0
        while sitio < archivo.tam, !tarde {
            abrir(archivo.leer(sitio, Self.ventana + Self.solape), 0)
            sitio += Self.ventana
        }
    }

    /// Los paquetes de dibujos o sonidos tienen miles de archivos, y con unos pocos se sabe que no hay textos
    private func abrirTodos(_ archivos: [Parte]) {
        let paso = archivos.count / Self.muestras + 1
        if paso > 1 {
            let antes = cuantos
            for i in stride(from: 0, to: archivos.count, by: paso) where !tarde { abrir(archivos[i]) }
            if cuantos == antes { return }
        }
        // Otra vez en orden, porque lo que va junto en el juego se prepara junto
        for a in archivos where !tarde { abrir(a) }
    }

    private func garc(_ archivo: Parte, _ cabeza: [UInt8]) -> [Parte] {
        let sitios = archivo.leer(cabeza.entero(4), 12)
        guard sitios.count == 12, sitios.marca(0) == "OTAF" else { return [] }
        let cuantos = sitios.corto(8)
        let tabla = cabeza.entero(4) + sitios.entero(4)
        let datos = cabeza.entero(0x10)
        guard (12...Self.maximoArchivo).contains(datos - tabla) else { return [] }
        let fichas = archivo.leer(tabla, datos - tabla)
        var hallados: [Parte] = []
        var i = 12
        for _ in 0..<cuantos {
            guard i + 4 <= fichas.count else { return hallados }
            let idiomas = fichas.entero(i)
            i += 4
            for bit in 0..<32 where idiomas >> bit & 1 != 0 {
                guard i + 12 <= fichas.count else { return hallados }
                if let p = archivo.parte(datos + fichas.entero(i), fichas.entero(i + 8)) { hallados.append(p) }
                i += 12
            }
        }
        return hallados
    }

    private func abrir(_ datos: [UInt8], _ fondo: Int) {
        guard datos.count >= 16, fondo <= Self.maximoFondo, !tarde else { return }
        let marca = datos.marca(0)
        if Self.inutiles.contains(marca) { return }
        switch marca {
        case "NARC": return abrirTodos(narc(datos))
        case "SARC": return abrirTodos(sarc(datos))
        case "CRAG": return abrirTodos(garc(Parte(fuente: Memoria(datos: datos), inicio: 0, tam: datos.count), datos))
        case "Yaz0":
            if let suelto = Self.soltarYaz(datos) { abrir(suelto, fondo + 1) }
            return
        case "MsgS":
            guardar(FormatosTexto.msbt(datos))
            return
        case "MESG":
            guardar(FormatosTexto.bmg(datos))
            return
        default: break
        }
        if let pokemon = FormatosTexto.pokemonDeDS(datos) ?? FormatosTexto.pokemonNuevo(datos) {
            if guardar(pokemon) { conPokemon = true }
            return
        }
        var i = 0
        var comprimido = false
        while i + 16 < datos.count, !(i & 0xFFFF == 0 && tarde) {
            if let suelto = Self.soltar(datos, i) {
                let antes = textos.count
                abrir(suelto.datos, fondo + 1)
                if textos.count > antes { comprimido = true }
                i = (suelto.fin + 3) / 4 * 4
            } else {
                i += 4
            }
        }
        // Lo que está comprimido puede tener algunas letras a la vista, pero son trozos de los mismos textos
        if comprimido, datos.count < Self.pequeno { return }
        guardar(FormatosTexto.sencillos(datos), dudoso: true)
        guardar(FormatosTexto.anchos(datos), dudoso: true)
        _ = guardarJapones(FormatosTexto.japones(datos))
    }

    private func narc(_ datos: [UInt8]) -> [Parte] {
        let archivo = Parte(fuente: Memoria(datos: datos), inicio: 0, tam: datos.count)
        let tabla = datos.corto(0x0C)
        guard tabla + 12 <= datos.count, datos.marca(tabla) == "BTAF" else { return [] }
        let cuantos = datos.corto(tabla + 8)
        let nombres = tabla + datos.entero(tabla + 4)
        guard nombres <= datos.count - 8, tabla + 12 + cuantos * 8 <= datos.count else { return [] }
        let contenido = nombres + datos.entero(nombres + 4) + 8
        return (0..<cuantos).compactMap { n in
            let inicio = datos.entero(tabla + 12 + n * 8)
            return archivo.parte(contenido + inicio, datos.entero(tabla + 16 + n * 8) - inicio)
        }
    }

    private func sarc(_ datos: [UInt8]) -> [Parte] {
        guard datos.count >= 0x20, datos.marca(0x14) == "SFAT" else { return [] }
        let archivo = Parte(fuente: Memoria(datos: datos), inicio: 0, tam: datos.count)
        let contenido = datos.entero(0x0C)
        let cuantos = datos.corto(0x1A)
        guard 0x20 + cuantos * 16 <= datos.count else { return [] }
        return (0..<cuantos).compactMap { n in
            let inicio = datos.entero(0x28 + n * 16)
            return archivo.parte(contenido + inicio, datos.entero(0x2C + n * 16) - inicio)
        }
    }

    // MARK: Textos

    /// Guarda los que están en inglés. Los juegos de Europa llevan todos sus idiomas juntos, así que se mira por grupos pequeños.
    /// `dudoso`: puede que no sean textos. Dice si se ha guardado alguno
    @discardableResult
    private func guardar(_ hallados: [String], dudoso: Bool = false) -> Bool {
        var alguno = false
        var todos = hallados.map { (crudo: $0, texto: TextosJuego.unirPalabras($0)) }
        if dudoso { todos = todos.filter { TextosJuego.esIngles($0.texto) } } else if guardarJapones(hallados) { alguno = true }
        for desde in stride(from: 0, to: todos.count, by: Self.grupo) {
            let trozo = todos[desde..<min(desde + Self.grupo, todos.count)]
            let palabras = trozo.flatMap { TextosJuego.palabras($0.texto) }
            guard !palabras.isEmpty, Float(palabras.filter(TextosJuego.esCorriente).count) >= Float(palabras.count) * Self.minimoCorrientes else { continue }
            let buenos = trozo.filter { TextosJuego.esIngles($0.texto) }
            // Unas letras al azar forman una palabra de dos, pero casi nunca más largas
            if dudoso {
                let seguros = buenos.filter { TextosJuego.palabras($0.texto).contains { $0.count > 2 && TextosJuego.esCorriente($0) } }
                if Float(seguros.count) < Float(buenos.count) * 0.4 { continue }
            }
            for b in buenos where textos.count < Self.maximoTextos {
                alguno = true
                guard vistos.insert(b.texto).inserted else { continue }
                textos.append(b.texto)
                escritos.append(b.crudo)
            }
        }
        return alguno
    }

    private func guardarJapones(_ hallados: [String]) -> Bool {
        var buenos = JuegosJapon.Buenos()
        for crudo in hallados where crudo.utf16.filter(Japones.esHiragana).count >= 2 { buenos.anadir(crudo) }
        let (nuevos, crudos) = buenos.todos(maximo: Self.maximoTextos)
        for (texto, crudo) in zip(nuevos, crudos) where vistosJaponeses.insert(texto).inserted {
            japoneses.append(texto)
            japonesesEscritos.append(crudo)
        }
        return !nuevos.isEmpty
    }

    /// Los dos idiomas, si uno de ellos no es solo lo que quedó del original o de quienes hicieron el juego
    private func elegidos() -> ([String], [String]) {
        let ingles = Float(textos.reduce(0) { $0 + $1.utf16.count }), japones = Float(japoneses.reduce(0) { $0 + $1.utf16.count } * 2)
        if japones < ingles * 0.25 { return (textos, escritos) }
        if ingles < japones * 0.25 { return (japoneses, japonesesEscritos) }
        return (textos + japoneses, escritos + japonesesEscritos)
    }

    // MARK: Compresión

    struct Suelto {
        let datos: [UInt8]
        let fin: Int
    }

    /// Lo que empieza ahí, si es algo comprimido
    static func soltar(_ datos: [UInt8], _ inicio: Int) -> Suelto? {
        datos.withUnsafeBufferPointer { d in
            let tipo = d[inicio]
            let cabecera = Int(d[inicio]) | Int(d[inicio + 1]) << 8 | Int(d[inicio + 2]) << 16 | Int(d[inicio + 3]) << 24
            // La primera letra dice el tipo, y el resto es el tamaño
            if tipo == 0x10 || tipo == 0x11, let s = soltarLZ(d, inicio + 4, cabecera >> 8, largo: tipo == 0x11) { return s }
            // Los juegos de Level-5 guardan las dos cosas de otra manera
            if cabecera & 7 == 1, let s = soltarLZ(d, inicio + 4, cabecera >> 3, largo: false) { return s }
            for i in inicio..<min(inicio + 4, d.count - 2) {
                let siguiente = d[i + 1]
                if d[i] == 0x78, siguiente == 0x9C || siguiente == 0xDA || siguiente == 0x01, let s = inflar(d, i + 2, cola: 4) { return s }
                if d[i] == 0x1F, siguiente == 0x8B, d[i + 2] == 8, i + 10 < d.count, d[i + 3] == 0, let s = inflar(d, i + 10, cola: 0) { return s }
            }
            return nil
        }
    }

    private static func soltarLZ(_ d: UnsafeBufferPointer<UInt8>, _ inicio: Int, _ tam: Int, largo: Bool) -> Suelto? {
        guard (minimoSuelto...maximoSuelto).contains(tam) else { return nil }
        var salida: [UInt8] = []
        var i = inicio
        while salida.count < tam {
            guard i < d.count else { return nil }
            let marcas = d[i]
            i += 1
            for bit in stride(from: 7, through: 0, by: -1) {
                if salida.count >= tam { break }
                if marcas >> UInt8(bit) & 1 == 0 {
                    guard i < d.count else { return nil }
                    salida.append(d[i])
                    i += 1
                    continue
                }
                guard i + 1 < d.count else { return nil }
                let primero = Int(d[i])
                let cuantos: Int
                if !largo || primero >> 4 > 1 {
                    cuantos = (primero >> 4) + (largo ? 1 : 3)
                } else if primero >> 4 == 0 {
                    guard i + 2 < d.count else { return nil }
                    cuantos = ((primero & 15) << 4 | Int(d[i + 1]) >> 4) + 0x11
                    i += 1
                } else {
                    guard i + 3 < d.count else { return nil }
                    let medio = Int(d[i + 1]) << 4 | Int(d[i + 2]) >> 4
                    cuantos = ((primero & 15) << 12 | medio) + 0x111
                    i += 2
                }
                let atras = ((Int(d[i]) & 15) << 8 | Int(d[i + 1])) + 1
                i += 2
                guard atras <= salida.count, salida.count + cuantos <= tam + 0x20 else { return nil }
                for _ in 0..<min(cuantos, tam - salida.count) { salida.append(salida[salida.count - atras]) }
            }
        }
        // Cualquier tabla con muchos ceros se puede tomar por esto, pero no crecería. Lo que ocupa el archivo entero sí lo es
        return i - inicio < tam || (inicio == 4 && (0...3).contains(d.count - i)) ? Suelto(datos: salida, fin: i) : nil
    }

    /// `cola`: lo que va detrás, que solo sirve para comprobarlo
    private static func inflar(_ d: UnsafeBufferPointer<UInt8>, _ inicio: Int, cola: Int) -> Suelto? {
        #if canImport(Compression)
        guard inicio < d.count, let base = d.baseAddress else { return nil }
        let hueco = 64 * 1024
        let bloque = UnsafeMutablePointer<UInt8>.allocate(capacity: hueco)
        defer { bloque.deallocate() }
        var tubo = compression_stream(dst_ptr: bloque, dst_size: hueco, src_ptr: base + inicio, src_size: d.count - inicio, state: nil)
        guard compression_stream_init(&tubo, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&tubo) }
        tubo.src_ptr = base + inicio
        tubo.src_size = d.count - inicio
        var salida: [UInt8] = []
        while true {
            tubo.dst_ptr = bloque
            tubo.dst_size = hueco
            let quedaban = tubo.src_size
            let estado = compression_stream_process(&tubo, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
            let hechos = hueco - tubo.dst_size
            salida.append(contentsOf: UnsafeBufferPointer(start: bloque, count: hechos))
            if estado == COMPRESSION_STATUS_END { break }
            guard estado == COMPRESSION_STATUS_OK, salida.count <= maximoSuelto, hechos > 0 || tubo.src_size < quedaban else { return nil }
        }
        return salida.count < minimoSuelto ? nil : Suelto(datos: salida, fin: min(d.count - tubo.src_size + cola, d.count))
        #else
        return nil
        #endif
    }

    private static func soltarYaz(_ d: [UInt8]) -> [UInt8]? {
        let tam = Int(d[4]) << 24 | Int(d[5]) << 16 | Int(d[6]) << 8 | Int(d[7])
        guard (1...maximoSuelto).contains(tam) else { return nil }
        var salida: [UInt8] = []
        salida.reserveCapacity(tam)
        var i = 16
        while salida.count < tam {
            guard i < d.count else { return nil }
            let marcas = d[i]
            i += 1
            for bit in stride(from: 7, through: 0, by: -1) {
                if salida.count >= tam { break }
                if marcas >> UInt8(bit) & 1 != 0 {
                    guard i < d.count else { return nil }
                    salida.append(d[i])
                    i += 1
                    continue
                }
                guard i + 1 < d.count else { return nil }
                let primero = Int(d[i])
                let atras = ((primero & 15) << 8 | Int(d[i + 1])) + 1
                i += 2
                var cuantos = (primero >> 4) + 2
                if primero >> 4 == 0 {
                    guard i < d.count else { return nil }
                    cuantos = Int(d[i]) + 0x12
                    i += 1
                }
                guard atras <= salida.count else { return nil }
                for _ in 0..<min(cuantos, tam - salida.count) { salida.append(salida[salida.count - atras]) }
            }
        }
        return salida
    }
}

extension Array where Element == UInt8 {
    func corto(_ i: Int) -> Int { Int(self[i]) | Int(self[i + 1]) << 8 }
    func entero(_ i: Int) -> Int { corto(i) | corto(i + 2) << 16 }
    func marca(_ i: Int) -> String {
        guard i >= 0, i + 4 <= count else { return "" }
        return String(String.UnicodeScalarView(self[i..<(i + 4)].map { UnicodeScalar($0) }))
    }
}
