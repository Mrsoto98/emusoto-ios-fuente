import Foundation

/// Los juegos enseñan sus textos poco a poco: se escribe una línea, luego otra, y un botón trae las siguientes. Los textos se
/// traducen enteros, para que tengan sentido, y aquí cada traducción se corta en las mismas líneas que el original
/// (TextLines.kt en Android).
enum LineasTexto {
    struct Sitio: Equatable {
        let linea: Int
        /// Cuánto de la línea está escrito, de 0 a 1
        let avance: Float
    }

    struct Localizado {
        let sitios: [Sitio]
        let fallos: Float
    }

    /// Algo que no está como en el juego: una letra mal leída, y una de un nombre, que no se puede saber
    private static let mal = 10
    private static let letraDeNombre = 2
    /// Lo que ocupa un nombre, más o menos
    private static let largoDeNombre = 6
    /// Los artículos y las preposiciones quedan mal al final de una línea
    private static let palabrita = 3
    private static let abreviadas: Set<String> = ["Sr.", "Sra.", "Srta.", "Prof.", "Dr.", "Dra.", "St.", "Mr.", "Mrs.", "Ms.", "Mt.",
                                                  "MR.", "MRS.", "DR.", "PROF.", "MT.", "ST."]

    /// Dónde están las líneas de la pantalla entre las de un texto.
    /// `filas`: las de la pantalla; la última puede estar a medio escribir. `cerca`: la línea que se estaba enseñando, para elegir
    /// si hay varias iguales. `maximo`: parte de las letras que pueden estar mal
    static func localizar(_ lineas: [String], _ filas: [String], cerca: Int = 0, maximo: Float = 0.25) -> Localizado? {
        let escritas = filas.map(letrasYNombres)
        let largo = escritas.reduce(0) { $0 + $1.count }
        guard largo > 0, lineas.count >= filas.count else { return nil }
        let letras = lineas.map(letrasYNombres)
        let salidas = (0...(lineas.count - filas.count)).sorted { (abs($0 - cerca), $0) < (abs($1 - cerca), $1) }
        var mejor: Localizado?
        for primera in salidas {
            var coste = 0
            var sitios: [Sitio] = []
            for (i, escrita) in escritas.enumerated() {
                let linea = letras[primera + i]
                let ultima = i == escritas.count - 1
                let hallado = alinear(linea, escrita, inicioLibre: false, finalLibre: ultima)
                coste += hallado.coste
                let total = medida(linea[...])
                let avance: Float = !ultima || total == 0 ? 1 : Float(medida(linea[..<hallado.fin])) / Float(total)
                sitios.append(Sitio(linea: primera + i, avance: avance))
            }
            let fallos = Float(coste) / Float(mal * largo)
            if fallos <= maximo, mejor.map({ fallos < $0.fallos }) ?? true { mejor = Localizado(sitios: sitios, fallos: fallos) }
        }
        return mejor
    }

    /// La parte de la traducción que dice lo que hay en la pantalla, para los textos cuyas líneas no se conocen
    static func parte(_ texto: String, _ pantalla: String, _ traduccion: String) -> String {
        let escrito = letrasYNombres(pantalla)
        guard !escrito.isEmpty else { return traduccion }
        let hallado = alinear(letrasYNombres(texto), escrito, inicioLibre: true, finalLibre: true)
        guard hallado.coste <= mal * escrito.count / 2 else { return traduccion }
        let letras = Array(texto)
        var cuenta = 0
        let finales = letras.map { c -> Int in
            cuenta += letrasYNombres(String(c)).count
            return cuenta
        }
        let desde = hallado.inicio == 0 ? 0 : (finales.firstIndex { $0 >= hallado.inicio } ?? -1) + 1
        // Con los puntos y las marcas que van detrás de la última letra
        let hasta = max(desde, finales.firstIndex { $0 > hallado.fin } ?? letras.count)
        let trozo = cortar([String(letras[..<desde]), String(letras[desde..<hasta]), String(letras[hasta...])], traduccion)[1]
        return trozo.isEmpty ? traduccion : trozo
    }

    /// Corta la traducción en tantos trozos como líneas hay, cada uno con más o menos lo que dice su línea
    static func cortar(_ lineas: [String], _ traduccion: String) -> [String] {
        let palabras = traduccion.split(separator: " ").map(String.init)
        let original = lineas.map(palabrasDe)
        var finales = [0]
        for p in palabras { finales.append(finales[finales.count - 1] + p.count + 1) }
        var marcas = frases(original.flatMap { $0 })
        var marcasTraducidas = frases(palabras)
        // Las frases son casi siempre las mismas. Si no, solo lo es el final de todo el texto
        if marcas.count != marcasTraducidas.count {
            marcas = [0, marcas[marcas.count - 1]]
            marcasTraducidas = [0, marcasTraducidas[marcasTraducidas.count - 1]]
        }
        var desde = 0
        var largo = 0
        var trozos: [String] = []
        for (i, linea) in original.enumerated() {
            largo += linea.reduce(0) { $0 + $1.count + 1 }
            let frase = (1..<marcas.count).first { largo <= marcas[$0] } ?? marcas.count - 1
            let inicio = marcas[frase - 1]
            let tramo = marcas[frase] - inicio
            let dentro: Float = tramo == 0 ? 1 : Float(largo - inicio) / Float(tramo)
            let tramoTraducido = Float(marcasTraducidas[frase] - marcasTraducidas[frase - 1])
            let meta: Float = Float(marcasTraducidas[frase - 1]) + dentro * tramoTraducido
            var hasta = desde
            if i == original.count - 1 {
                hasta = palabras.count
            } else if !linea.isEmpty {
                var menor = Float.infinity
                for fin in desde...palabras.count {
                    let coste: Float = abs(Float(finales[fin]) - meta) + gusto(palabras, desde, fin)
                    if coste < menor { (menor, hasta) = (coste, fin) }
                }
            }
            trozos.append(palabras[desde..<hasta].joined(separator: " "))
            desde = hasta
        }
        return trozos
    }

    /// Lo mal que queda acabar ahí una línea
    private static func gusto(_ palabras: [String], _ desde: Int, _ fin: Int) -> Float {
        if fin == desde || fin == palabras.count { return 6 }
        let palabra = palabras[fin - 1]
        if let c = palabra.last, !c.isLetter, !c.isNumber { return -5 }
        return palabra.count <= palabrita ? 4 : 0
    }

    /// En japonés no hay espacios detrás de los puntos, y puede que en ninguna parte
    private static func palabrasDe(_ linea: String) -> [String] {
        linea.split { $0 == " " || $0 == "\u{3000}" }.flatMap { Japones.esta(en: String($0)) ? Japones.frases(String($0)) : [String($0)] }
    }

    /// Dónde empieza cada frase, y el final de la última
    private static func frases(_ palabras: [String]) -> [Int] {
        var marcas = [0]
        var largo = 0
        for (i, p) in palabras.enumerated() {
            largo += p.count + 1
            let acaba = p.last { $0 != "」" && $0 != "』" }.map { ".!?…。！？".contains($0) } ?? false
            if i == palabras.count - 1 || (acaba && !abreviadas.contains(p)) { marcas.append(largo) }
        }
        return marcas.count == 1 ? [0, 0] : marcas
    }

    // MARK: Letras

    /// Las letras, de la a a la z, y los huecos de los nombres, que son el 0
    private static func letrasYNombres(_ texto: String) -> [UInt16] {
        guard texto.contains(where: TextosJuego.esHueco) else { return IndiceTextos.letras(texto) }
        return texto.flatMap { TextosJuego.esHueco($0) ? [0] : IndiceTextos.letras(String($0)) }
    }

    private static func medida(_ letras: ArraySlice<UInt16>) -> Int { letras.reduce(0) { $0 + ($1 == 0 ? largoDeNombre : 1) } }

    private struct Alineado {
        let coste: Int
        let inicio: Int
        let fin: Int
    }

    /// Cómo convertir `texto` en `escrito` con los menos cambios. Los sitios son los del trozo de `texto` que se usa
    private static func alinear(_ texto: [UInt16], _ escrito: [UInt16], inicioLibre: Bool, finalLibre: Bool) -> Alineado {
        let n = escrito.count
        var costes = (0...n).map { $0 * mal }
        var inicios = [Int](repeating: 0, count: n + 1)
        var mejor = Alineado(coste: costes[n], inicio: 0, fin: 0)
        for (i, letra) in texto.enumerated() {
            let nombre = letra == 0
            var nuevos = [Int](repeating: 0, count: n + 1)
            var nuevosInicios = nuevos
            nuevos[0] = inicioLibre ? 0 : (i + 1) * mal
            nuevosInicios[0] = inicioLibre ? i + 1 : 0
            for j in 1..<(n + 1) {
                let cambio = nombre ? letraDeNombre : (letra == escrito[j - 1] ? 0 : mal)
                let igual = costes[j - 1] + cambio
                let falta = costes[j] + mal
                let sobra = nuevos[j - 1] + (nombre ? letraDeNombre : mal)
                let menor = min(igual, falta, sobra)
                nuevos[j] = menor
                nuevosInicios[j] = menor == igual ? inicios[j - 1] : (menor == sobra ? nuevosInicios[j - 1] : inicios[j])
            }
            costes = nuevos
            inicios = nuevosInicios
            if costes[n] < mejor.coste { mejor = Alineado(coste: costes[n], inicio: inicios[n], fin: i + 1) }
        }
        return finalLibre ? mejor : Alineado(coste: costes[n], inicio: inicios[n], fin: texto.count)
    }
}
