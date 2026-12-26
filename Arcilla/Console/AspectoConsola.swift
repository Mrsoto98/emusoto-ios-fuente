import SwiftUI

/// Cada consola tiene su color, su material, su dibujo, su foto y sus botones (RetroSkin en Android). Hasta que se cambia
/// algo en su editor lleva los de la app, que son también los de la DS.
enum ClavesAspecto {
    static let color = "color", estilo = "estilo", dibujo = "dibujoFondo"
    static let opacidad = "opacidadBotones", tamano = "tamanoBotones", lado = "ladoCambiado"

    private static let porDefecto: [String: Any] = [
        color: ColorCarcasa.lila.id, estilo: EstiloArte.clay.rawValue, dibujo: DibujoFondo.lisa.rawValue,
        MaterialCarcasa.clave: MaterialCarcasa.plastic.rawValue, PaletaBotones.clave: PaletaBotones.candy.rawValue,
        TipoBotones.clave: TipoBotones.rubber.rawValue,
        FotoFondo.clave: 0.0, opacidad: 0.75, tamano: 1.0, lado: false,
    ]

    /// Sin puntos: @AppStorage no se entera de los cambios en las claves que los llevan
    static func de(_ clave: String, _ consola: Consola) -> String { consola == .ds ? clave : "\(clave)_\(consola.rawValue)" }

    static func valor<V>(_ clave: String, _ consola: Consola) -> V {
        let ajustes = UserDefaults.standard
        if let suyo = ajustes.object(forKey: de(clave, consola)) as? V { return suyo }
        // La foto es solo de la consola en la que se puso
        if clave != FotoFondo.clave, let general = ajustes.object(forKey: clave) as? V { return general }
        return porDefecto[clave] as! V
    }

    /// Al cambiar algo de una consola se queda con todo lo que se está viendo, y ya no sigue a los colores de la app.
    static func fijar(_ consola: Consola) {
        guard consola != .ds else { return }
        let ajustes = UserDefaults.standard
        for clave in porDefecto.keys where ajustes.object(forKey: de(clave, consola)) == nil {
            let general = clave == FotoFondo.clave ? nil : ajustes.object(forKey: clave)
            ajustes.set(general ?? porDefecto[clave], forKey: de(clave, consola))
        }
    }

    /// Antes había una sola foto para todas. Quien la tuviera puesta la conserva en cada una.
    static func separarFotos() {
        let ajustes = UserDefaults.standard
        let hecho = "fotosPorConsola"
        guard !ajustes.bool(forKey: hecho) else { return }
        ajustes.set(true, forKey: hecho)
        let foto = ajustes.double(forKey: FotoFondo.clave)
        guard foto > 0 else { return }
        for consola in Consola.allCases where consola != .ds { ajustes.set(foto, forKey: de(FotoFondo.clave, consola)) }
    }
}

extension AppStorage {
    /// Un dato del aspecto de esa consola, con los nombres de `ClavesAspecto`.
    init(_ clave: String, de consola: Consola) where Value == String {
        self.init(wrappedValue: ClavesAspecto.valor(clave, consola), ClavesAspecto.de(clave, consola))
    }

    init(_ clave: String, de consola: Consola) where Value == Double {
        self.init(wrappedValue: ClavesAspecto.valor(clave, consola), ClavesAspecto.de(clave, consola))
    }

    init(_ clave: String, de consola: Consola) where Value == Bool {
        self.init(wrappedValue: ClavesAspecto.valor(clave, consola), ClavesAspecto.de(clave, consola))
    }
}

extension PinturaCarcasa {
    /// La de una consola, tal como está guardada.
    static func de(_ consola: Consola) -> PinturaCarcasa {
        PinturaCarcasa(color: .de(ClavesAspecto.valor(ClavesAspecto.color, consola)),
                       paleta: PaletaBotones(rawValue: ClavesAspecto.valor(PaletaBotones.clave, consola)) ?? .candy,
                       material: MaterialCarcasa(rawValue: ClavesAspecto.valor(MaterialCarcasa.clave, consola)) ?? .plastic,
                       dibujo: DibujoFondo(rawValue: ClavesAspecto.valor(ClavesAspecto.dibujo, consola)) ?? .lisa,
                       estilo: EstiloArte(rawValue: ClavesAspecto.valor(ClavesAspecto.estilo, consola)) ?? .clay,
                       foto: ClavesAspecto.valor(FotoFondo.clave, consola),
                       botones: TipoBotones(rawValue: ClavesAspecto.valor(TipoBotones.clave, consola)) ?? .rubber)
    }
}

/// El color y el material de la consola que se está viendo, para sus botones, sus ventanas y la mascota.
struct AspectoConsola: Equatable {
    var color: ColorCarcasa
    var estilo: EstiloArte
}

private struct ClaveAspectoConsola: EnvironmentKey {
    static let defaultValue: AspectoConsola? = nil
}

extension EnvironmentValues {
    /// nil fuera de una partida: se usan los de la app
    var aspectoConsola: AspectoConsola? {
        get { self[ClaveAspectoConsola.self] }
        set { self[ClaveAspectoConsola.self] = newValue }
    }
}
