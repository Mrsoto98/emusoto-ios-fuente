import Foundation

/// Encuentra qué texto del juego es el que está en la pantalla, aunque solo haya un trozo o alguna letra se haya leído mal
/// (ScriptIndex.kt en Android).
final class IndiceTextos: @unchecked Sendable {
    struct Hallazgo {
        /// Cuál de los textos es
        let sitio: Int
        let texto: String
    }

    let textos: [String]
    private let escritos: [String]
    private let limpios: [[UInt8]]
    private let ordenados: [Int]
    private var sitios: [Int: [Int32]] = [:]
    private var exactos: [[UInt8]: Int] = [:]
    private var palabras = Set<[UInt8]>()

    private static let minimoLetras = 8

    /// `escritos`: los mismos textos, con los saltos de línea del juego
    init(_ textos: [String], escritos: [String]? = nil) {
        self.textos = textos
        self.escritos = escritos ?? textos
        let limpios = textos.map(Self.letras)
        self.limpios = limpios
        ordenados = limpios.indices.sorted { limpios[$0].lexicographicallyPrecedes(limpios[$1]) }
        for (i, l) in limpios.enumerated() {
            if exactos[l] == nil { exactos[l] = i }
            for codigo in Self.trios(l) { sitios[codigo, default: []].append(Int32(i)) }
        }
        for t in textos { palabras.formUnion(Self.palabras(t)) }
    }

    /// `minimo`: parte del texto de la pantalla que tiene que estar en el del juego.
    /// `acabado`: ya no se está escribiendo más. Si no, no se elige entre textos que empiezan igual.
    func buscar(_ pantalla: String, minimo: Float, acabado: Bool) -> Hallazgo? {
        let buscado = Self.letras(pantalla)
        if acabado, let i = exactos[buscado] { return Hallazgo(sitio: i, texto: textos[i]) }
        guard buscado.count >= Self.minimoLetras else { return nil }
        let codigos = Self.trios(buscado)
        var veces = [Int32](repeating: 0, count: textos.count)
        for codigo in codigos {
            for i in sitios[codigo] ?? [] { veces[Int(i)] += 1 }
        }
        guard let mas = veces.max(), mas > 0 else { return nil }
        let parecido = Float(mas) / Float(codigos.count)
        guard parecido >= minimo else { return nil }
        let candidatos = veces.indices.filter { veces[$0] == mas }
        if candidatos.count > 1, !acabado { return nil }
        guard let elegido = candidatos.min(by: { limpios[$0].count < limpios[$1].count }) else { return nil }
        return Hallazgo(sitio: elegido, texto: textos[elegido])
    }

    /// Las líneas en las que el juego escribe un texto
    func lineas(_ sitio: Int) -> [String] {
        escritos[sitio].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Qué textos empiezan por estas letras: uno, o dos si hay varios. Los que solo cambian en los puntos y las marcas cuentan como uno
    func empiezanPor(_ letras: [UInt8]) -> [Int] {
        var a = 0
        var b = ordenados.count
        while a < b {
            let medio = (a + b) / 2
            if limpios[ordenados[medio]].lexicographicallyPrecedes(letras) { a = medio + 1 } else { b = medio }
        }
        var hallados: [Int] = []
        while a < ordenados.count, hallados.count < 2, limpios[ordenados[a]].starts(with: letras) {
            let sitio = ordenados[a]
            if hallados.last.map({ limpios[$0] != limpios[sitio] }) ?? true { hallados.append(sitio) }
            a += 1
        }
        return hallados
    }

    /// Si está hecho de palabras que el juego usa. Si no, se ha leído mal y su traducción no tendría sentido.
    func bienLeido(_ pantalla: String) -> Bool {
        let leidas = Self.palabras(pantalla)
        return !leidas.isEmpty && Float(leidas.filter(palabras.contains).count) >= Float(leidas.count) * 0.8
    }

    private static func palabras(_ texto: String) -> [[UInt8]] {
        texto.split { $0 == " " || $0 == "-" || $0 == "…" }.map { letras(String($0)) }.filter { $0.count > 1 }
    }

    /// Solo las letras, de la a a la z, sin tildes
    static func letras(_ texto: String) -> [UInt8] {
        texto.decomposedStringWithCanonicalMapping.utf8.compactMap { c in
            switch c {
            case 97...122: c
            case 65...90: c + 32
            default: nil
            }
        }
    }

    private static func trios(_ l: [UInt8]) -> Set<Int> {
        guard l.count > 2 else { return [] }
        var codigos = Set<Int>()
        for i in 0...(l.count - 3) { codigos.insert(((Int(l[i]) - 97) * 26 + Int(l[i + 1]) - 97) * 26 + Int(l[i + 2]) - 97) }
        return codigos
    }
}
