import CoreImage
import UIKit

/// Carga el arte de la app (webp dentro de las carpetas de Resources) y lo tiñe como en Android (ConsoleArtwork.kt).
enum Arte {
    private static let cache = NSCache<NSString, UIImage>()
    /// Sin gestión de color: así la matriz trabaja en sRGB, igual que el ColorMatrix de Android.
    private static let contexto = CIContext(options: [.workingColorSpace: NSNull()])
    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    static func imagen(_ nombre: String, carpeta: String = "Estilos") -> UIImage? {
        // La clave de un dibujo de carcasa dice también cómo se estira
        let suyo = DibujoCarcasa.archivo(nombre)
        let clave = "\(carpeta)/\(Carcasas.seEstira(carpeta) ? nombre : suyo)" as NSString
        if let hecha = cache.object(forKey: clave) { return hecha }
        guard let archivo = url(suyo, carpeta: carpeta),
              let original = UIImage(contentsOfFile: archivo.path) else { return nil }
        let imagen = Carcasas.estirar(original, nombre, carpeta: carpeta)
        cache.setObject(imagen, forKey: clave)
        return imagen
    }

    /// Las carcasas pueden estar descargadas, fuera de la app.
    static func url(_ nombre: String, carpeta: String) -> URL? {
        carpeta.hasPrefix("Carcasas") ? DescargasCarcasas.dibujo(nombre, carpeta: carpeta)
            : Bundle.main.url(forResource: nombre, withExtension: "webp", subdirectory: carpeta)
    }

    /// Convierte una pieza de color crema en una del color dado, manteniendo luces y sombras.
    static func tenida(_ nombre: String, color: UInt32) -> UIImage? {
        let clave = "tinte/\(nombre)/\(color)" as NSString
        if let hecha = cache.object(forKey: clave) { return hecha }
        guard let original = imagen(nombre), let cg = original.cgImage,
              let filtro = CIFilter(name: "CIColorMatrix") else { return nil }
        let entrada = CIImage(cgImage: cg)
        // Compensa que el crema no es blanco puro (CREAM_GAIN en Android)
        let ganancia: CGFloat = 1.14
        func fila(_ desplazamiento: UInt32) -> CIVector {
            let canal = CGFloat((color >> desplazamiento) & 0xFF) / 255 * ganancia
            return CIVector(x: canal * 0.30, y: canal * 0.59, z: canal * 0.11, w: 0)
        }
        filtro.setValue(entrada, forKey: kCIInputImageKey)
        filtro.setValue(fila(16), forKey: "inputRVector")
        filtro.setValue(fila(8), forKey: "inputGVector")
        filtro.setValue(fila(0), forKey: "inputBVector")
        filtro.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        filtro.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBiasVector")
        guard let salida = filtro.outputImage,
              let hecha = contexto.createCGImage(salida, from: entrada.extent, format: .RGBA8, colorSpace: srgb) else { return original }
        let imagen = UIImage(cgImage: hecha)
        cache.setObject(imagen, forKey: clave)
        return imagen
    }
}
