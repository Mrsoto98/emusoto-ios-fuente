import CoreGraphics
import Foundation

/// La imagen del juego como números, para mirar sus colores y leer sus letras.
struct ImagenJuego: @unchecked Sendable {
    let ancho: Int
    let alto: Int
    /// 0xRRGGBB
    let pixeles: [UInt32]

    func color(_ x: Int, _ y: Int) -> UInt32 { pixeles[y * ancho + x] & 0xFFFFFF }

    /// Un trozo, de 0 a 1
    func recorte(_ trozo: CGRect) -> ImagenJuego? {
        guard ancho > 0, alto > 0 else { return nil }
        func entre(_ v: CGFloat, _ a: Int, _ b: Int) -> Int { min(max(Int(v.rounded()), a), b) }
        let x0 = entre(trozo.minX * CGFloat(ancho), 0, ancho), x1 = entre(trozo.maxX * CGFloat(ancho), x0, ancho)
        let y0 = entre(trozo.minY * CGFloat(alto), 0, alto), y1 = entre(trozo.maxY * CGFloat(alto), y0, alto)
        guard x1 > x0, y1 > y0 else { return nil }
        if x1 - x0 == ancho, y1 - y0 == alto { return self }
        var p: [UInt32] = []
        p.reserveCapacity((x1 - x0) * (y1 - y0))
        for y in y0..<y1 { p += pixeles[(y * ancho + x0)..<(y * ancho + x1)] }
        return ImagenJuego(ancho: x1 - x0, alto: y1 - y0, pixeles: p)
    }
}

/// Una traducción que tapa el texto original, con los colores que usa el juego en ese sitio (Caption.kt en Android).
struct Rotulo: Equatable, Sendable {
    /// Una línea de una traducción que va línea a línea, como la escribe el juego
    struct Linea: Equatable, Sendable {
        /// Dónde va, de 0 a 1 de la imagen
        let arriba: CGFloat
        let abajo: CGFloat
        let texto: String
        /// Cuánto está escrito
        var avance: Float = 1

        var escrito: String { String(texto.prefix(Int((Float(texto.count) * avance).rounded(.up)))) }
    }

    struct Colores: Equatable, Sendable {
        let fondo: UInt32
        let tinta: UInt32

        /// Con pocas letras se ven de otro color, y no tiene que cambiar mientras se escriben
        func oCasiIgual(_ viejos: Colores?) -> Colores {
            guard let viejos, abs(Rotulo.luz(viejos.fondo) - Rotulo.luz(fondo)) < 24 else { return self }
            return viejos
        }
    }

    /// Dónde va en la imagen del juego, de 0 a 1
    var caja: CGRect
    /// Cuántas líneas tenía el original
    var filas: Int
    var texto: String
    var fondo: UInt32
    var tinta: UInt32
    /// Si va línea a línea, `texto` es la línea más larga que va a salir, para que todas tengan el mismo tamaño
    var lineas: [Linea]?
    /// El juego pide un botón en la esquina
    var flecha = false

    private static let mismoSitio: CGFloat = 0.06

    /// En una caja que ya mide lo que tiene que medir
    init(caja: CGRect, colores: Colores, filas: Int, texto: String, lineas: [Linea]? = nil, flecha: Bool = false) {
        self.caja = caja
        self.filas = max(filas, 1)
        self.texto = texto
        self.lineas = lineas
        self.flecha = flecha
        (fondo, tinta) = (colores.fondo, colores.tinta)
    }

    /// `corto`: el original dice lo mismo con la mitad de las letras, como el japonés
    init(_ imagen: ImagenJuego, caja: CGRect, filas: Int, texto: String, corto: Bool = false) {
        // La que se encuentra mirando la imagen queda muy justa, y se verían alrededor los bordes de las letras
        let margen = caja.height / CGFloat(max(filas, 1)) * 0.18
        self.init(caja: caja.insetBy(dx: -margen, dy: -margen), colores: Self.colores(imagen, caja), filas: filas, texto: texto)
        if corto { ensanchar(imagen) }
    }

    /// Lo mismo, pero línea a línea. El original puede llevar solo sus primeras letras, así que ocupa todo el hueco de su derecha
    init(_ imagen: ImagenJuego, caja: CGRect, masLarga: String, lineas: [Linea]) {
        self.init(imagen, caja: caja, filas: lineas.count, texto: masLarga)
        self.lineas = lineas
        ensancharDerecha(imagen)
    }

    /// Ocupa el hueco de su derecha, y si tiene varias líneas, también el de debajo
    private mutating func ensanchar(_ imagen: ImagenJuego) {
        guard imagen.ancho > 0, imagen.alto > 0 else { return }
        ensancharDerecha(imagen)
        guard filas > 1 else { return }
        let fila = caja.height / CGFloat(filas)
        let izquierda = min(max(Int(caja.minX * CGFloat(imagen.ancho)), 0), imagen.ancho - 1)
        let derecha = min(max(Int(caja.maxX * CGFloat(imagen.ancho)), izquierda + 1), imagen.ancho)
        let limite = min(Int((caja.maxY + fila * 2) * CGFloat(imagen.alto)), imagen.alto)
        var y = min(max(Int(caja.maxY * CGFloat(imagen.alto)), 0), imagen.alto)
        while y < limite, (izquierda..<derecha).allSatisfy({ vacio(imagen, $0, y) }) { y += 1 }
        let abajo = CGFloat(y) / CGFloat(imagen.alto) - fila * 0.2
        caja.size.height = max(caja.height, abajo - caja.minY)
        filas = max(filas, Int((caja.height / fila).rounded()))
    }

    private mutating func ensancharDerecha(_ imagen: ImagenJuego) {
        guard imagen.ancho > 0, imagen.alto > 0 else { return }
        let arriba = min(max(Int(caja.minY * CGFloat(imagen.alto)), 0), imagen.alto - 1)
        let abajo = min(max(Int(caja.maxY * CGFloat(imagen.alto)), arriba + 1), imagen.alto)
        var x = min(max(Int(caja.maxX * CGFloat(imagen.ancho)), 0), imagen.ancho)
        while x < imagen.ancho, (arriba..<abajo).allSatisfy({ vacio(imagen, x, $0) }) { x += 1 }
        // Sin llegar al borde mismo
        let derecha = CGFloat(x) / CGFloat(imagen.ancho) - 0.02
        caja.size.width = max(caja.width, derecha - caja.minX)
    }

    private func vacio(_ imagen: ImagenJuego, _ x: Int, _ y: Int) -> Bool { abs(Self.luz(imagen.color(x, y)) - Self.luz(fondo)) < 24 }

    func parecido(a otro: Rotulo) -> Bool {
        texto == otro.texto && lineas?.map(\.escrito) == otro.lineas?.map(\.escrito) && fondo == otro.fondo && filas == otro.filas
            && abs(caja.minX - otro.caja.minX) < Self.mismoSitio && abs(caja.minY - otro.caja.minY) < Self.mismoSitio
            && abs(caja.maxX - otro.caja.maxX) < Self.mismoSitio && abs(caja.maxY - otro.caja.maxY) < Self.mismoSitio
    }

    /// El color más corriente es el de detrás, y el más distinto de los otros corrientes, el de las letras
    static func colores(_ imagen: ImagenJuego, _ caja: CGRect) -> Colores {
        guard imagen.ancho > 0, imagen.alto > 0 else { return Colores(fondo: 0, tinta: 0xFFFFFF) }
        func entre(_ v: CGFloat, _ a: Int, _ b: Int) -> Int { min(max(Int(v), a), b) }
        let x0 = entre(caja.minX * CGFloat(imagen.ancho), 0, imagen.ancho - 1)
        let y0 = entre(caja.minY * CGFloat(imagen.alto), 0, imagen.alto - 1)
        let x1 = entre(caja.maxX * CGFloat(imagen.ancho), x0 + 1, imagen.ancho)
        let y1 = entre(caja.maxY * CGFloat(imagen.alto), y0 + 1, imagen.alto)
        let paso = max(1, (x1 - x0) / 160)
        var veces: [UInt32: Int] = [:]
        var muestras: [UInt32: UInt32] = [:]
        var total = 0
        for y in stride(from: y0, to: y1, by: paso) {
            for x in stride(from: x0, to: x1, by: paso) {
                let c = imagen.color(x, y)
                let clave = c & 0xF0F0F0
                veces[clave, default: 0] += 1
                if muestras[clave] == nil { muestras[clave] = c }
                total += 1
            }
        }
        guard let comun = veces.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key, let fondo = muestras[comun] else { return Colores(fondo: 0, tinta: 0xFFFFFF) }
        let tinta = veces.filter { $0.value > total / 50 }.compactMap { muestras[$0.key] }
            .max { (abs(luz($0) - luz(fondo)), $0) < (abs(luz($1) - luz(fondo)), $1) } ?? fondo
        if abs(luz(tinta) - luz(fondo)) > 90 { return Colores(fondo: fondo, tinta: tinta) }
        return Colores(fondo: fondo, tinta: luz(fondo) > 128 ? 0 : 0xFFFFFF)
    }

    fileprivate static func luz(_ c: UInt32) -> Int {
        (Int(c >> 16 & 0xFF) * 299 + Int(c >> 8 & 0xFF) * 587 + Int(c & 0xFF) * 114) / 1000
    }
}

/// Un texto encontrado en una imagen. Las cajas van de 0 a 1, desde arriba a la izquierda.
struct TextoLeido: Sendable {
    struct Linea: Sendable {
        let caja: CGRect
        let texto: String
    }

    let lineas: [Linea]
    var caja: CGRect { lineas.dropFirst().reduce(lineas[0].caja) { $0.union($1.caja) } }
    var texto: String { lineas.map(\.texto).joined(separator: " ") }

    /// Algunos juegos dicen cómo se lee cada kanji con letras diminutas encima. Repiten lo que dicen las grandes
    static func sinLecturas(_ lineas: [Linea]) -> [Linea] {
        func hayKanji(_ t: String) -> Bool { t.utf16.contains(where: Japones.esKanji) }
        return lineas.filter { l in
            if hayKanji(l.texto) { return true }
            let c = l.caja
            return !lineas.contains { otra in
                let g = otra.caja
                let hueco = g.minY - c.maxY
                return hayKanji(otra.texto) && c.height < g.height * 0.65 && hueco > -c.height / 2 && hueco < c.height && c.minX < g.maxX && c.maxX > g.minX
            }
        }
    }

    /// Las líneas de un mismo párrafo van juntas, porque solo así tienen sentido.
    /// `proporcion`: ancho entre alto de la imagen, para comparar medidas de los dos lados
    static func juntar(_ lineas: [Linea], proporcion: CGFloat) -> [TextoLeido] {
        var parrafos: [[Linea]] = []
        for linea in lineas.sorted(by: { $0.caja.minY < $1.caja.minY }) {
            let c = linea.caja
            let sitio = parrafos.lastIndex { otro in
                let u = otro[otro.count - 1].caja
                let alto = max(u.height, c.height)
                return c.minY - u.maxY < alto * 1.3 && c.minY > u.midY && min(u.height, c.height) > alto * 0.55
                    && min(u.maxX, c.maxX) - max(u.minX, c.minX) > min(u.width, c.width) * 0.5
                    && abs(u.minX - c.minX) * proporcion < alto * 3
            }
            if let sitio { parrafos[sitio].append(linea) } else { parrafos.append([linea]) }
        }
        // Las letras sueltas y los números no merece la pena traducirlos
        return parrafos.map(TextoLeido.init).filter { $0.texto.filter(\.isLetter).count >= 2 }
    }
}
