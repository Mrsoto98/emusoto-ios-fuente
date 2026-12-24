import SwiftUI

/// Color del fondo del escenario: el claro de la carcasa, o el oscuro en modo oscuro (stageColor en Android).
func colorEscenario(_ carcasa: ColorCarcasa, _ esquema: ColorScheme) -> UInt32 {
    esquema == .dark ? carcasa.oscuro : carcasa.claro
}

/// El escenario del estilo elegido, teñido del color de la consola (StageBackground en Onboarding.kt).
/// - centroX: dónde va el centro del escenario, en fracción del ancho.
/// - suelo: distancia desde arriba hasta donde pisa la mascota.
struct Escenario: View {
    let estilo: EstiloArte
    let carcasa: ColorCarcasa
    var centroX: CGFloat = 0.5
    let suelo: CGFloat
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        let color = colorEscenario(carcasa, esquema)
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                Color(hex: color)
                if let escena = Arte.tenida(estilo.escena, color: color) {
                    let escala = max(w * 2 * max(centroX, 1 - centroX) / escena.size.width,
                                     suelo / (escena.size.height * estilo.escenario))
                    let ancho = escena.size.width * escala + 2
                    let alto = escena.size.height * escala + 2
                    let arriba = suelo - alto * estilo.escenario
                    Image(uiImage: escena)
                        .resizable()
                        .frame(width: ancho, height: alto)
                        .position(x: w * centroX, y: arriba + alto / 2)
                    // Debajo del escenario solo queda el color liso
                    let abajo = arriba + alto
                    if abajo < h {
                        let fundido = alto * 0.12
                        LinearGradient(colors: [Color(hex: color, alpha: 0), Color(hex: color)], startPoint: .top, endPoint: .bottom)
                            .frame(width: w, height: fundido)
                            .position(x: w / 2, y: abajo - fundido / 2)
                        Color(hex: color)
                            .frame(width: w, height: h - abajo + 2)
                            .position(x: w / 2, y: abajo + (h - abajo) / 2)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// La mascota, del color de la consola.
struct Mascota: View {
    let postura: PosturaMascota
    @AppStorage("color") private var colorId = ColorCarcasa.lila.id
    @Environment(\.aspectoConsola) private var vestido

    var body: some View {
        if let imagen = ConsolaBasica.mascota(postura, color: vestido?.color ?? ColorCarcasa.de(colorId)) {
            Image(uiImage: imagen).resizable().scaledToFit()
        }
    }
}
