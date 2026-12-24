import Foundation

/// Juegos en .7z (Emu7z.c).
enum Siete {
    private final class Trabajo {
        let interesa: (String) -> Bool
        let progreso: Progress
        var otras: Set<String> = []

        init(_ interesa: @escaping (String) -> Bool, _ progreso: Progress) {
            self.interesa = interesa
            self.progreso = progreso
        }
    }

    /// Saca los archivos cuya extensión interese. Devuelve las extensiones de los demás.
    static func sacar(_ origen: URL, a carpeta: URL, progreso: Progress, interesa: @escaping (String) -> Bool) throws -> Set<String> {
        let trabajo = Trabajo(interesa, progreso)
        let resultado = withExtendedLifetime(trabajo) {
            Emu7zSacar(origen.path, carpeta.path, Unmanaged.passUnretained(trabajo).toOpaque(), { contexto, nombre in
                guard let contexto, let nombre else { return false }
                let trabajo = Unmanaged<Trabajo>.fromOpaque(contexto).takeUnretainedValue()
                let ext = (String(cString: nombre) as NSString).pathExtension.lowercased()
                if trabajo.interesa(ext) { return true }
                if !ext.isEmpty { trabajo.otras.insert(ext) }
                return false
            }, { contexto, hecho, total in
                guard let contexto else { return }
                let progreso = Unmanaged<Trabajo>.fromOpaque(contexto).takeUnretainedValue().progreso
                progreso.totalUnitCount = Int64(total)
                progreso.completedUnitCount = Int64(hecho)
            })
        }
        switch resultado {
        case Emu7zBien: return trabajo.otras
        case Emu7zSitio: throw Fallo(T("No hay sitio en el iPhone para descomprimir este juego."))
        case Emu7zMetodo, Emu7zMemoria: throw Fallo(T("Este .7z está comprimido de una forma que el iPhone no puede abrir. Prueba a comprimirlo en .zip."))
        default: throw Fallo(T("Este .7z está dañado o lleva contraseña."))
        }
    }

    struct Fallo: LocalizedError {
        let errorDescription: String?
        init(_ texto: String) { errorDescription = texto }
    }
}
