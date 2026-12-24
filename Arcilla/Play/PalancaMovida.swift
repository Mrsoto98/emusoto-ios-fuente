import SwiftUI

// La tapa de una palanca se desliza y se inclina hacia donde se empuja, por encima de lo que tiene debajo (StickMotion.kt en Android).

/// La palanca recortada de la carcasa, encima de la que está dibujada: solo se ve mientras no está en el centro.
struct PalancaDibujada: View, Animatable {
    let d: CrucetaDibujada
    /// De -1 a 1 en cada sentido
    var hacia: CGSize

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        let cuanto = hypot(hacia.width, hacia.height)
        // Cerca del centro está encima de la dibujada, así que el cambio no se nota
        let puesto = min(1, cuanto * 8)
        let radio = d.cruz.largo
        let lado = radio * SueloCruceta.alcance * 2
        // Lo de debajo es más grande que la zona de toque: en un overlay no la agranda ni la mueve
        Color.clear.overlay(alignment: .topLeading) {
            if cuanto > 0.01, let suelo = SueloCruceta.de(d) {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: suelo.superficie).resizable()
                        .frame(width: lado, height: lado)
                        .offset(x: d.cruz.x - lado / 2, y: d.cruz.y - lado / 2)
                        .opacity(puesto)
                    CuerpoPalanca(hacia: hacia, centro: CGPoint(x: d.cruz.x, y: d.cruz.y), radio: radio, sombra: puesto, canto: { suelo.tono($0) }) {
                        Color.clear
                            .overlay(alignment: .topLeading) {
                                Image(uiImage: d.imagen).resizable()
                                    .frame(width: d.lienzo.width, height: d.lienzo.height)
                                    .offset(x: d.lienzo.minX, y: d.lienzo.minY)
                            }
                            .clipShape(TapaPalanca(centro: CGPoint(x: d.cruz.x, y: d.cruz.y), radio: radio))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Cualquier otra palanca, que se ve siempre. `contenido` la dibuja en el centro.
struct PalancaMovida<Contenido: View>: View, Animatable {
    var hacia: CGSize
    let centro: CGPoint
    let radio: CGFloat
    let canto: (Double) -> Color
    let contenido: Contenido

    init(hacia: CGSize, centro: CGPoint, radio: CGFloat, canto: @escaping (Double) -> Color, @ViewBuilder contenido: () -> Contenido) {
        self.hacia = hacia
        self.centro = centro
        self.radio = radio
        self.canto = canto
        self.contenido = contenido()
    }

    var animatableData: CGSize.AnimatableData {
        get { hacia.animatableData }
        set { hacia.animatableData = newValue }
    }

    var body: some View {
        CuerpoPalanca(hacia: hacia, centro: centro, radio: radio, sombra: 1, canto: canto) { contenido }
    }
}

/// La sombra, el canto y la tapa. `canto`: su color, más oscuro.
private struct CuerpoPalanca<Contenido: View>: View {
    let hacia: CGSize
    let centro: CGPoint
    let radio: CGFloat
    let sombra: Double
    let canto: (Double) -> Color
    let contenido: Contenido

    /// Lo que se mueve la tapa, en partes de su radio
    private let recorrido: CGFloat = 0.27
    private let capas = 6

    init(hacia: CGSize, centro: CGPoint, radio: CGFloat, sombra: Double, canto: @escaping (Double) -> Color, @ViewBuilder contenido: () -> Contenido) {
        self.hacia = hacia
        self.centro = centro
        self.radio = radio
        self.sombra = sombra
        self.canto = canto
        self.contenido = contenido()
    }

    var body: some View {
        let dx = hacia.width * radio * recorrido
        let dy = hacia.height * radio * recorrido
        let alcance = radio * 1.16
        ZStack(alignment: .topLeading) {
            Color.clear
            // Está por encima de la carcasa: su sombra cae más abajo y se mueve menos que la tapa
            Color.clear.overlay(alignment: .topLeading) {
                RadialGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .black.opacity(0), location: 1)],
                               center: .center, startRadius: 0, endRadius: alcance)
                    .frame(width: alcance * 2, height: alcance * 2)
                    .offset(x: centro.x + dx * 0.8 - alcance, y: centro.y + dy * 0.8 + radio * 0.09 - alcance)
                    .opacity(0.47 * sombra)
            }
            // Su canto: desde el eje, que casi no se mueve, hasta la tapa
            if hypot(hacia.width, hacia.height) > 0.01 {
                ForEach(0..<capas, id: \.self) { i in
                    let altura = CGFloat(i) / CGFloat(capas)
                    let parte = 0.72 + 0.28 * altura
                    TapaPalanca(centro: centro, radio: radio)
                        .fill(canto(0.45 + 0.25 * Double(altura)))
                        .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: radio, altura: altura))
                        .offset(x: dx * parte, y: dy * parte)
                }
            }
            contenido
                .overlay { LuzCruceta(hacia: hacia, centro: centro, largo: radio).mask { contenido } }
                .projectionEffect(Inclinacion.proyeccion(hacia, centro: centro, largo: radio))
                .offset(x: dx, y: dy)
        }
    }
}

/// El círculo de la tapa, sin el filo que la rodea en el dibujo.
private struct TapaPalanca: Shape {
    let centro: CGPoint
    let radio: CGFloat

    func path(in _: CGRect) -> Path {
        let r = radio * 0.98
        return Path(ellipseIn: CGRect(x: centro.x - r, y: centro.y - r, width: r * 2, height: r * 2))
    }
}
