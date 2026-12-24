import SwiftUI

@main
struct ArcillaApp: App {
    @UIApplicationDelegateAdaptor(DelegadoApp.self) private var delegado

    init() {
        Consola.conservarCarcasas()
        Consola.cambiarCarcasasQuitadas()
        AjustesMandos.separarModos()
        ClavesAspecto.separarFotos()
        CarcasaJuego.cambiarClaves()
    }

    var body: some Scene {
        WindowGroup {
            Raiz()
        }
    }
}

/// Arranque animado (solo al abrir la app en frío) y luego la estantería de juegos.
struct Raiz: View {
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @AppStorage("color") private var colorId = ColorCarcasa.lila.id
    @AppStorage(Preferencias.tema) private var tema = TemaApp.sistema.rawValue
    @State private var arrancando = true
    @AppStorage("bienvenidaVista") private var bienvenidaVista = false
    /// Como la anterior, desde que enseña lo que sabe hacer la app: quien solo vio la primera ve la nueva una vez
    @AppStorage(Preferencias.paseoVisto) private var paseoVisto = false

    private var estilo: Binding<EstiloArte> {
        Binding(get: { EstiloArte(rawValue: estiloId) ?? .clay }, set: { estiloId = $0.rawValue })
    }

    private var carcasa: Binding<ColorCarcasa> {
        Binding(get: { ColorCarcasa.de(colorId) }, set: { colorId = $0.id })
    }

    var body: some View {
        ZStack {
            Biblioteca(estilo: estilo, carcasa: carcasa)
            if !paseoVisto && !arrancando {
                Bienvenida(estilo: estilo, carcasa: carcasa) {
                    bienvenidaVista = true
                    withAnimation { paseoVisto = true }
                }
                    .transition(.opacity)
            }
            if arrancando {
                Arranque(estilo: estilo.wrappedValue, carcasa: carcasa.wrappedValue) { arrancando = false }
            }
        }
        .preferredColorScheme(TemaApp(rawValue: tema)?.esquema)
    }
}
