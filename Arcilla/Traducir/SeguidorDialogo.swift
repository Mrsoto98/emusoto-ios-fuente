import Foundation

/// Sabe qué texto del juego se está escribiendo en el cuadro donde habla la gente, y qué línea. Lo averigua con las primeras
/// letras, porque los textos van uno detrás de otro, y así la traducción se escribe a la vez que el original
/// (DialogFollower.kt en Android).
final class SeguidorDialogo: @unchecked Sendable {
    struct Hallado {
        let texto: String
        let lineas: [String]
        /// Dónde está cada fila de la pantalla. nil si las líneas del texto no son como las de la pantalla
        let sitios: [LineasTexto.Sitio]?
    }

    enum Resultado {
        case hallado(Hallado)
        /// Varios textos empiezan así: hacen falta más letras
        case esperando
    }

    private let indice: IndiceTextos
    private var texto = -1
    private var linea = 0

    private static let minimoLetras = 4
    private static let bastantesLetras = 8

    init(_ indice: IndiceTextos) { self.indice = indice }

    /// `filas`: las líneas de la pantalla, sin las vacías. `acabado`: ya no se está escribiendo más. nil si no es un texto del juego
    func seguir(_ filas: [String], acabado: Bool) -> Resultado? {
        let pantalla = filas.joined(separator: " ")
        let letras = IndiceTextos.letras(pantalla)
        guard !letras.isEmpty else { return nil }
        let corto = letras.count < Self.bastantesLetras
        // Primero, lo que está exactamente igual. Los nombres hacen distintos a los demás
        if let h = continuar(filas, corto, 0) { return .hallado(h) }
        let siguiente = texto + 1
        if letras.count >= 2, siguiente > 0, siguiente < indice.textos.count, let h = en(siguiente, filas, 0), h.sitios?.first?.linea == 0 {
            return .hallado(guardar(siguiente, h))
        }
        let parecidos = indice.empiezanPor(letras)
        if letras.count >= Self.minimoLetras, parecidos.count == 1, let h = en(parecidos[0], filas, 0) { return .hallado(guardar(parecidos[0], h)) }
        if parecidos.isEmpty, let h = continuar(filas, corto, 0.15) { return .hallado(h) }
        // Todavía no se sabe si seguirá de otra manera
        if parecidos.count > 1, !acabado { return .esperando }
        if let b = indice.buscar(pantalla, minimo: 0.6, acabado: acabado) {
            let h = en(b.sitio, filas, 0.25) ?? Hallado(texto: b.texto, lineas: indice.lineas(b.sitio), sitios: nil)
            return .hallado(guardar(b.sitio, h))
        }
        return !parecidos.isEmpty && !acabado ? .esperando : nil
    }

    private func continuar(_ filas: [String], _ corto: Bool, _ maximo: Float) -> Hallado? {
        guard texto >= 0, let h = en(texto, filas, maximo), let ultima = h.sitios?.last?.linea else { return nil }
        // Con pocas letras podría ser cualquier otro texto, si no es lo que tocaba
        return !corto || ultima == linea || ultima == linea + 1 ? guardar(texto, h) : nil
    }

    private func en(_ sitio: Int, _ filas: [String], _ maximo: Float) -> Hallado? {
        let lineas = indice.lineas(sitio)
        let cerca = sitio == texto ? max(linea - filas.count + 1, 0) : 0
        return LineasTexto.localizar(lineas, filas, cerca: cerca, maximo: maximo).map { Hallado(texto: indice.textos[sitio], lineas: lineas, sitios: $0.sitios) }
    }

    private func guardar(_ sitio: Int, _ h: Hallado) -> Hallado {
        texto = sitio
        linea = h.sitios?.last?.linea ?? 0
        return h
    }
}
