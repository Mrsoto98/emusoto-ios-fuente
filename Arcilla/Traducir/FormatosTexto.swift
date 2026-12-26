import Foundation

/// Las maneras en que los juegos de DS, 3DS y PSP escriben sus textos (GameTexts.kt en Android). Todas los dan con los saltos de línea del juego.
enum FormatosTexto {
    private static let maximoLargo = 1500

    /// Forma un texto con sus letras y sus órdenes
    private struct Pluma {
        private var texto = String.UnicodeScalarView()
        private var largo = 0
        private var hueco: UnicodeScalar?
        private(set) var hallados: [String] = []

        var vacia: Bool { largo == 0 }
        var sinAcabar: Bool {
            guard let ultima = texto.last(where: { !$0.properties.isWhitespace }) else { return false }
            return !esFinal(ultima)
        }

        private func esFinal(_ c: UnicodeScalar) -> Bool {
            switch c {
            case ".", "!", "?", "…", "。", "！", "？", "」": true
            default: false
            }
        }

        private func acabaPalabra(_ c: UnicodeScalar) -> Bool {
            switch c {
            case " ", "\n", ".", ",", "!", "?", "…", ":", ";", ")", "'", "’", "\"", "、", "。", "！", "？", "」", "が", "を": true
            default: false
            }
        }

        mutating func poner(_ c: UnicodeScalar) {
            if let h = hueco {
                hueco = nil
                if acabaPalabra(c) { escribir(h) }
            }
            escribir(c)
        }

        mutating func poner(_ c: UnicodeScalar?) { if let c { poner(c) } }

        private mutating func escribir(_ c: UnicodeScalar) {
            texto.append(c)
            largo += 1
        }

        /// Algo que no se conoce. Es un nombre si tiene un hueco entre las palabras, y si no, un color o algo así
        mutating func orden() {
            switch texto.last {
            case nil, " ", "\n", "(", "\"", "“", "、", "。", "「", "！", "？": break
            default: return
            }
            hueco = "\u{E002}"
        }

        mutating func poner(hueco h: UnicodeScalar) {
            hueco = nil
            escribir(h)
        }

        /// Otra página. Algunos juegos la pasan en mitad de una frase, que hay que traducir entera
        mutating func pagina() { if sinAcabar { poner("\n") } else { acabar() } }

        mutating func acabar() {
            if let h = hueco, texto.contains(where: { !$0.properties.isWhitespace }) { escribir(h) }
            hueco = nil
            if largo >= 2, largo <= maximoLargo { hallados.append(String(texto)) }
            if largo > 0 { texto.removeAll(keepingCapacity: true) }
            largo = 0
        }
    }

    private static func hueco(_ numero: Int) -> UnicodeScalar {
        switch numero {
        case 0: "\u{E000}"
        case 1: "\u{E001}"
        default: "\u{E002}"
        }
    }

    // MARK: Pokémon

    /// Diamante, Perla, Platino, HeartGold y SoulSilver. nil si no es uno de sus archivos
    static func pokemonDeDS(_ d: [UInt8]) -> [String]? {
        let cuantos = d.corto(0), semilla = d.corto(2)
        let inicio = 4 + cuantos * 8
        guard cuantos > 0, inicio <= d.count else { return nil }
        var sitios: [(Int, Int)] = []
        for n in 0..<cuantos {
            let media = semilla * 0x2FD * (n + 1) & 0xFFFF
            let clave = media | media << 16
            let desde = d.entero(4 + n * 8) ^ clave
            let largo = d.entero(8 + n * 8) ^ clave
            guard desde >= inicio, largo <= 0xFFFF, desde <= d.count - largo * 2 else { return nil }
            sitios.append((desde, largo))
        }
        guard sitios[0].0 == inicio else { return nil }
        var pluma = Pluma()
        for (n, (desde, largo)) in sitios.enumerated() {
            var clave = 0x91BD3 * (n + 1) & 0xFFFF
            var codigos: [Int] = []
            codigos.reserveCapacity(largo)
            for i in 0..<largo {
                codigos.append(d.corto(desde + i * 2) ^ clave)
                clave = (clave + 0x493D) & 0xFFFF
            }
            func en(_ i: Int, _ si: Int = 0) -> Int { i < codigos.count ? codigos[i] : si }
            var i = 0
            letras: while i < largo {
                let codigo = codigos[i]
                i += 1
                switch codigo {
                case 0xFFFF: break letras
                case 0xE000, 0x25BC: pluma.poner("\n")
                case 0x25BD: pluma.pagina()
                case 0xFFFE:
                    // Las demás son colores, pausas…
                    if (1...4).contains(en(i) >> 8) { pluma.poner(hueco: hueco(en(i + 2, 9))) }
                    i += 2 + en(i + 1)
                default: ponerDeDS(codigo, &pluma)
                }
            }
            pluma.acabar()
        }
        return pluma.hallados
    }

    /// En el orden de los juegos, que no tienen las que ya no se usan
    private static let hiraganaDS: [UnicodeScalar] = (0x3041...0x3093).filter { ![0x308E, 0x3090, 0x3091].contains($0) }.compactMap { UnicodeScalar(UInt32($0)) }
    private static let marcasDS = Array("！？、。…・／「」『』（）♂♀＋ー×".unicodeScalars)

    /// Las letras con acento, de À a ÿ, van en el mismo orden que en todas partes
    private static func ponerDeDS(_ codigo: Int, _ pluma: inout Pluma) {
        func seguida(_ desde: Int, _ base: Int) { pluma.poner(UnicodeScalar(UInt32(base + codigo - desde))) }
        switch codigo {
        // Las de Japón
        case 0x01: pluma.poner(" ")
        case 0x02...0x51: pluma.poner(hiraganaDS[codigo - 0x02])
        case 0x52...0xA1: pluma.poner(UnicodeScalar(hiraganaDS[codigo - 0x52].value + 0x60))
        case 0xA2...0xAB: seguida(0xA2, 0x30)
        case 0xAC...0xC5: seguida(0xAC, 0x41)
        case 0xC6...0xDF: seguida(0xC6, 0x61)
        case 0xE1...0xF2: pluma.poner(marcasDS[codigo - 0xE1])
        case 0x121...0x12A: seguida(0x121, 0x30)
        case 0x12B...0x144: seguida(0x12B, 0x41)
        case 0x145...0x15E: seguida(0x145, 0x61)
        case 0x15F...0x19E: seguida(0x15F, 0xC0)
        case 0x1AB: pluma.poner("!")
        case 0x1AC: pluma.poner("?")
        case 0x1AD: pluma.poner(",")
        case 0x1AE: pluma.poner(".")
        case 0x1AF: pluma.poner("…")
        case 0x1B0: pluma.poner("·")
        case 0x1B1: pluma.poner("/")
        case 0x1B2, 0x1B3: pluma.poner("'")
        case 0x1B4, 0x1B5: pluma.poner("\"")
        case 0x1B9: pluma.poner("(")
        case 0x1BA: pluma.poner(")")
        case 0x1BB: pluma.poner("♂")
        case 0x1BC: pluma.poner("♀")
        case 0x1BD: pluma.poner("+")
        case 0x1BE: pluma.poner("-")
        case 0x1C2: pluma.poner("&")
        case 0x1C4: pluma.poner(":")
        case 0x1C5: pluma.poner(";")
        case 0x1D2: pluma.poner("%")
        case 0x1DE, 0x1E2: pluma.poner(" ")
        case 0x1E0:
            pluma.poner("P")
            pluma.poner("K")
        case 0x1E1:
            pluma.poner("M")
            pluma.poner("N")
        default: break
        }
    }

    /// Desde Negro y Blanco hasta los últimos de 3DS. nil si no es uno de sus archivos
    static func pokemonNuevo(_ d: [UInt8]) -> [String]? {
        let secciones = d.corto(0), cuantos = d.corto(2)
        guard (1...8).contains(secciones), cuantos > 0, d.entero(8) == 0, 12 + secciones * 4 <= d.count else { return nil }
        var pluma = Pluma()
        for s in 0..<secciones {
            let base = d.entero(12 + s * 4)
            if s == 0, base != 12 + secciones * 4 { return nil }
            guard base <= d.count - 4 - cuantos * 8 else { return nil }
            let tam = d.entero(base)
            guard tam >= 4 + cuantos * 8, tam <= d.count - base else { return nil }
            for n in 0..<cuantos {
                let desde = d.entero(base + 4 + n * 8)
                let largo = d.corto(base + 8 + n * 8)
                guard desde >= 4 + cuantos * 8, desde <= tam - largo * 2 else { return nil }
                leerNuevo(descifrar(d, base + desde, largo, (0x7C89 + n * 0x2983) & 0xFFFF), &pluma)
            }
        }
        return pluma.hallados
    }

    private static func descifrar(_ d: [UInt8], _ desde: Int, _ largo: Int, _ corriente: Int) -> [Int] {
        func con(_ primera: Int) -> [Int] {
            var clave = primera
            return (0..<largo).map { i in
                let c = d.corto(desde + i * 2) ^ clave
                clave = (clave << 3 | clave >> 13) & 0xFFFF
                return c
            }
        }
        let codigos = con(corriente)
        guard let ultimo = codigos.last, ultimo != 0xFFFF, !codigos.contains(0) else { return codigos }
        // La última letra siempre es la marca del final, y de ella sale la clave
        var clave = d.corto(desde + (largo - 1) * 2) ^ 0xFFFF
        for _ in 0..<(largo - 1) { clave = (clave >> 3 | clave << 13) & 0xFFFF }
        return con(clave)
    }

    private static func leerNuevo(_ codigos: [Int], _ pluma: inout Pluma) {
        func en(_ i: Int, _ si: Int = 0) -> Int { i < codigos.count ? codigos[i] : si }
        var i = 0
        letras: while i < codigos.count {
            let codigo = codigos[i]
            i += 1
            switch codigo {
            case 0, 0xFFFF: break letras
            case 0x0A, 0xFFFE: pluma.poner("\n")
            // En los de DS los argumentos se cuentan aparte de la orden, y en los de 3DS con ella
            case 0x10, 0xF000:
                let nuevo = codigo == 0x10
                let tipo = en(nuevo ? i + 1 : i)
                let argumentos = nuevo ? en(min(i, codigos.count - 1)) - 1 : en(i + 1)
                let primero = en(i + 2, 9)
                i += 2 + max(argumentos, 0)
                if tipo == 0xBE00 {
                    pluma.poner("\n")
                } else if tipo == 0xBE01 {
                    pluma.pagina()
                } else if (1...2).contains(tipo >> 8) {
                    pluma.poner(hueco: hueco(primero))
                }
            case 0x246D, 0xE08E: pluma.poner("♂")
            case 0x246E, 0xE08F: pluma.poner("♀")
            case 0x2486:
                pluma.poner("P")
                pluma.poner("K")
            case 0x2487:
                pluma.poner("M")
                pluma.poner("N")
            case 0xE08D: pluma.poner("…")
            case 0xE07F, 0x202F: pluma.poner(" ")
            default: pluma.poner(cualquiera(codigo))
            }
        }
        pluma.acabar()
    }

    // MARK: Nintendo

    /// Los textos de casi todos los juegos de Nintendo de 3DS
    static func msbt(_ d: [UInt8]) -> [String] {
        guard d.count >= 0x30 else { return [] }
        var pluma = Pluma()
        let ancho = d[0x0C] == 1
        var seccion = 0x20
        while seccion + 20 <= d.count {
            let tam = d.entero(seccion + 4)
            guard tam <= d.count - seccion - 16 else { break }
            if d.marca(seccion) == "TXT2" {
                let base = seccion + 16
                let cuantos = d.entero(base)
                guard cuantos <= tam / 4, 4 + cuantos * 4 <= tam else { break }
                for n in 0..<cuantos {
                    let desde = d.entero(base + 4 + n * 4)
                    let hasta = n + 1 < cuantos ? d.entero(base + 8 + n * 4) : tam
                    guard hasta <= tam, desde < hasta else { continue }
                    if ancho { leerAncho(d, base + desde, base + hasta, &pluma) } else { leerSencillo(d, base + desde, base + hasta, unoSolo: true, &pluma) }
                }
            }
            seccion += 16 + (tam + 15) / 16 * 16
        }
        return pluma.hallados.map(sinMarcas)
    }

    /// Los textos de casi todos los juegos de Nintendo de DS
    static func bmg(_ d: [UInt8]) -> [String] {
        guard d.count >= 0x40 else { return [] }
        var pluma = Pluma()
        let ancho = d[0x10] == 2
        let japones = d[0x10] == 3
        var sitios: [Int] = []
        var seccion = 0x20
        while seccion + 16 <= d.count {
            let tam = d.entero(seccion + 4)
            guard tam >= 8, tam <= d.count - seccion else { break }
            if d.marca(seccion) == "INF1" {
                let cuantos = d.corto(seccion + 8), paso = d.corto(seccion + 10)
                guard paso >= 4, 16 + cuantos * paso <= tam + 15 else { break }
                sitios = (0..<cuantos).map { seccion + 20 + $0 * paso <= d.count ? d.entero(seccion + 16 + $0 * paso) : -1 }
            } else if d.marca(seccion) == "DAT1" {
                for s in sitios where s >= 1 && s < tam - 8 {
                    if ancho { leerAncho(d, seccion + 8 + s, seccion + tam, &pluma) } else { leerSencillo(d, seccion + 8 + s, seccion + tam, unoSolo: true, shiftJis: japones, &pluma) }
                }
            }
            seccion += tam
        }
        return pluma.hallados.map(sinMarcas)
    }

    /// Un texto con letras de dos bytes, hasta su marca del final
    private static func leerAncho(_ d: [UInt8], _ desde: Int, _ hasta: Int, _ pluma: inout Pluma) {
        var i = desde
        letras: while i + 1 < hasta {
            let codigo = d.corto(i)
            i += 2
            switch codigo {
            case 0: break letras
            case 0x0A: pluma.poner("\n")
            case 0x0E:
                guard i + 6 <= hasta else { break letras }
                // El primer grupo son los colores y los tamaños
                if d.corto(i) != 0 { pluma.orden() }
                i += 6 + d.corto(i + 4)
            case 0x0F: i += 4
            case 0x1A:
                guard i < hasta else { break letras }
                pluma.orden()
                i += max(Int(d[i]) - 2, 2)
            default: pluma.poner(cualquiera(codigo))
            }
        }
        pluma.acabar()
    }

    // MARK: Cualquier otro juego

    /// Las letras de los idiomas de Europa
    private static func letra(_ codigo: Int) -> UnicodeScalar? {
        switch codigo {
        case 0x20...0x7E, 0xA1...0x17F: UnicodeScalar(UInt32(codigo))
        case 0xA0, 0x3000: " "
        case 0x2018, 0x2019: "'"
        case 0x201C, 0x201D: "\""
        case 0x2013, 0x2014, 0x2015: "-"
        case 0x2026: "…"
        case 0xFF01...0xFF5E: UnicodeScalar(UInt32(codigo - 0xFEE0))
        default: nil
        }
    }

    // MARK: Japonés

    /// Las que puede tener un diálogo en japonés
    private static func corriente(_ codigo: Int) -> Bool {
        switch codigo {
        case 0x3041...0x3096, 0x30A1...0x30FA, 0x30FC, 0x4E00...0x9FFF, 0x3005, 0x3000...0x3002, 0xFF01...0xFF5E: return true
        default: return raras.contains(codigo)
        }
    }

    private static let raras = Set("「」『』【】〜～・…♪★☆○×△□♂♀→←↑↓―—‥".unicodeScalars.map { Int($0.value) })

    /// También las de Japón. Solo para lo que seguro que es un texto, porque casi dos bytes cualesquiera son un kanji
    private static func cualquiera(_ codigo: Int) -> UnicodeScalar? { letra(codigo) ?? (corriente(codigo) ? UnicodeScalar(UInt32(codigo)) : nil) }

    /// Las letras de los ordenadores japoneses, por sus dos bytes. 0 si no hay ninguna
    private static let tablaShiftJis: [UInt16] = {
        var tabla = [UInt16](repeating: 0, count: 0x10000)
        for primero in Array(0x81...0x9F) + Array(0xE0...0xEA) {
            for segundo in 0x40...0xFC where segundo != 0x7F {
                guard let s = String(bytes: [UInt8(primero), UInt8(segundo)], encoding: .shiftJIS), s.utf16.count == 1, let c = s.utf16.first, corriente(Int(c)) else { continue }
                tabla[primero << 8 | segundo] = c
            }
        }
        return tabla
    }()

    private static func letraShiftJis(_ primero: Int, _ segundo: Int) -> UnicodeScalar? {
        guard primero >= 0x81, primero <= 0xEA, primero <= 0x9F || primero >= 0xE0 else { return nil }
        let c = tablaShiftJis[primero << 8 | segundo]
        return c == 0 ? nil : UnicodeScalar(c)
    }

    /// Una de tres bytes, que son todas las del japonés
    private static func letraUTF8(_ d: UnsafeBufferPointer<UInt8>, _ i: Int, _ hasta: Int) -> UnicodeScalar? {
        guard d[i] >= 0xE2, d[i] <= 0xEF, i + 2 < hasta, d[i + 1] & 0xC0 == 0x80, d[i + 2] & 0xC0 == 0x80 else { return nil }
        return cualquiera(Int(d[i] & 15) << 12 | Int(d[i + 1] & 63) << 6 | Int(d[i + 2] & 63))
    }

    /// Lo que parece japonés, en cualquiera de las maneras de escribirlo. En casi ningún archivo hay nada, y eso tiene que verse pronto
    static func japones(_ datos: [UInt8]) -> [String] {
        var shift = 0, ocho = 0, anchas = 0
        datos.withUnsafeBufferPointer { d in
            guard d.count > 5 else { return }
            for i in 0..<(d.count - 5) {
                switch d[i] {
                case 0x82: if d[i + 2] == 0x82, d[i + 1] >= 0x9F, d[i + 1] <= 0xF1, d[i + 3] >= 0x9F, d[i + 3] <= 0xF1 { shift += 1 }
                case 0xE3: if d[i + 3] == 0xE3, d[i + 1] == 0x81 || d[i + 1] == 0x82, d[i + 4] == 0x81 || d[i + 4] == 0x82 { ocho += 1 }
                case 0x30: if i % 2 == 1, d[i + 2] == 0x30, d[i - 1] >= 0x41, d[i - 1] <= 0x96, d[i + 1] >= 0x41, d[i + 1] <= 0x96 { anchas += 1 }
                default: break
                }
            }
        }
        var hallados: [String] = []
        if shift >= 8 { hallados += shiftJis(datos) }
        if ocho >= 8 {
            var pluma = Pluma()
            datos.withUnsafeBufferPointer { d in
                var i = 0
                while i < d.count {
                    if let l = letraUTF8(d, i, d.count) {
                        pluma.poner(l)
                        i += 2
                    } else {
                        ponerSuelta(Int(d[i]), &pluma)
                    }
                    i += 1
                }
            }
            pluma.acabar()
            hallados += pluma.hallados.map(sinMarcas)
        }
        if anchas >= 8 {
            var pluma = Pluma()
            for i in stride(from: 0, to: datos.count - 1, by: 2) {
                let codigo = datos.corto(i)
                if let l = cualquiera(codigo) { pluma.poner(l) } else { ponerSuelta(codigo, &pluma) }
            }
            pluma.acabar()
            hallados += pluma.hallados.map(sinMarcas)
        }
        return hallados
    }

    /// Lo que hay entre las letras del japonés
    private static func ponerSuelta(_ codigo: Int, _ pluma: inout Pluma) {
        if codigo >= 0x20, codigo <= 0x7E {
            pluma.poner(UnicodeScalar(UInt8(codigo)))
        } else if !pluma.vacia {
            if codigo == 0x0A || codigo == 0x0D { pluma.poner("\n") } else { pluma.acabar() }
        }
    }

    /// Cada texto acaba con un cero, o con algo que no es una letra
    static func shiftJis(_ datos: [UInt8]) -> [String] {
        var pluma = Pluma()
        datos.withUnsafeBufferPointer { d in
            func en(_ i: Int) -> Int { i < d.count ? Int(d[i]) : 0 }
            var i = 0
            while i < d.count {
                let byte = Int(d[i]), siguiente = en(i + 1)
                if let l = letraShiftJis(byte, siguiente) {
                    pluma.poner(l)
                    i += 1
                } else if pluma.vacia {
                    if byte == 0x25 || byte == 0x3C { pluma.poner(UnicodeScalar(UInt8(byte))) }
                } else if byte >= 0xA6, byte <= 0xDF, siguiente == 0 || (siguiente >= 0xA6 && siguiente <= 0xDF) {
                    // El katakana estrecho
                    pluma.poner(UnicodeScalar(UInt32(0xFF61 + byte - 0xA1)))
                } else if byte >= 1, byte <= 0x1F, byte != 0x0A, byte != 0x0D, letraShiftJis(siguiente, en(i + 2)) != nil {
                    // Algunos juegos tienen su propia marca para el final de una línea
                    pluma.poner("\n")
                } else {
                    ponerSuelta(byte, &pluma)
                }
                i += 1
            }
        }
        pluma.acabar()
        return pluma.hallados.map(sinMarcas)
    }

    // MARK: Europa

    /// Todo lo que parecen letras de dos bytes
    static func anchos(_ datos: [UInt8]) -> [String] {
        var pluma = Pluma()
        datos.withUnsafeBufferPointer { d in
            var i = 0
            while i + 1 < d.count {
                // Casi todas las letras tienen un cero al lado, y esto tiene que ir rápido
                let alto = d[i + 1]
                if alto != 0, pluma.vacia {
                    i += 2
                    continue
                }
                let codigo = Int(alto) << 8 | Int(d[i])
                if codigo != 0, let l = letra(codigo) {
                    pluma.poner(l)
                } else if !pluma.vacia {
                    if codigo == 0x0A || codigo == 0x0D { pluma.poner("\n") } else { pluma.acabar() }
                }
                i += 2
            }
        }
        pluma.acabar()
        return pluma.hallados.filter(puedeSer).map(sinMarcas)
    }

    /// Todo lo que parecen letras de un byte
    static func sencillos(_ datos: [UInt8]) -> [String] {
        var pluma = Pluma()
        leerSencillo(datos, 0, datos.count, unoSolo: false, &pluma)
        return pluma.hallados.filter(puedeSer).map(sinMarcas)
    }

    /// Descarta deprisa casi todo lo que no es un texto, que en los archivos grandes es muchísimo
    private static func puedeSer(_ texto: String) -> Bool {
        var letras = 0, otras = 0
        for b in texto.utf8 {
            if (b | 0x20) >= 0x61 && (b | 0x20) <= 0x7A || b >= 0x80 || b == 0x20 || b == 0x0A { letras += 1 } else { otras += 1 }
        }
        return letras >= 4 && letras >= otras
    }

    /// `unoSolo`: es un solo texto, que acaba con un cero
    private static func leerSencillo(_ datos: [UInt8], _ desde: Int, _ hasta: Int, unoSolo: Bool, shiftJis: Bool = false, _ pluma: inout Pluma) {
        datos.withUnsafeBufferPointer { d in
            var i = desde
            while i < hasta {
                let byte = Int(d[i])
                let siguiente = i + 1 < hasta ? Int(d[i + 1]) : 0
                let visible = (0x20...0x7E).contains(siguiente)
                if byte >= 0x20, byte <= 0x7E {
                    pluma.poner(UnicodeScalar(UInt8(byte)))
                } else if byte == 0 {
                    if unoSolo { break }
                    if !pluma.vacia { pluma.acabar() }
                } else if byte == 0x0A || byte == 0x0D {
                    if !pluma.vacia { pluma.poner("\n") }
                } else if shiftJis, let l = letraShiftJis(byte, siguiente) {
                    pluma.poner(l)
                    i += 1
                } else if unoSolo, byte > 0xE2, let l = letraUTF8(d, i, hasta) {
                    pluma.poner(l)
                    i += 2
                } else if unoSolo, byte == 0x1A {
                    pluma.orden()
                    i += max(siguiente - 1, 1)
                } else if byte == 0xC3 || byte == 0xC2, (0x80...0xBF).contains(siguiente) {
                    // En UTF-8
                    pluma.poner(letra((byte & 3) << 6 | (siguiente & 0x3F)))
                    i += 1
                } else if byte == 0xE2, siguiente == 0x80, i + 2 < hasta {
                    pluma.poner(letra(0x2000 | (Int(d[i + 2]) & 0x3F)))
                    i += 2
                } else if byte == 0x81, let marca = marcaJaponesa(siguiente) {
                    // Las marcas y las letras anchas de los juegos japoneses
                    pluma.poner(marca)
                    i += 1
                } else if byte == 0x82, let ancha = letraJaponesa(siguiente) {
                    pluma.poner(ancha)
                    i += 1
                } else if !pluma.vacia {
                    switch byte {
                    // Como en Windows
                    case 0x85: pluma.poner("…")
                    case 0x91, 0x92: pluma.poner("'")
                    case 0x93, 0x94: pluma.poner("\"")
                    case 0xC0... where visible: pluma.poner(UnicodeScalar(UInt8(byte)))
                    // Algunos juegos tienen su propia marca para el final de una línea
                    case 1...0x1F where visible && pluma.sinAcabar: pluma.poner("\n")
                    default: if !unoSolo { pluma.acabar() }
                    }
                }
                i += 1
            }
        }
        pluma.acabar()
    }

    private static func letraJaponesa(_ codigo: Int) -> UnicodeScalar? {
        switch codigo {
        case 0x4F...0x58: UnicodeScalar(UInt8(0x30 + codigo - 0x4F))
        case 0x60...0x79: UnicodeScalar(UInt8(0x41 + codigo - 0x60))
        case 0x81...0x9A: UnicodeScalar(UInt8(0x61 + codigo - 0x81))
        default: nil
        }
    }

    private static func marcaJaponesa(_ codigo: Int) -> UnicodeScalar? {
        switch codigo {
        case 0x40: " "
        case 0x43: ","
        case 0x44: "."
        case 0x46: ":"
        case 0x48: "?"
        case 0x49: "!"
        case 0x5C, 0x7C: "-"
        case 0x63: "…"
        case 0x65, 0x66: "'"
        case 0x67, 0x68: "\""
        default: nil
        }
    }

    private static let marcaLinea = Patron("\\\\[nr]|<(?:br|BR|n|cr|CR)/?>")
    private static let marcaNombre = Patron("%[-0-9.]*[sdiu]|\\{\\d\\}")
    private static let otraMarca = Patron("<[^<>]{1,24}>|\\\\[a-zA-Z]\\[\\d*\\]")

    /// Las órdenes que algunos juegos escriben con letras: «Hello,\nmy name is %s»
    static func sinMarcas(_ texto: String) -> String {
        guard texto.utf8.contains(where: { $0 == 0x5C || $0 == 0x3C || $0 == 0x25 || $0 == 0x7B }) else { return texto }
        return otraMarca.cambiar(marcaNombre.cambiar(marcaLinea.cambiar(texto, por: "\n"), por: "\u{E002}"), por: "")
    }
}
