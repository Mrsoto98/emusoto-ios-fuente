import Foundation

/// Muchos juegos escriben solo con hiragana, porque son para niños o porque en sus letras no cabe más, y el traductor no los entiende:
/// «きみの なまえ» sale sin sentido, y «君の名前», como «tu nombre». Esto escribe las palabras como lo haría un adulto. De todas las maneras
/// de cortar una frase en palabras, elige la de las palabras más corrientes y que mejor van juntas (KanjiWriter.kt en Android).
///
/// El diccionario lo hace arte/scripts/mkjapones.py, en el repositorio de Android, donde está explicado su formato.
final class EscritorKanji: @unchecked Sendable {
    private struct Palabra {
        let clase: Int
        let coste: Int
        let texto: [UInt16]
    }

    /// `antes`: el mejor paso para llegar a su principio, en la lista de todos. -1 al empezar
    private struct Paso {
        let clase: Int
        let coste: Int
        let texto: [UInt16]
        let antes: Int
    }

    private var filas: [Int] = []
    private var columnas: [Int] = []
    private var atadas: [Bool] = []
    private var juntas: [Int8] = []
    private var ancho = 0
    private var nombre = 0
    private var palabras: [[UInt16]: [Palabra]] = [:]

    /// Para que prefiera una palabra larga a varias cortas
    private static let costePalabra = 3000
    /// Lo que siempre va detrás de otra palabra, al principio de una frase
    private static let costeAtada = 7000
    private static let costeNombre = 3000
    private static let costeDesconocida = 9000
    private static let costeLetra = 2500
    private static let masLarga = 14
    private static let desconocidaMasLarga = 6
    /// Parte de las letras. Con más, el autor ya ha escrito con kanji lo que tenía que ir así
    private static let pocosKanji: Float = 0.12

    /// nil si el archivo no está bien
    init?(_ d: [UInt8]) {
        guard d.count > 12, d.marca(0) == "KJ1\0" else { return nil }
        let clases = d.corto(4), alto = d.corto(6)
        ancho = d.corto(8)
        nombre = d.corto(10)
        let inicio = 12 + clases * 5
        let fin = inicio + alto * ancho
        guard fin < d.count else { return nil }
        for i in 0..<clases {
            filas.append(d.corto(12 + i * 5))
            columnas.append(d.corto(14 + i * 5))
            atadas.append(d[16 + i * 5] != 0)
        }
        juntas = d[inicio..<fin].map { Int8(bitPattern: $0) }
        palabras.reserveCapacity(32_000)
        for linea in d[fin...].split(separator: 0x0A) {
            guard let tab = linea.firstIndex(of: 9) else { continue }
            let lectura = Array(String(decoding: linea[..<tab], as: UTF8.self).utf16)
            let partes = linea[(tab + 1)...].split(separator: 0x20)
            var formas: [Palabra] = []
            for n in stride(from: 0, to: partes.count - 2, by: 3) {
                let escrita = partes[n + 2]
                let texto = escrita.elementsEqual([0x3D]) ? lectura : Array(String(decoding: escrita, as: UTF8.self).utf16)
                formas.append(Palabra(clase: Self.numero(partes[n]), coste: Self.numero(partes[n + 1]) * 50, texto: texto))
            }
            palabras[lectura] = formas
        }
    }

    private static func numero(_ s: ArraySlice<UInt8>) -> Int {
        var n = 0
        for c in s where c >= 0x30 && c <= 0x39 { n = n * 10 + Int(c) - 0x30 }
        return s.first == 0x2D ? -n : n
    }

    private func juntar(_ a: Int, _ b: Int) -> Int { Int(juntas[filas[a] * ancho + columnas[b]]) * 250 }

    private static func esEspacio(_ c: UInt16) -> Bool { c == 0x20 || c == 0x0A || c == 0x3000 || c == 0x09 || c == 0x0D || c == 0xA0 }

    private static func esPalabra(_ c: UInt16) -> Bool {
        if c == Japones.alargada || (0xE000...0xE002).contains(c) { return true }
        guard let u = Unicode.Scalar(c) else { return false }
        return u.properties.isAlphabetic || u.properties.numericType == .decimal
    }

    /// El texto sin espacios, que en japonés solo se usan cuando no hay kanji. Aquí dicen además dónde acaba una palabra
    func escribir(_ texto: String) -> String {
        let original = Array(texto.utf16)
        let kanji = original.filter(Japones.esKanji).count, letras = original.filter(Japones.esLetra).count
        // Ya está como tiene que estar
        if Float(kanji) > Float(letras) * Self.pocosKanji { return String(decoding: original.filter { !Self.esEspacio($0) }, as: UTF16.self) }
        var u: [UInt16] = []
        var empieza = [Bool](repeating: false, count: original.count + 1)
        for c in original { if Self.esEspacio(c) { empieza[u.count] = true } else { u.append(c) } }
        guard !u.isEmpty else { return "" }
        var pasos = [Paso(clase: 0, coste: 0, texto: [], antes: -1)]
        var llegan = [[Int]](repeating: [], count: u.count + 1)
        llegan[0] = [0]

        for desde in u.indices where !llegan[desde].isEmpty {
            let antes = llegan[desde]
            func anadir(_ hasta: Int, _ clase: Int, _ coste: Int, _ escrita: [UInt16]) {
                var mejor = antes[0], menor = Int.max
                for p in antes {
                    let total = pasos[p].coste + juntar(pasos[p].clase, clase)
                    if total < menor { (mejor, menor) = (p, total) }
                }
                let nuevo = Paso(clase: clase, coste: menor + coste, texto: escrita, antes: mejor)
                if let i = llegan[hasta].firstIndex(where: { pasos[$0].clase == clase }) {
                    guard pasos[llegan[hasta][i]].coste > nuevo.coste else { return }
                    llegan[hasta][i] = pasos.count
                } else {
                    llegan[hasta].append(pasos.count)
                }
                pasos.append(nuevo)
            }

            let primera = u[desde]
            if !Japones.esHiragana(primera) {
                var hasta = desde + 1
                guard Self.esPalabra(primera) else {
                    anadir(hasta, 0, 0, [primera])
                    continue
                }
                while hasta < u.count, !empieza[hasta], !Japones.esHiragana(u[hasta]), Self.esPalabra(u[hasta]) { hasta += 1 }
                // Cómo acaba una palabra que empieza con un kanji es parte de ella
                if Japones.esKanji(u[hasta - 1]) { while hasta < u.count, !empieza[hasta], Japones.esHiragana(u[hasta]) { hasta += 1 } }
                anadir(hasta, nombre, Self.costeNombre, Array(u[desde..<hasta]))
                continue
            }
            let deFrase = desde == 0 || empieza[desde] || !Self.esPalabra(u[desde - 1])
            for hasta in (desde + 1)...min(u.count, desde + Self.masLarga) {
                let lectura = Array(u[desde..<hasta])
                for p in palabras[lectura] ?? [] {
                    anadir(hasta, p.clase, p.coste + Self.costePalabra + (deFrase && atadas[p.clase] ? Self.costeAtada : 0), p.texto)
                }
                if hasta - desde <= Self.desconocidaMasLarga { anadir(hasta, nombre, Self.costeDesconocida + Self.costeLetra * (hasta - desde), lectura) }
                if hasta < u.count, empieza[hasta] || (!Japones.esHiragana(u[hasta]) && u[hasta] != Japones.alargada) { break }
            }
        }
        func total(_ p: Int) -> Int { pasos[p].coste + juntar(pasos[p].clase, 0) }
        guard var paso = llegan[u.count].min(by: { total($0) < total($1) }) else { return String(decoding: u, as: UTF16.self) }
        var escritas: [[UInt16]] = []
        while paso >= 0 {
            escritas.append(pasos[paso].texto)
            paso = pasos[paso].antes
        }
        return String(decoding: escritas.reversed().flatMap { $0 }, as: UTF16.self)
    }
}

/// Firefox solo traduce del japonés al inglés, y de ahí a los demás idiomas. Esto es lo que va antes y en medio (JapaneseTexts.kt en Android).
final class TextosJapones: @unchecked Sendable {
    private let escritor: EscritorKanji
    private let nombres: Patron
    private static let sueltas = Patron("[ァ-ヺー]+")
    private static let masCorto = 4
    private static let puntosSueltos = Patron("(?:\\s*\\.){2,}")

    /// Los nombres de los Pokémon en japonés y en los idiomas de Europa, donde son los mismos
    static let pokemon: [String: String] = {
        guard let url = archivo("pokemon.txt"), let texto = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        return texto.split(separator: "\n").reduce(into: [:]) { todos, linea in
            let partes = linea.split(separator: "=", maxSplits: 1)
            if partes.count == 2 { todos[String(partes[0])] = String(partes[1]) }
        }
    }()

    private static func archivo(_ nombre: String) -> URL? { Bundle.main.url(forResource: nombre, withExtension: nil, subdirectory: "Traductor") }

    /// Tarda un momento: mejor fuera del hilo principal
    static func abrir() -> TextosJapones? {
        guard let url = archivo("kanji.bin"), let datos = try? Data(contentsOf: url), let escritor = EscritorKanji([UInt8](datos)) else { return nil }
        return TextosJapones(escritor)
    }

    private init(_ escritor: EscritorKanji) {
        self.escritor = escritor
        // Los más largos primero, porque algunos nombres empiezan como otros
        let largos = Self.pokemon.keys.filter { $0.utf16.count >= Self.masCorto }.sorted { ($0.utf16.count, $0) > ($1.utf16.count, $1) }
        nombres = Patron(largos.isEmpty ? "(?!)" : largos.joined(separator: "|"))
    }

    /// Palabras que solo se distinguen por la de antes: comprar y ganar, volver y cambiar
    private static let suenanIgual: [(Patron, String)] = [
        (Patron("(?<!とは)いえ(?=[にへ])"), "家"), (Patron("を勝(?=[わいうえおっ])"), "を買"),
        (Patron("(?<=[家村城町国])に変え(?=[るれ])"), "に帰"), (Patron("へ変え(?=[るれ])"), "へ帰"),
    ]

    /// Sus frases, escritas como mejor las entiende el traductor
    func paraTraducir(_ texto: String) -> [String] {
        Japones.frases(NombresJuego.conSuplentes(Japones.letrasNormales(texto))).map { frase in
            let conNombres = Self.sueltas.cambiar(frase) { nombres.grupos($0, entero: true) == nil ? $0 : Self.pokemon[$0] ?? $0 }
            return Self.suenanIgual.reduce(escritor.escribir(conNombres)) { $1.0.cambiar($0, por: $1.1) }
        }
    }

    private static func termino(_ japones: String, _ mal: String, _ bien: String) -> (Patron, Patron, String) { (Patron(japones), Patron(mal, mayusculasIgual: true), bien) }

    /// Palabras que en un juego quieren decir otra cosa que la que entiende el traductor
    private static let glosario = [
        termino("セーブ|きろく|記録", "\\b(save|record)(?: (?:it|this|the (?:record|data)))?(?=[?.!]|$)", "save the game"),
        termino("ロード", "\\bload(?: it)?(?=[?.!]|$)", "load the game"),
        termino("でんげん|電源", "\\bturn off(?: the)?(?: power)?(?=[?.!]|$)", "turn off the console"),
        termino("まおう|魔王", "\\b(?:the )?(?:devil|demon|satan)\\b(?! king)", "the Demon King"),
        termino("たからばこ|宝箱", "\\btreasure box", "treasure chest"),
        termino("たいりょく|体力", "\\bphysical strength\\b", "health"),
        termino("ゴールド", "\\bgolds\\b", "gold coins"),
        termino("スライム", "\\b(?:the )?slime\\b", "Slime"),
        termino("つうしん|通信", "\\bin communication\\b", "connecting"),
    ]

    /// `frases`: lo que ha dicho el traductor de cada una
    func deVuelta(_ texto: String, _ frases: [String]) -> String {
        let ingles = frases.map { Self.puntosSueltos.cambiar($0, por: "…").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return Self.glosario.reduce(ingles) { $1.0.grupos(texto) == nil ? $0 : $1.1.cambiar($0, por: $1.2) }
    }
}
