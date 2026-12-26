import Foundation

/// Saca los textos de los juegos de Game Boy y Game Boy Advance en japonés: los de los Pokémon, y los que usan las letras que tenían los
/// ordenadores japoneses (JapaneseScripts.kt en Android).
enum JuegosJapon {
    private static let maximoTextos = 30_000
    private static let minimoTextos = 20
    /// Ninguno de Game Boy es más grande
    private static let maximoGB = 8 * 1024 * 1024

    /// Los textos van juntos, y lo que solo lo parece está solo entre muchos otros que no lo son
    struct Buenos {
        private var cuenta = 0
        private var buenos: [(sitio: Int, crudo: String)] = []
        private static let alrededor = 15
        private static let minimo: Float = 0.25

        mutating func anadir(_ crudo: String) { anadir(Array(crudo.utf16)) }

        mutating func anadir(_ crudo: [UInt16]) {
            if Japones.esFrase(crudo) { buenos.append((cuenta, String(decoding: crudo, as: UTF16.self))) }
            cuenta += 1
        }

        /// Sin repetir ninguno
        func todos(maximo: Int) -> (textos: [String], escritos: [String]) {
            var textos: [String] = [], escritos: [String] = []
            var vistos = Set<String>()
            var primero = 0, ultimo = 0
            for (sitio, crudo) in buenos where textos.count < maximo {
                while buenos[primero].sitio < sitio - Self.alrededor { primero += 1 }
                while ultimo < buenos.count, buenos[ultimo].sitio <= sitio + Self.alrededor { ultimo += 1 }
                let cerca = min(sitio + Self.alrededor, cuenta - 1) - max(sitio - Self.alrededor, 0) + 1
                guard Float(ultimo - primero) >= Float(cerca) * Self.minimo else { continue }
                let texto = TextosJuego.unirPalabras(crudo)
                if vistos.insert(texto).inserted {
                    textos.append(texto)
                    escritos.append(crudo)
                }
            }
            return (textos, escritos)
        }
    }

    /// nil si no se encuentran
    static func leer(_ rom: [UInt8]) -> TextosJuego? {
        var hallados: [TextosJuego] = []
        func probar(_ alfabeto: TextosJuego.Alfabeto, _ leer: ((inout Buenos) -> Void)) {
            var buenos = Buenos()
            leer(&buenos)
            let (textos, escritos) = buenos.todos(maximo: maximoTextos)
            hallados.append(TextosJuego(textos: textos, escritos: escritos, alfabeto: alfabeto))
        }
        if rom.count <= maximoGB { probar(.pokemonJapon) { leerPokemonGB(rom, &$0) } }
        probar(.pokemonJapon) { leerPokemonGBA(rom, &$0) }
        probar(.shiftJis) { b in FormatosTexto.shiftJis(rom).forEach { b.anadir($0) } }
        guard let mejor = hallados.max(by: { $0.letras < $1.letras }), mejor.textos.count >= minimoTextos else { return nil }
        return mejor
    }

    private struct Pluma {
        var texto: [UInt16] = []
        private static let finales = Set(".!?…。！？」".utf16)

        var sinAcabar: Bool {
            guard let u = texto.last(where: { $0 != 0x20 && $0 != 0x0A }) else { return false }
            return !Self.finales.contains(u)
        }

        mutating func acabar(_ buenos: inout Buenos) {
            if texto.count >= 4, texto.count <= Japones.maximoLargo { buenos.anadir(texto) }
            texto.removeAll(keepingCapacity: true)
        }
    }

    private static func poner(_ letras: String, desde: Int, en tabla: inout [[UInt16]]) {
        for (i, c) in letras.utf16.enumerated() { tabla[desde + i] = [c] }
    }

    private static let salto: UInt16 = 0x0A
    private static let jugador: UInt16 = 0xE000
    private static let rival: UInt16 = 0xE001
    private static let otro: UInt16 = 0xE002

    /// Rojo, Verde, Azul, Amarillo, Oro, Plata y Cristal
    private static let letrasGB: [[UInt16]] = {
        var t = [[UInt16]](repeating: [], count: 256)
        poner("ガギグゲゴザジズゼゾダヂヅデド", desde: 0x05, en: &t)
        poner("バビブボ", desde: 0x19, en: &t)
        poner("がぎぐげござじずぜぞだぢづでど", desde: 0x26, en: &t)
        poner("ばびぶべぼ", desde: 0x3A, en: &t)
        poner("パピプポぱぴぷぺぽ", desde: 0x40, en: &t)
        poner("アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフホマミムメモヤユヨラルレロワヲンッャュョィあいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんっゃゅょー", desde: 0x80, en: &t)
        poner("？！。ァゥェ", desde: 0xE6, en: &t)
        poner("円×．／ォ♀０１２３４５６７８９", desde: 0xF0, en: &t)
        let resto: [(Int, String)] = [
            (0x7F, " "), (0xEF, "♂"), (0x70, "「"), (0x71, "」"), (0x72, "『"), (0x73, "』"), (0x74, "・"), (0x75, "…"), (0x54, "ポケモン"), (0x56, "……"),
            (0x5B, "パソコン"), (0x5C, "わざマシン"), (0x5D, "トレーナー"), (0x5E, "ロケットだん"), (0x1D, "に "), (0x1E, "って"), (0x1F, "を "), (0x22, "た！"),
            (0x23, "こうげき"), (0x24, "は "), (0x25, "の "), (0x36, "わたし"), (0x37, "ここは"), (0x4A, "が "),
        ]
        for (i, s) in resto { t[i] = Array(s.utf16) }
        return t
    }()

    private static func leerPokemonGB(_ rom: [UInt8], _ buenos: inout Buenos) {
        let letras = letrasGB
        var p = Pluma()
        var i = 0
        func en(_ salto: Int) -> Int { i + salto < rom.count ? Int(rom[i + salto]) : -1 }
        while i < rom.count {
            let byte = Int(rom[i])
            if !letras[byte].isEmpty {
                p.texto += letras[byte]
            } else {
                switch byte {
                case 0x4E, 0x4F, 0x55, 0x4B, 0x4C: p.texto.append(salto)
                case 0x51 where p.sinAcabar: p.texto.append(salto)
                case 0x52, 0x14: p.texto.append(jugador)
                case 0x53: p.texto.append(rival)
                case 0x59, 0x5A, 0x3F, 0x49: p.texto.append(otro)
                // El texto sigue después de algo que se escribe desde la memoria
                case 0x50 where en(1) == 0x01 && en(4) == 0x00:
                    p.texto.append(otro)
                    i += 4
                case 0x50 where (en(1) == 0x09 || en(1) == 0x02) && en(5) == 0x00:
                    p.texto.append(otro)
                    i += 5
                default: p.acabar(&buenos)
                }
            }
            i += 1
        }
        p.acabar(&buenos)
    }

    /// Rubí, Zafiro, Esmeralda, Rojo Fuego y Verde Hoja. 0 si no es una letra
    private static let letrasGBA: [UInt16] = {
        var t = [[UInt16]](repeating: [], count: 256)
        let hiragana = "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんぁぃぅぇぉゃゅょがぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽっ"
        poner(hiragana, desde: 0x01, en: &t)
        poner(String(decoding: hiragana.utf16.map { $0 + 0x60 }, as: UTF16.self), desde: 0x51, en: &t)
        poner("０１２３４５６７８９！？。ー・", desde: 0xA1, en: &t)
        poner("『』「」♂♀円．×／", desde: 0xB1, en: &t)
        poner("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz", desde: 0xBB, en: &t)
        poner(" ", desde: 0x00, en: &t)
        poner("…", desde: 0xB0, en: &t)
        return t.map { $0.first ?? 0 }
    }()

    private static func leerPokemonGBA(_ rom: [UInt8], _ buenos: inout Buenos) {
        let letras = letrasGBA
        let ordenes = LetrasPokemonGBA.ordenes
        var p = Pluma()
        var espacios = 0
        var i = 0
        while i < rom.count {
            let byte = Int(rom[i])
            let siguiente = i + 1 < rom.count ? Int(rom[i + 1]) : 0
            espacios = byte == 0 ? espacios + 1 : 0
            if espacios > 3 {
                p.acabar(&buenos)
            } else if letras[byte] != 0 {
                p.texto.append(letras[byte])
            } else {
                switch byte {
                case 0xFE, 0xFA: p.texto.append(salto)
                case 0xFB where p.sinAcabar: p.texto.append(salto)
                case 0xFC where siguiente < ordenes.count: i += 1 + ordenes[siguiente]
                case 0xFD:
                    p.texto.append(siguiente == 1 ? jugador : (siguiente == 6 ? rival : otro))
                    i += 1
                default: p.acabar(&buenos)
                }
            }
            i += 1
        }
        p.acabar(&buenos)
    }
}
