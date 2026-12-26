import CoreGraphics
import Foundation
import Vision

extension ImagenJuego {
    /// La que ha dibujado el procesador, sin filtros
    init?(_ marco: EmuMarco) {
        let ancho = marco.ancho, alto = marco.alto, paso = marco.paso / 4
        guard ancho > 0, alto > 0, paso >= ancho, marco.pixeles.count >= ((alto - 1) * paso + ancho) * 4 else { return nil }
        self.ancho = ancho
        self.alto = alto
        pixeles = marco.pixeles.withUnsafeBytes { datos in
            var p = [UInt32]()
            p.reserveCapacity(ancho * alto)
            for y in 0..<alto {
                for x in 0..<ancho { p.append(datos.loadUnaligned(fromByteOffset: (y * paso + x) * 4, as: UInt32.self) & 0xFFFFFF) }
            }
            return p
        }
    }

    init?(_ imagen: CGImage) {
        ancho = imagen.width
        alto = imagen.height
        var p = [UInt32](repeating: 0, count: ancho * alto)
        let (w, h) = (ancho, alto)
        let bien = p.withUnsafeMutableBytes { datos -> Bool in
            guard let lienzo = Self.lienzo(datos.baseAddress, w, h) else { return false }
            lienzo.draw(imagen, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard bien else { return nil }
        pixeles = p.map { $0 & 0xFFFFFF }
    }

    private static func lienzo(_ datos: UnsafeMutableRawPointer?, _ ancho: Int, _ alto: Int) -> CGContext? {
        CGContext(data: datos, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: ancho * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
    }

    var imagen: CGImage? {
        var p = pixeles
        let (w, h) = (ancho, alto)
        return p.withUnsafeMutableBytes { Self.lienzo($0.baseAddress, w, h)?.makeImage() }
    }

    /// Las letras de las consolas antiguas tienen muy pocos píxeles: se leen mucho mejor más grandes y con los bordes suaves
    private var paraLeer: CGImage? {
        guard let imagen, ancho <= 420 else { return imagen }
        let (w, h) = (ancho * 3, alto * 3)
        guard let lienzo = Self.lienzo(nil, w, h) else { return imagen }
        lienzo.interpolationQuality = .high
        lienzo.draw(imagen, in: CGRect(x: 0, y: 0, width: w, height: h))
        return lienzo.makeImage()
    }

    /// Los textos que hay en la imagen, con el lector de ese idioma. El del japonés también lee las letras del inglés, pero peor
    func leerTextos(_ idioma: IdiomaJuego) async throws -> [TextoLeido] {
        try await Task.detached(priority: .userInitiated) {
            guard let grande = paraLeer else { return [] }
            let peticion = VNRecognizeTextRequest()
            peticion.recognitionLevel = .accurate
            peticion.recognitionLanguages = idioma == .japones ? ["ja-JP", "en-US"] : ["en-US"]
            peticion.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: grande, options: [:]).perform([peticion])
            let lineas = (peticion.results ?? []).compactMap { hallado -> TextoLeido.Linea? in
                guard let texto = hallado.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces), !texto.isEmpty else { return nil }
                // Vision mide desde abajo
                let c = hallado.boundingBox
                return TextoLeido.Linea(caja: CGRect(x: c.minX, y: 1 - c.maxY, width: c.width, height: c.height), texto: texto)
            }
            return TextoLeido.juntar(idioma == .japones ? TextoLeido.sinLecturas(lineas) : lineas, proporcion: CGFloat(ancho) / CGFloat(max(alto, 1)))
        }.value
    }
}
