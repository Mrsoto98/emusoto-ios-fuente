import SwiftUI

/// Los programas de otros que lleva la app, con su licencia y dónde está su código.
struct Componente: Identifiable {
    let nombre: String
    let uso: String
    let licencia: String
    let codigo: String
    var id: String { nombre }

    static let todos: [Componente] = [
        Componente(nombre: "melonDS DS", uso: "Motor de DS", licencia: "GPL-3.0", codigo: "https://github.com/JesseTG/melonds-ds"),
        Componente(nombre: "melonDS", uso: "Motor de DS", licencia: "GPL-3.0", codigo: "https://github.com/melonDS-emu/melonDS"),
        Componente(nombre: "Azahar", uso: "Motor de 3DS", licencia: "GPL-2.0+", codigo: "https://github.com/azahar-emu/azahar"),
        Componente(nombre: "mGBA", uso: "Motor de GBA y Game Boy", licencia: "MPL-2.0", codigo: "https://github.com/mgba-emu/mgba"),
        Componente(nombre: "PPSSPP", uso: "Motor de PSP", licencia: "GPL-2.0+", codigo: "https://github.com/hrydgard/ppsspp"),
        Componente(nombre: "MoltenVK", uso: "Imagen de la 3DS y la PSP", licencia: "Apache-2.0", codigo: "https://github.com/KhronosGroup/MoltenVK"),
        Componente(nombre: "ZIPFoundation", uso: "Abrir archivos .zip", licencia: "MIT", codigo: "https://github.com/weichsel/ZIPFoundation"),
        Componente(nombre: "LZMA SDK", uso: "Abrir archivos .7z", licencia: "Public domain", codigo: "https://github.com/ip7z/7zip"),
        Componente(nombre: "Bergamot", uso: "Traductor de Firefox", licencia: "MPL-2.0", codigo: "https://github.com/browsermt/bergamot-translator"),
        Componente(nombre: "IPAdic", uso: "Diccionario de japonés", licencia: "NAIST", codigo: "https://github.com/taku910/mecab"),
        Componente(nombre: "wordfreq", uso: "Palabras corrientes del japonés", licencia: "CC BY-SA 4.0", codigo: "https://github.com/rspeer/wordfreq"),
        Componente(nombre: "Pixelify Sans", uso: "Letra de las traducciones", licencia: "OFL-1.1", codigo: "https://github.com/eifetx/Pixelify-Sans"),
        Componente(nombre: "three.js", uso: "Animación 3D del cartucho", licencia: "MIT", codigo: "https://github.com/mrdoob/three.js"),
        Componente(nombre: "Nunito", uso: "Letra de la animación del cartucho", licencia: "OFL-1.1", codigo: "https://github.com/googlefonts/nunito"),
        Componente(nombre: "Archivo Black", uso: "Letra de la animación del cartucho", licencia: "OFL-1.1", codigo: "https://github.com/Omnibus-Type/ArchivoBlack"),
        Componente(nombre: "rcheevos", uso: "Logros de RetroAchievements", licencia: "MIT", codigo: "https://github.com/RetroAchievements/rcheevos"),
        Componente(nombre: "libretro", uso: "Conexión con los motores", licencia: "MIT", codigo: "https://github.com/libretro/RetroArch"),
    ]
}

struct PaginaCreditos: View {
    private static let privacidad = URL(string: "https://emesoto.es/emusoto/privacidad/")
    private static let contacto = URL(string: "mailto:emesoto.studios@gmail.com")

    let colores: ColoresUI
    @State private var licencia: String?

    var body: some View {
        TarjetaAjuste("Privacidad", "Tus juegos y tus partidas se quedan en tu móvil. Aquí tienes qué hace la app con tus datos.", colores: colores) {
            if let url = Self.privacidad {
                Link(destination: url) { Label(T("Leer la política de privacidad"), systemImage: "hand.raised.fill") }
            }
            if let url = Self.contacto {
                Link(destination: url) { Label(T("Escríbenos"), systemImage: "envelope.fill") }
            }
        }
        TarjetaAjuste("emusoto: Emulador", "Esta app es software libre con licencia GPL-3. Incluye los programas de esta lista. Gracias a quienes los hacen.", colores: colores) {
            Text(T("No tiene relación con Nintendo ni con Sony. Los nombres de sus consolas solo se usan para decir qué juegos se pueden abrir."))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
        }
        ForEach(Componente.todos) { c in
            TarjetaAjuste(c.nombre, colores: colores) {
                Text("\(T(c.uso)) · \(c.licencia)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                if let url = URL(string: c.codigo) {
                    Link(destination: url) { Label(T("Ver el código"), systemImage: "chevron.left.forwardslash.chevron.right") }
                }
            }
        }
        if let licencia {
            Text(licencia)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(colores.tenue)
                .textSelection(.enabled)
        } else {
            BotonAjuste("Leer la licencia GPL-3", "doc.text") {
                guard let url = Bundle.main.url(forResource: "GPL-3", withExtension: "txt", subdirectory: "Licencias") else { return }
                licencia = try? String(contentsOf: url, encoding: .utf8)
            }
        }
    }
}
