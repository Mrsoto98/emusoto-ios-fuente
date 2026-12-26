import Foundation

/// Saca los textos del archivo de un juego de Game Boy o Game Boy Advance, en inglés o en japonés (GameScript.kt en Android).
///
/// Cada juego numera sus letras a su manera, pero casi siempre seguidas, así que los números se encuentran buscando
/// palabras inglesas muy corrientes. Si el juego guarda los textos comprimidos no se pueden leer.
struct TextosJuego {
    /// `pokemonNuevo` y `archivos` son los de los juegos de DS y posteriores, que lee ArchivosJuego. Los dos últimos son solo del japonés
    enum Alfabeto: String {
        case pokemonGB, pokemonGBA, ascii, otro, pokemonNuevo, archivos, pokemonJapon, shiftJis

        var esPokemon: Bool { self == .pokemonGB || self == .pokemonGBA || self == .pokemonNuevo || self == .pokemonJapon }
    }

    /// Cada uno en una sola línea, como se traducen
    let textos: [String]
    /// Los mismos, con los saltos de línea del juego
    let escritos: [String]
    let alfabeto: Alfabeto

    /// En los que se puede jugar. Algunos juegos de 3DS tienen todos
    var idiomas: Set<IdiomaJuego> {
        let parte = Float(textos.filter(Japones.esta).count) / Float(max(textos.count, 1))
        return Set([parte < 0.9 ? .ingles : nil, parte > 0.1 ? .japones : nil].compactMap { $0 })
    }

    var letras: Int { textos.reduce(0) { $0 + $1.utf16.count } }

    /// Sitios de un texto que el juego rellena mientras se juega
    static let jugador: Character = "\u{E000}"
    static let rival: Character = "\u{E001}"
    static let otro: Character = "\u{E002}"

    static func esHueco(_ c: Character) -> Bool { c == jugador || c == rival || c == otro }

    private static let maximoTextos = 30_000
    static let maximoLargo = 600
    private static let minimoPalabras = 15

    /// nil si no se encuentran los textos
    static func leer(_ rom: [UInt8]) -> TextosJuego? {
        let ingles = leerIngles(rom)
        guard let japones = JuegosJapon.leer(rom) else { return ingles }
        // Los juegos de América guardan algunos textos del original, y los de Japón tienen algunos en inglés. Sus letras dicen más
        if let ingles, ingles.letras > japones.letras * 2 { return ingles }
        return japones
    }

    private static func leerIngles(_ rom: [UInt8]) -> TextosJuego? {
        guard rom.count > 16, let minusculas = buscarMinusculas(rom) else { return nil }
        let mayusculas = buscarMayusculas(rom, minusculas)
        let alfabeto: Alfabeto
        let lector: LectorTextosJuego
        if minusculas == 0xA0, mayusculas == 0x80 {
            (alfabeto, lector) = (.pokemonGB, LetrasPokemonGB())
        } else if minusculas == 0xD5, mayusculas == 0xBB {
            (alfabeto, lector) = (.pokemonGBA, LetrasPokemonGBA())
        } else if minusculas == 0x61, mayusculas == 0x41 || mayusculas == nil {
            (alfabeto, lector) = (.ascii, LetrasASCII())
        } else {
            (alfabeto, lector) = (.otro, LetrasDescubiertas(rom, minusculas: minusculas, mayusculas: mayusculas))
        }
        var vistos = Set<String>()
        var textos: [String] = []
        var escritos: [String] = []
        lector.leer(rom) { crudo in
            guard textos.count < maximoTextos else { return }
            let texto = unirPalabras(crudo)
            if esIngles(texto), vistos.insert(texto).inserted {
                textos.append(texto)
                escritos.append(crudo)
            }
        }
        return textos.count < 20 ? nil : TextosJuego(textos: textos, escritos: escritos, alfabeto: alfabeto)
    }

    // MARK: Guardados

    /// Tiene que cambiar cuando se busquen de otra manera
    private static let version = 2
    /// El salto de línea dentro de un texto, porque cada texto va en una línea
    private static let salto = "\u{1}"

    /// Los de los juegos grandes. Encontrarlos tarda un rato, así que se guardan de un día para otro (GameScripts.kt en Android)
    static func leer(_ juego: URL, guardarEn carpeta: URL, nombre: String) -> TextosJuego? {
        let archivo = carpeta.appendingPathComponent("\(nombre)-textos\(version).txt")
        if let guardado = try? String(contentsOf: archivo, encoding: .utf8) { return deshacer(guardado) }
        let leidos = ArchivosJuego.leer(juego)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        try? hacer(leidos).write(to: archivo, atomically: true, encoding: .utf8)
        return leidos
    }

    /// Vacío si no había ninguno
    static func hacer(_ textos: TextosJuego?) -> String {
        guard let textos else { return "" }
        return ([textos.alfabeto.rawValue] + textos.escritos.map { $0.replacingOccurrences(of: "\n", with: salto) }).joined(separator: "\n")
    }

    static func deshacer(_ guardado: String) -> TextosJuego? {
        let lineas = guardado.components(separatedBy: "\n")
        guard let alfabeto = Alfabeto(rawValue: lineas[0]) else { return nil }
        let escritos = lineas.dropFirst().map { $0.replacingOccurrences(of: salto, with: "\n") }
        return TextosJuego(textos: escritos.map(unirPalabras), escritos: escritos, alfabeto: alfabeto)
    }

    private static let espacios = Patron("\\s+")
    private static let palabraCortada = Patron("(?<=\\p{Ll})- (?=\\p{Ll})")

    /// El texto en una línea, con las palabras cortadas al final de una línea («al- most») en una pieza
    static func unirPalabras(_ texto: String) -> String {
        palabraCortada.cambiar(espacios.cambiar(texto, por: " "), por: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func sinAcabar(_ texto: String) -> Bool {
        guard let ultimo = texto.last(where: { !$0.isWhitespace }) else { return false }
        return !".!?…。！？」".contains(ultimo)
    }

    private static func buscarMinusculas(_ rom: [UInt8]) -> Int? {
        var encontradas = [Int](repeating: 0, count: 256)
        rom.withUnsafeBufferPointer { r in
            for palabra in ["that", "this", "have", "with", "your", "what", "there"] {
                let letras = palabra.utf8.map(Int.init)
                let pasos = (1..<letras.count).map { letras[$0] - letras[$0 - 1] }
                let desde = letras[0] - 97
                pasos.withUnsafeBufferPointer { p in
                    for i in 0..<(r.count - letras.count) where Int(r[i + 1]) - Int(r[i]) == p[0] {
                        var bien = true
                        for k in 1..<p.count where Int(r[i + k + 1]) - Int(r[i + k]) != p[k] { bien = false; break }
                        guard bien else { continue }
                        let base = Int(r[i]) - desde
                        if (0...230).contains(base) { encontradas[base] += 1 }
                    }
                }
            }
        }
        let mejor = encontradas.indices.max { encontradas[$0] < encontradas[$1] } ?? 0
        return encontradas[mejor] >= minimoPalabras ? mejor : nil
    }

    private static func buscarMayusculas(_ rom: [UInt8], _ minusculas: Int) -> Int? {
        var encontradas = [Int](repeating: 0, count: 256)
        let h = UInt8(truncatingIfNeeded: minusculas + 7)
        let e = UInt8(truncatingIfNeeded: minusculas + 4)
        rom.withUnsafeBufferPointer { r in
            for i in 0..<(r.count - 2) where r[i + 1] == h && r[i + 2] == e {
                // «The», que empieza muchas frases
                let byte = Int(r[i])
                let base = byte - 19
                if (0...230).contains(base), base != minusculas, !(minusculas...minusculas + 25).contains(byte) { encontradas[base] += 1 }
            }
        }
        // Un espacio antes de «he» es mucho más corriente que «The», pero no está a la distancia de una mayúscula
        return [minusculas - 32, minusculas - 26, minusculas + 26]
            .filter { (0...230).contains($0) && encontradas[$0] >= 5 }
            .max { encontradas[$0] < encontradas[$1] }
    }

    private static let corrientes = Set(("the a an i you your my me we he she it they them his her this that these those is are was be been am do does did don't can can't "
        + "will would could should have has had not no yes to of in on at for from with and or but if so as by up out all what who how where when why "
        + "there here one get got go going come take use used want need know let's let i'm it's that's you're i'll please thank thanks hello hey oh")
        .split(separator: " ").map(String.init))

    static func esLetra(_ c: Unicode.Scalar) -> Bool {
        if c.isASCII { return (c.value >= 65 && c.value <= 90) || (c.value >= 97 && c.value <= 122) }
        // Los huecos y los símbolos no lo son
        return c.properties.isAlphabetic && c.value < 0xE000
    }

    /// Muchas partes de un juego parecen letras sin ser ningún texto
    static func esIngles(_ texto: String) -> Bool {
        var largo = 0, letras = 0, buenas = 0
        for c in texto.unicodeScalars {
            largo += 1
            if esLetra(c) { letras += 1; buenas += 1 } else if c == " " || (0xE000...0xE002).contains(c.value) { buenas += 1 }
        }
        guard (4...maximoLargo).contains(largo), letras >= 4, Float(buenas) >= Float(largo) * 0.72 else { return false }
        let palabras = palabras(texto)
        guard !palabras.isEmpty else { return false }
        let bien = palabras.filter(esPalabra).count, comunes = palabras.filter(esCorriente).count
        guard Float(bien) >= Float(palabras.count) * 0.75 else { return false }
        return comunes >= 2 || (comunes == 1 && palabras.count <= 12)
            || (palabras.count <= 4 && letras >= 5 && texto.last.map { ".!?…".contains($0) } == true)
    }

    static func palabras(_ texto: String) -> [String] {
        texto.lowercased().unicodeScalars.split { $0 == " " || $0 == "-" || $0 == "…" }.compactMap { trozo in
            guard let a = trozo.firstIndex(where: esLetra), let b = trozo.lastIndex(where: esLetra) else { return nil }
            return String(String.UnicodeScalarView(trozo[a...b]))
        }
    }

    static func esCorriente(_ palabra: String) -> Bool { corrientes.contains(palabra) }

    private static func esPalabra(_ palabra: String) -> Bool {
        if esCorriente(palabra) { return true }
        let letras = palabra.unicodeScalars
        return (2...14).contains(letras.count) && letras.contains(where: esVocal) && letras.contains { !esVocal($0) }
    }

    /// El nombre de algo, como «Master Sword» o «Load Game». Una palabra sola dice muy poco para traducirla
    static func esLetrero(_ texto: String) -> Bool {
        let palabras = palabras(texto)
        let letras = texto.unicodeScalars.filter { esLetra($0) || $0 == " " }.count
        return (2...5).contains(palabras.count) && palabras.allSatisfy { $0.count > 1 && esPalabra($0) } && palabras.contains { $0.count > 3 }
            && Float(letras) >= Float(texto.unicodeScalars.count) * 0.85
    }

    private static func esVocal(_ c: Unicode.Scalar) -> Bool {
        switch c {
        case "a", "e", "i", "o", "u", "y", "é": true
        default: false
        }
    }
}

/// Una expresión regular con lo poco que hace falta aquí.
struct Patron {
    let regla: NSRegularExpression

    init(_ texto: String, mayusculasIgual: Bool = false) {
        // Los patrones están escritos en la app: si uno está mal, es un fallo que tiene que verse al probarla
        regla = try! NSRegularExpression(pattern: texto, options: mayusculasIgual ? .caseInsensitive : [])
    }

    /// `por` es una plantilla: `$1` es el primer grupo
    func cambiar(_ texto: String, por: String) -> String {
        regla.stringByReplacingMatches(in: texto, range: NSRange(texto.startIndex..., in: texto), withTemplate: por)
    }

    func cambiar(_ texto: String, _ cambio: (String) -> String) -> String {
        let t = texto as NSString
        var resultado = ""
        var desde = 0
        for m in regla.matches(in: texto, range: NSRange(location: 0, length: t.length)) {
            resultado += t.substring(with: NSRange(location: desde, length: m.range.location - desde))
            resultado += cambio(t.substring(with: m.range))
            desde = m.range.location + m.range.length
        }
        return resultado + t.substring(from: desde)
    }

    /// Todas las veces que aparece
    func todos(_ texto: String) -> [String] {
        let t = texto as NSString
        return regla.matches(in: texto, range: NSRange(location: 0, length: t.length)).map { t.substring(with: $0.range) }
    }

    /// Los grupos de la primera vez que aparece. El que no se usa va vacío
    func grupos(_ texto: String, entero: Bool = false) -> [String]? {
        let t = texto as NSString
        let todo = NSRange(location: 0, length: t.length)
        guard let m = regla.firstMatch(in: texto, range: todo), !entero || m.range == todo else { return nil }
        return (1..<max(m.numberOfRanges, 1)).map { m.range(at: $0).location == NSNotFound ? "" : t.substring(with: m.range(at: $0)) }
    }
}

// MARK: - Cómo escribe cada tipo de juego

protocol LectorTextosJuego {
    func leer(_ rom: [UInt8], _ alTexto: (String) -> Void)
}

/// El texto que se va leyendo.
private struct Escrito {
    var texto = ""
    var largo = 0

    mutating func poner(_ s: String) {
        texto += s
        largo += s.utf16.count
        // Tan largo no es un texto
        if largo > TextosJuego.maximoLargo { vaciar() }
    }

    mutating func poner(_ c: Character) { poner(String(c)) }

    mutating func soltar(_ alTexto: (String) -> Void) {
        if largo > 3 { alTexto(texto) }
        if largo > 0 { vaciar() }
    }

    mutating func vaciar() {
        texto.removeAll(keepingCapacity: true)
        largo = 0
    }
}

/// Los Pokémon de Game Boy en inglés, y los que los aficionados hacen con ellos
struct LetrasPokemonGB: LectorTextosJuego {
    /// Lo que pone una casilla de la pantalla
    static let letras: [String?] = {
        var c = [String?](repeating: nil, count: 256)
        let resto: [(Int, String)] = [
            (0xBB, "'d"), (0xBC, "'l"), (0xBD, "'s"), (0xBE, "'t"), (0xBF, "'v"), (0xE4, "'r"), (0xE5, "'m"),
            (0xD0, "'d"), (0xD1, "'l"), (0xD2, "'m"), (0xD3, "'r"), (0xD4, "'s"), (0xD5, "'t"), (0xD6, "'v"),
            (0x9A, "("), (0x9B, ")"), (0x9C, ":"), (0x9D, ";"), (0x9E, "["), (0x9F, "]"), (0xBA, "é"), (0xEA, "é"), (0xE0, "'"),
            (0xE1, "PK"), (0xE2, "MN"), (0xE3, "-"), (0xE6, "?"), (0xE7, "!"), (0xE8, "."), (0xE9, "&"), (0xF1, "×"), (0xF2, "."),
            (0xF3, "/"), (0xF4, ","), (0xF0, "¥"), (0xEF, "♂"), (0xF5, "♀"), (0x7F, " "), (0x75, "…"), (0x54, "POKé"), (0x24, "POKé"),
            (0x56, "……"), (0x5B, "PC"), (0x5C, "TM"), (0x5D, "TRAINER"), (0x5E, "ROCKET"), (0x4A, "PKMN"), (0x25, ""),
        ]
        for (i, t) in resto { c[i] = t }
        for i in 0..<26 {
            c[0x80 + i] = String(UnicodeScalar(UInt8(65 + i)))
            c[0xA0 + i] = String(UnicodeScalar(UInt8(97 + i)))
        }
        for i in 0..<10 { c[0xF6 + i] = String(i) }
        return c
    }()

    /// nil si no es una letra
    static func letra(_ casilla: Int) -> String? { casilla < 0x75 ? nil : letras[casilla] }

    func leer(_ rom: [UInt8], _ alTexto: (String) -> Void) {
        let letras = Self.letras
        var e = Escrito()
        var i = 0
        func en(_ salto: Int) -> Int { i + salto < rom.count ? Int(rom[i + salto]) : -1 }
        while i < rom.count {
            let byte = Int(rom[i])
            if let conocida = letras[byte] {
                e.poner(conocida)
            } else {
                switch byte {
                case 0x4E, 0x4F, 0x55, 0x22, 0x4B, 0x4C: e.poner("\n")
                case 0x1F: e.poner(" ")
                // Otra página. Algunos juegos la pasan en mitad de una frase, que hay que traducir entera
                case 0x51 where TextosJuego.sinAcabar(e.texto): e.poner("\n")
                case 0x52, 0x14: e.poner(TextosJuego.jugador)
                case 0x53: e.poner(TextosJuego.rival)
                case 0x59, 0x5A, 0x3F, 0x49: e.poner(TextosJuego.otro)
                // El texto sigue después de algo que se escribe desde la memoria
                case 0x50 where en(1) == 0x01 && en(4) == 0x00:
                    e.poner(TextosJuego.otro)
                    i += 4
                case 0x50 where (en(1) == 0x09 || en(1) == 0x02) && en(5) == 0x00:
                    e.poner(TextosJuego.otro)
                    i += 5
                default: e.soltar(alTexto)
                }
            }
            i += 1
        }
        e.soltar(alTexto)
    }
}

/// Los Pokémon de Game Boy Advance en inglés, y los que los aficionados hacen con ellos
struct LetrasPokemonGBA: LectorTextosJuego {
    static let letras: [String?] = {
        var c = [String?](repeating: nil, count: 256)
        for i in 0..<26 {
            c[0xBB + i] = String(UnicodeScalar(UInt8(65 + i)))
            c[0xD5 + i] = String(UnicodeScalar(UInt8(97 + i)))
        }
        for i in 0..<10 { c[0xA1 + i] = String(i) }
        let resto: [(Int, String)] = [
            (0x00, " "), (0x1B, "é"), (0x2D, "&"), (0x34, "Lv"), (0x53, "PK"), (0x54, "MN"), (0xAB, "!"), (0xAC, "?"), (0xAD, "."),
            (0xAE, "-"), (0xAF, "·"), (0xB0, "…"), (0xB1, "\""), (0xB2, "\""), (0xB3, "'"), (0xB4, "'"), (0xB5, "♂"), (0xB6, "♀"),
            (0xB7, "¥"), (0xB8, ","), (0xB9, "×"), (0xBA, "/"), (0xF0, ":"), (0x5C, "("), (0x5D, ")"),
        ]
        for (i, t) in resto { c[i] = t }
        return c
    }()
    /// Cuántos bytes siguen a cada orden de color, tamaño, pausa…
    static let ordenes = [0, 1, 1, 1, 3, 1, 1, 0, 1, 0, 0, 2, 1, 1, 1, 0, 2, 1, 1, 1, 1, 0, 0, 0, 0]

    func leer(_ rom: [UInt8], _ alTexto: (String) -> Void) {
        let letras = Self.letras
        var e = Escrito()
        var espacios = 0
        var i = 0
        while i < rom.count {
            let byte = Int(rom[i])
            let siguiente = i + 1 < rom.count ? Int(rom[i + 1]) : 0
            espacios = byte == 0 ? espacios + 1 : 0
            if espacios > 3 {
                e.soltar(alTexto)
                espacios = 0
            } else if let letra = letras[byte] {
                e.poner(letra)
            } else {
                switch byte {
                case 0xFE, 0xFA: e.poner("\n")
                case 0xFB where TextosJuego.sinAcabar(e.texto): e.poner("\n")
                case 0xFC where siguiente < Self.ordenes.count: i += 1 + Self.ordenes[siguiente]
                case 0xFD:
                    e.poner(siguiente == 1 ? TextosJuego.jugador : (siguiente == 6 ? TextosJuego.rival : TextosJuego.otro))
                    i += 1
                default:
                    e.soltar(alTexto)
                    espacios = 0
                }
            }
            i += 1
        }
        e.soltar(alTexto)
    }
}

struct LetrasASCII: LectorTextosJuego {
    func leer(_ rom: [UInt8], _ alTexto: (String) -> Void) {
        var e = Escrito()
        for byte in rom {
            switch byte {
            case 0x20...0x7E: e.poner(Character(UnicodeScalar(byte)))
            case 0x0A, 0x0D: e.poner("\n")
            default: e.soltar(alTexto)
            }
        }
        e.soltar(alTexto)
    }
}

/// Solo se conocen las letras. Qué son los demás números se deduce de dónde están.
struct LetrasDescubiertas: LectorTextosJuego {
    private let minusculas: Int
    private let mayusculas: Int?
    private let espacio: Int
    private let saltos: Set<Int>

    init(_ rom: [UInt8], minusculas: Int, mayusculas: Int?) {
        self.minusculas = minusculas
        self.mayusculas = mayusculas
        var entre = [Int](repeating: 0, count: 256)
        rom.withUnsafeBufferPointer { r in
            func minuscula(_ i: Int) -> Bool { Int(r[i]) >= minusculas && Int(r[i]) <= minusculas + 25 }
            guard r.count > 4 else { return }
            for i in 2..<(r.count - 2) where !minuscula(i) && minuscula(i - 1) && minuscula(i + 1) && minuscula(i - 2) && minuscula(i + 2) {
                entre[Int(r[i])] += 1
            }
        }
        if let m = mayusculas { for i in m...(m + 25) { entre[i] = 0 } }
        let sitio = entre.indices.max { entre[$0] < entre[$1] } ?? 0
        espacio = sitio
        saltos = Set(entre.indices.filter { $0 != sitio && entre[$0] > entre[sitio] / 12 })
    }

    private func letra(_ byte: Int) -> Character? {
        if byte >= minusculas, byte <= minusculas + 25 { return Character(UnicodeScalar(UInt8(97 + byte - minusculas))) }
        if let m = mayusculas, byte >= m, byte <= m + 25 { return Character(UnicodeScalar(UInt8(65 + byte - m))) }
        return nil
    }

    func leer(_ rom: [UInt8], _ alTexto: (String) -> Void) {
        var e = Escrito()
        func en(_ i: Int) -> Int { i < rom.count ? Int(rom[i]) : -1 }
        for i in rom.indices {
            let byte = Int(rom[i])
            if let l = letra(byte) {
                e.poner(l)
                continue
            }
            if byte == espacio || saltos.contains(byte) {
                e.poner(byte == espacio ? " " : "\n")
                continue
            }
            guard let ultima = e.texto.last, ultima.isLetter else {
                e.soltar(alTexto)
                continue
            }
            let siguiente = en(i + 1)
            if let s = letra(siguiente), s.isLowercase {
                e.poner("'")
            } else if siguiente == espacio || saltos.contains(siguiente) {
                let despues = letra(en(i + 2))
                e.poner(despues == nil || despues!.isUppercase ? "." : ",")
            } else {
                e.poner(".")
                e.soltar(alTexto)
            }
        }
        e.soltar(alTexto)
    }
}
