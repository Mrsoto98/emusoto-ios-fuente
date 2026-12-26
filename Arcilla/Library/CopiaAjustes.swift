import SwiftUI
import UniformTypeIdentifiers

/// Copia de seguridad en un archivo: por un lado los ajustes y por otro la colocación de los botones, como en Android.
/// No se incluyen los juegos, las partidas, el historial ni la foto de fondo.
enum CopiaAjustes: String {
    case ajustes, botones

    /// Desde la 2, una consola sin carcasa guardada es la básica; antes era la Clásica
    private static let version = 2
    private static let marca = "emusoto"

    enum Fallo: LocalizedError {
        case noEsCopia, otraCopia

        var errorDescription: String? {
            switch self {
            case .noEsCopia: T("Ese archivo no es una copia de emusoto.")
            case .otraCopia: T("Esa copia es de otro tipo. Comprueba si es de ajustes o de botones.")
            }
        }
    }

    /// Qué tipo de dato guarda cada clave: así un archivo estropeado no puede dejar mal la app
    private enum Tipo {
        case texto, numero, si, datos

        func vale(_ v: Any) -> Bool {
            switch self {
            case .texto: v is String
            case .datos: v is Data
            case .si: esBooleano(v)
            case .numero: v is NSNumber && !esBooleano(v)
            }
        }

        private func esBooleano(_ v: Any) -> Bool {
            guard let n = v as? NSNumber else { return false }
            return CFGetTypeID(n) == CFBooleanGetTypeID()
        }
    }

    private var claves: [String: Tipo] {
        switch self {
        case .botones:
            var c: [String: Tipo] = ["mandosV": .datos, "mandosH": .datos, BotonesMandoDS.clave: .datos]
            for consola in Consola.allCases {
                c[ClavesAspecto.de(ClavesAspecto.tamano, consola)] = .numero
                c[ClavesAspecto.de(ClavesAspecto.lado, consola)] = .si
            }
            return c
        case .ajustes:
            var c: [String: Tipo] = [
                Preferencias.tema: .texto, Preferencias.velocidad: .numero, Preferencias.rebobinar: .si,
                Preferencias.rebobinarCada: .numero, Preferencias.rebobinarDuracion: .numero, Preferencias.contador: .texto,
                Preferencias.sonido: .si, Preferencias.silenciado: .si, Preferencias.volumen: .numero, Preferencias.retraso: .texto,
                Preferencias.interpolacion: .texto, Preferencias.microfono: .texto,
                Preferencias.fuerzaVibracion: .numero, Preferencias.mandoNintendo: .si, Preferencias.trucos: .si,
                "vibracion": .si, "graficos3ds": .numero, "marcoJuegos": .texto, Soplido.clave: .si, GiroPantalla.clave: .texto, OrdenEstante.clave: .texto,
                AjustesDS.claveIdioma: .texto, AjustesDS.claveNombre: .texto, AjustesDS.claveColor: .numero,
                CuentaLogros.claveDuro: .si, CuentaLogros.clavePresencia: .si, CuentaLogros.claveRetos: .si, CuentaLogros.claveProgreso: .si,
                CuentaLogros.claveMarcas: .si,
                AjustesDS.claveMes: .numero, AjustesDS.claveDia: .numero, DSi.claveSiempre: .si,
            ]
            for tema in BotonesCarcasa.temas { c[BotonesCarcasa.clave(tema)] = .numero }
            for tema in Carcasas.temas.map(\.id) + [Carcasas.basica] { c[BordeCarcasa.clave(tema)] = .si }
            for consola in Consola.allCases {
                c[consola.claveModoV] = .texto
                c[consola.claveModoH] = .texto
                c[consola.claveTema] = .texto
                c[consola.claveTemaGuardado] = .texto
                c[consola.claveCambiadas] = .si
                c[ConsolasGuardadas.clave(consola)] = .datos
                c["opciones.\(consola.rawValue)"] = .datos
                for clave in [ClavesAspecto.color, ClavesAspecto.estilo, ClavesAspecto.dibujo, MaterialCarcasa.clave, PaletaBotones.clave,
                              TipoBotones.clave] {
                    c[ClavesAspecto.de(clave, consola)] = .texto
                }
                c[ClavesAspecto.de(ClavesAspecto.opacidad, consola)] = .numero
            }
            return c
        }
    }

    var nombreArchivo: String { self == .ajustes ? "emusoto-ajustes" : "emusoto-botones" }

    func crear() -> ArchivoCopia {
        var valores: [String: Any] = [:]
        for (clave, tipo) in claves {
            if let v = UserDefaults.standard.object(forKey: clave), tipo.vale(v) { valores[clave] = v }
        }
        let todo: [String: Any] = ["app": Self.marca, "tipo": rawValue, "version": Self.version, "valores": valores]
        let datos = try? PropertyListSerialization.data(fromPropertyList: todo, format: .xml, options: 0)
        return ArchivoCopia(datos: datos ?? Data())
    }

    /// Pone lo que hay en el archivo. Lo que la copia no trae vuelve a su valor de siempre.
    func restaurar(_ url: URL) throws {
        let acceso = url.startAccessingSecurityScopedResource()
        defer { if acceso { url.stopAccessingSecurityScopedResource() } }
        let datos = try Data(contentsOf: url)
        guard let todo = try? PropertyListSerialization.propertyList(from: datos, options: [], format: nil) as? [String: Any],
              todo["app"] as? String == Self.marca, let valores = todo["valores"] as? [String: Any] else { throw Fallo.noEsCopia }
        guard todo["tipo"] as? String == rawValue else { throw Fallo.otraCopia }
        let antigua = (todo["version"] as? Int ?? 1) < 2
        let temas = Set(Consola.allCases.filter { $0 != .psp }.map(\.claveTema))
        for (clave, tipo) in claves {
            if let v = valores[clave], tipo.vale(v) {
                UserDefaults.standard.set(v, forKey: clave)
            } else if antigua, temas.contains(clave) {
                UserDefaults.standard.set("clasica", forKey: clave)
            } else {
                UserDefaults.standard.removeObject(forKey: clave)
            }
        }
        // Puede traer la consola de piezas o una carcasa que ya no está
        Consola.cambiarCarcasasQuitadas()
        // Una copia de antes trae los botones sin separar por modos
        AjustesMandos.separarModos()
    }
}

struct ArchivoCopia: FileDocument {
    static var readableContentTypes: [UTType] { [.propertyList, .xmlPropertyList] }
    var datos: Data

    init(datos: Data) { self.datos = datos }

    init(configuration: ReadConfiguration) throws {
        datos = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: datos)
    }
}
