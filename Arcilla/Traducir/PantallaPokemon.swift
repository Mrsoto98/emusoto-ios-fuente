import Foundation

/// Lee las letras de la pantalla en la memoria de los Pokémon de Game Boy, donde cada casilla de la pantalla tiene el número
/// de su letra. Así no hay nada que leer mal, al revés que en una imagen (PokemonScreen.kt en Android).
struct PantallaPokemon {
    struct Casillas: Equatable {
        let izquierda, arriba, derecha, abajo: Int
    }

    struct Bloque {
        let area: Casillas
        let filas: Int
        let texto: String
        /// El cuadro de abajo, donde habla la gente
        let esDialogo: Bool
        /// Las líneas de ese cuadro que no están vacías, con la fila de la pantalla de cada una
        var lineas: [(fila: Int, texto: String)] = []
        /// Si hay dentro del cuadro una flecha que pide un botón
        var flecha = false
    }

    private static let ancho = 20
    private static let alto = 18
    private static let techoDialogo = 12
    private static let espacio = 0x7F
    private static let flecha: UInt8 = 0xEE
    /// «é», «'s», «'t»… en los primeros juegos, y libres para el marco en los de la segunda generación
    private static let letrasOMarco = 0xBA...0xBF
    /// Dónde está la pantalla en la mayoría de los juegos
    private static let sitios = [0x4A0, 0x3A0]

    /// Dónde están las casillas. No se mueven mientras se juega, pero no están en el mismo sitio en todos los juegos.
    private var inicio: Int?
    var encontrada: Bool { inicio != nil }
    /// Las casillas con las que este juego dibuja los marcos. Algunos usan las que son letras en otros.
    private var marco = Set<Int>()

    /// nil si todavía no se sabe dónde está la pantalla
    mutating func leer(_ m: [UInt8]) -> [Bloque]? {
        if inicio == nil, let hallada = buscar(m) {
            inicio = hallada
            marco = casillasDelMarco(m, hallada + Self.techoDialogo * Self.ancho)
        }
        guard let inicio, inicio + Self.ancho * Self.alto <= m.count else { return nil }
        func casilla(_ x: Int, _ y: Int) -> Int { Int(m[inicio + y * Self.ancho + x]) }

        var bloques: [Bloque] = []
        let hayDialogo = esDialogo(m, inicio + Self.techoDialogo * Self.ancho)
        if hayDialogo {
            var lineas: [(fila: Int, texto: String)] = []
            for y in Self.techoDialogo + 1...Self.alto - 2 {
                let linea = TextosJuego.unirPalabras((1...Self.ancho - 2).map { letra(casilla($0, y)) ?? " " }.joined())
                if !linea.isEmpty { lineas.append((y, linea)) }
            }
            // También cuando está vacío, porque está a punto de escribirse algo ahí
            bloques.append(Bloque(area: Casillas(izquierda: 1, arriba: Self.techoDialogo + 1, derecha: Self.ancho - 1, abajo: Self.alto - 1), filas: 2,
                                  texto: TextosJuego.unirPalabras(lineas.map(\.texto).joined(separator: " ")), esDialogo: true, lineas: lineas,
                                  flecha: casilla(Self.ancho - 2, Self.alto - 2) == Int(Self.flecha)))
        }

        struct Pieza { let x, y, sitio: Int; let texto: String }
        var piezas: [Pieza] = []
        for y in 0..<(hayDialogo ? Self.techoDialogo : Self.alto) {
            var x = 0
            while x < Self.ancho {
                guard let l = letra(casilla(x, y)), !l.allSatisfy(\.isWhitespace) else {
                    x += 1
                    continue
                }
                var fin = x
                while fin < Self.ancho, letra(casilla(fin, y)) != nil,
                      !(casilla(fin, y) == Self.espacio && (fin + 1 >= Self.ancho || casilla(fin + 1, y) == Self.espacio)) { fin += 1 }
                var sitio = fin
                while sitio < Self.ancho, casilla(sitio, y) == Self.espacio { sitio += 1 }
                let texto = (x..<max(fin, x)).map { letra(casilla($0, y)) ?? "" }.joined().trimmingCharacters(in: .whitespaces)
                piezas.append(Pieza(x: x, y: y, sitio: sitio, texto: texto))
                x = max(fin, x + 1)
            }
        }
        // Las líneas que van una debajo de otra son un solo texto
        var usadas = Set<Int>()
        for i in piezas.indices where usadas.insert(i).inserted {
            var lineas = [piezas[i]]
            while let k = piezas.indices.first(where: { !usadas.contains($0) && piezas[$0].x == piezas[i].x && (1...2).contains(piezas[$0].y - lineas.last!.y) }) {
                usadas.insert(k)
                lineas.append(piezas[k])
            }
            for l in lineas {
                bloques.append(Bloque(area: Casillas(izquierda: l.x, arriba: l.y, derecha: l.sitio, abajo: l.y + 1), filas: 1, texto: l.texto, esDialogo: false))
            }
            if lineas.count > 1 {
                bloques.append(Bloque(area: Casillas(izquierda: lineas[0].x, arriba: lineas[0].y, derecha: lineas.map(\.sitio).max()!, abajo: lineas.last!.y + 1),
                                      filas: lineas.count, texto: lineas.map(\.texto).joined(separator: " "), esDialogo: false))
            }
        }
        return bloques
    }

    private func letra(_ casilla: Int) -> String? { marco.contains(casilla) ? nil : LetrasPokemonGB.letra(casilla) }

    private func casillasDelMarco(_ m: [UInt8], _ arriba: Int) -> Set<Int> {
        let a = Self.ancho
        let abajo = arriba + 5 * a
        return Set([arriba, arriba + 1, arriba + a - 1, arriba + a, arriba + 2 * a - 1, abajo, abajo + 1, abajo + a - 1].map { Int(m[$0]) })
    }

    /// El cuadro donde habla la gente está siempre en el mismo sitio, así que dice dónde está la pantalla
    private func buscar(_ m: [UInt8]) -> Int? {
        let primero = Self.techoDialogo * Self.ancho
        let ultimo = m.count - 6 * Self.ancho
        guard ultimo >= primero else { return nil }
        if let s = Self.sitios.first(where: { $0 + primero <= ultimo && esDialogo(m, $0 + primero) }) { return s }
        return (primero...ultimo).first { esDialogo(m, $0) && letras(m, $0) >= 4 }.map { $0 - primero }
    }

    private func letras(_ m: [UInt8], _ arriba: Int) -> Int {
        (1...4).reduce(0) { suma, y in
            suma + (1...Self.ancho - 2).filter { x in letra(Int(m[arriba + y * Self.ancho + x]))?.contains(where: \.isLetter) == true }.count
        }
    }

    /// Cada juego puede dibujar el marco con sus casillas: lo que tienen en común es que los lados repiten siempre la misma
    private func esDialogo(_ m: [UInt8], _ arriba: Int) -> Bool {
        let a = Self.ancho
        let linea = m[arriba + 1]
        let esquina = m[arriba]
        if linea == esquina || esTexto(linea) || esTexto(esquina) { return false }
        for x in 2...(a - 2) where m[arriba + x] != linea { return false }
        // La flecha que pide un botón puede estar en la línea de abajo
        let abajo = arriba + 5 * a
        let lineaAbajo = m[abajo + 1]
        if esTexto(lineaAbajo) { return false }
        for x in 2...(a - 3) where m[abajo + x] != lineaAbajo { return false }
        let izquierda = m[arriba + a]
        let derecha = m[arriba + 2 * a - 1]
        if esTexto(izquierda) || esTexto(derecha) || izquierda == linea { return false }
        return (1...4).allSatisfy { y in
            let fila = arriba + y * a
            return m[fila] == izquierda && m[fila + a - 1] == derecha
                && (1...a - 2).allSatisfy { letra(Int(m[fila + $0])) != nil || m[fila + $0] == Self.flecha }
        }
    }

    /// Una letra o un espacio, que nunca están en un marco
    private func esTexto(_ casilla: UInt8) -> Bool {
        let c = Int(casilla)
        if c == Self.espacio { return true }
        return !Self.letrasOMarco.contains(c) && letra(c)?.contains { $0.isLetter || $0.isNumber } == true
    }
}
