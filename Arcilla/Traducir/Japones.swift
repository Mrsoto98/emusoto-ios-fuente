import Foundation

/// En qué idioma está un juego. Cada uno tiene su lector de imágenes y su diccionario.
enum IdiomaJuego: Sendable { case ingles, japones }

/// Cuáles son las letras del japonés, y cómo distinguir un texto de lo que solo lo parece (Japanese.kt en Android).
/// Trabaja con UInt16 porque se miran juegos enteros, y todas sus letras caben en uno.
enum Japones {
    static let alargada: UInt16 = 0x30FC

    static func esHiragana(_ c: UInt16) -> Bool { c >= 0x3041 && c <= 0x3096 }
    static func esKatakana(_ c: UInt16) -> Bool { c >= 0x30A1 && c <= 0x30FA || c == alargada }
    static func esKanji(_ c: UInt16) -> Bool { c >= 0x4E00 && c <= 0x9FFF || c == 0x3005 }
    static func esLetra(_ c: UInt16) -> Bool { esHiragana(c) || esKatakana(c) || esKanji(c) }

    /// Hay que traducirlo del japonés. Un juego japonés puede tener palabras en inglés, pero no al revés
    static func esta(en texto: String) -> Bool {
        var japonesas = 0, letras = 0
        for c in texto.utf16 {
            if esLetra(c) {
                japonesas += 1
                letras += 1
            } else if let u = Unicode.Scalar(c), TextosJuego.esLetra(u) {
                letras += 1
            }
        }
        return japonesas >= 2 && Float(japonesas) >= Float(letras) * 0.3
    }

    /// Algo de la pantalla que merece la pena traducir. Si solo hay letras de un tipo tienen que ser más, porque los dibujos se confunden con ellas
    static func mereceTraducir(_ texto: String) -> Bool {
        guard esta(en: texto) else { return false }
        let u = Array(texto.utf16)
        return u.filter(esHiragana).count >= 2 || u.filter(esKanji).count >= 2 || u.filter(esKatakana).count >= 3
    }

    /// Con ellas se escribe la mitad de un diálogo. En lo que no es un texto, todas salen igual de a menudo
    private static let comunes = Set("のいたはにてとしなかがでるをっもうんらきあすこまさりれだ".utf16)
    private static let parejas: Set<UInt32> = Set(["です", "ます", "った", "して", "ない", "この", "その", "から", "てい", "ある", "いる", "とう", "んだ", "れた", "には", "のは",
                                                   "こと", "もの", "する", "した", "って", "だ！", "かな", "ょう"].map { pareja in
        let u = Array(pareja.utf16)
        return UInt32(u[0]) << 16 | UInt32(u[1])
    })
    private static let finales = Set("。！？…」!?".utf16)
    static let maximoLargo = 600

    static func esFrase(_ texto: String) -> Bool { esFrase(Array(texto.utf16)) }

    /// Muchas partes de un juego se pueden leer como letras sin ser ningún texto
    static func esFrase(_ texto: [UInt16]) -> Bool {
        var largo = 0, letras = 0, hiragana = 0, corrientes = 0, kana = 0, cambios = 0
        var hayPareja = false, antesHiragana = false
        var antes: UInt16 = 0x20
        for c in texto {
            // Los espacios seguidos cuentan como uno
            let espacio = c == 0x20 || c == 0x0A || c == 0x3000
            if espacio {
                if antes != 0x20 { largo += 1 }
                antes = 0x20
                continue
            }
            largo += 1
            if esLetra(c) {
                letras += 1
                let h = esHiragana(c)
                if h {
                    hiragana += 1
                    if comunes.contains(c) { corrientes += 1 }
                }
                if h || (esKatakana(c) && c != alargada) {
                    // Las palabras de un tipo o de otro tienen varias letras
                    if kana > 0, h != antesHiragana { cambios += 1 }
                    kana += 1
                    antesHiragana = h
                }
            }
            if !hayPareja, parejas.contains(UInt32(antes) << 16 | UInt32(c)) { hayPareja = true }
            antes = c
        }
        guard largo >= 4, largo <= maximoLargo, hiragana >= 3, Float(letras) >= Float(largo) * 0.55, Float(hiragana) >= Float(letras) * 0.25 else { return false }
        guard Float(cambios) <= Float(kana) * 0.3, Float(corrientes) >= Float(hiragana) * 0.5 else { return false }
        if hayPareja { return true }
        guard Float(hiragana) >= Float(letras) * 0.4, let ultima = texto.last(where: { $0 != 0x20 && $0 != 0x0A && $0 != 0x3000 }) else { return false }
        return finales.contains(ultima)
    }

    private static let otrosAnchos = Patron("[\\uFF01-\\uFF9F]+")

    /// Las letras estrechas pasan a ser las normales, y los números y las letras latinas anchas también
    static func letrasNormales(_ texto: String) -> String {
        otrosAnchos.cambiar(texto) { $0.precomposedStringWithCompatibilityMapping }
            .replacingOccurrences(of: "!", with: "！").replacingOccurrences(of: "?", with: "？")
    }

    /// Lo que son las marcas del japonés en los demás idiomas
    static func marcasNormales(_ texto: String) -> String {
        String(texto.map { c -> Character in
            switch c {
            case "。": "."
            case "、": ","
            case "！": "!"
            case "？": "?"
            case "「", "」", "『", "』": "\""
            case "（": "("
            case "）": ")"
            case "　": " "
            default: c
            }
        })
    }

    private static let pequenas = Array("ぁぃぅぇぉっゃゅょゎゕゖ".utf16)
    private static let grandes = Array("あいうえおつやゆよわかけ".utf16)

    /// La misma letra para todas las que un lector de imágenes confunde. nil si no es una del japonés, o si se pierde con facilidad
    static func plegar(_ c: UInt16) -> UInt16? {
        // Se parecen al número uno y a un guion
        if c == alargada || c == 0x4E00 { return nil }
        let h = c >= 0x30A1 && c <= 0x30F6 ? c - 0x60 : c
        if let i = pequenas.firstIndex(of: h) { return grandes[i] }
        return esHiragana(h) || esKanji(c) ? h : nil
    }

    private static let unaFrase = Patron("[^。！？!?…\\n]*[。！？!?…]*[」』）)]*")

    /// El traductor no sabe dónde acaban las frases del japonés, porque no hay espacios entre ellas
    static func frases(_ texto: String) -> [String] { unaFrase.todos(texto).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
}

/// Averigua si un juego está en inglés o en japonés con lo que se lee en su pantalla. Cada idioma tiene su lector, que no entiende las
/// letras del otro: cuando uno no encuentra nada durante un rato, mira el otro (LanguageDetector.kt en Android).
struct DetectorIdioma {
    /// El del lector que hay que usar
    private(set) var lector: IdiomaJuego
    /// nil hasta que se lee algo en él
    private(set) var hallado: IdiomaJuego?
    private let conJapones: Bool
    private var miradas = 0
    private var paciencia = primeras

    private static let primeras = 5
    /// Cuando ya ha leído algo en ese idioma
    private static let seguro = 20
    private static let maximo = 40
    private static let bastantesLetras = 8

    init(_ sabido: IdiomaJuego?, conJapones: Bool) {
        self.conJapones = conJapones
        lector = sabido == .japones && conJapones ? .japones : .ingles
        hallado = sabido
    }

    var otro: IdiomaJuego { lector == .ingles ? .japones : .ingles }

    private static func hayIngles(_ textos: [String]) -> Bool { textos.contains { $0.count >= bastantesLetras && TextosJuego.esIngles($0) } }

    /// `textos`: lo leído con `lector` en una imagen distinta de la anterior. Dice si tiene que mirarla el otro lector
    mutating func ver(_ textos: [String]) -> Bool {
        if lector == .japones, textos.contains(where: Japones.mereceTraducir) {
            encontrado(.japones)
        } else if Self.hayIngles(textos) {
            if lector == .ingles { encontrado(.ingles) } else { miradas += 2 }
        } else {
            miradas += 1
        }
        return conJapones && miradas >= paciencia
    }

    /// `textos`: lo que ha encontrado el otro lector en la misma imagen
    mutating func comparar(_ textos: [String]) {
        miradas = 0
        let nuevo = otro
        if nuevo == .japones ? textos.contains(where: Japones.mereceTraducir) : Self.hayIngles(textos) {
            lector = nuevo
            encontrado(nuevo)
        } else {
            // Puede haber solo dibujos mucho rato, y no merece la pena mirarlos todos dos veces
            paciencia = min(paciencia * 2, Self.maximo)
        }
    }

    private mutating func encontrado(_ idioma: IdiomaJuego) {
        hallado = idioma
        miradas = 0
        paciencia = Self.seguro
    }
}
