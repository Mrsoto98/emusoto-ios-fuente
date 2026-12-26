import SwiftUI

/// Primera vez que se abre la app: la consola se presenta, se viste y enseña lo mejor que sabe hacer, con cosas para tocar (Onboarding.kt).
/// Se puede repetir desde Ayuda.
struct Bienvenida: View {
    @Binding var estilo: EstiloArte
    @Binding var carcasa: ColorCarcasa
    let alAcabar: () -> Void

    private enum Paso: Int, CaseIterable {
        case hola, color, estilo, armar, carcasas, menu, calidad, traducir, mas, juegos

        /// Tiene algo para tocar, que necesita más sitio
        var conMuestra: Bool { rawValue >= Paso.armar.rawValue && self != .juegos }
    }

    /// Quien ya juega en el idioma de los juegos no tiene nada que traducir
    private static let pasos = Paso.allCases.filter { $0 != .traducir || MuestraTraducir.sirve }

    @AppStorage(MaterialCarcasa.clave) private var materialId = MaterialCarcasa.plastic.rawValue
    @State private var paso = Paso.hola
    @State private var menuAbierto = false
    @State private var traducido = false
    @State private var salto: CGFloat = 0
    @State private var respira = false
    @Environment(\.colorScheme) private var esquema

    private var postura: PosturaMascota {
        switch paso {
        case .hola: .wave
        case .color: .cheer
        case .estilo: .fix
        case .armar: .cheer
        case .carcasas: .thumb
        case .menu: menuAbierto ? .sleep : .point
        case .calidad: .run
        case .traducir: traducido ? .cheer : .doubt
        case .mas: .play
        case .juegos: .thumb
        }
    }

    var body: some View {
        let colores = ColoresUI(esquema)
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let tumbado = w > h
            let centroX: CGFloat = tumbado ? 0.24 : 0.5
            let arriba = geo.safeAreaInsets.top
            let abajo = geo.safeAreaInsets.bottom
            let suelo = tumbado ? h * 0.82 : arriba + (h - arriba) * (paso.conMuestra ? 0.29 : 0.39)
            let altoMascota = tumbado ? min(h * 0.58, w * 0.34) : min(suelo - arriba - 34, 270)
            ZStack(alignment: .topLeading) {
                Escenario(estilo: estilo, carcasa: carcasa, centroX: centroX, suelo: suelo)
                Ellipse()
                    .fill(Color.black.opacity(0.22))
                    .frame(width: altoMascota * (0.75 - 0.25 * salto), height: altoMascota * 0.09)
                    .position(x: w * centroX, y: suelo)
                Mascota(postura: postura)
                    .frame(height: max(altoMascota, 1))
                    .scaleEffect(x: respira ? 0.988 : 1, y: respira ? 1.018 : 1, anchor: .bottom)
                    .offset(y: -salto * 26)
                    .position(x: w * centroX, y: suelo - altoMascota / 2)
                panel(colores, tumbado)
                    .frame(width: tumbado ? w * 0.5 : min(w - 24, 520),
                           height: tumbado ? h - arriba - abajo - 20 : max(h - suelo - 34 - abajo, 200))
                    .position(x: tumbado ? w * 0.72 : w / 2,
                              y: tumbado ? h / 2 : h - abajo - max(h - suelo - 34 - abajo, 200) / 2 - 10)
                if paso != .juegos {
                    Button(T("Saltar")) { ir(.juegos) }
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(esquema == .dark ? Tinta.cream : Tinta.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .position(x: tumbado ? 50 : w - 50, y: arriba + 24)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                // Ahí se desliza para ver más colores y botones
                if paso == .armar { return }
                if v.translation.width < -60 { mover(1) } else if v.translation.width > 60 { mover(-1) }
            })
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { respira = true }
        }
        .onChange(of: postura) { _, _ in saltar() }
        .onChange(of: carcasa) { _, _ in saltar() }
        .onChange(of: estilo) { _, _ in saltar() }
    }

    private func panel(_ colores: ColoresUI, _ tumbado: Bool) -> some View {
        VStack(spacing: 10) {
            ScrollView {
                VStack(spacing: 14) { contenido(colores, tumbado) }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .id(paso)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .opacity))
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack {
                HStack(spacing: 5) {
                    ForEach(Self.pasos, id: \.self) { p in
                        Capsule()
                            .fill(p == paso ? colores.texto : colores.tenue.opacity(0.35))
                            .frame(width: p == paso ? 20 : 7, height: 7)
                    }
                }
                Spacer()
                BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB9781A)) {
                    if paso == .juegos { alAcabar() } else { mover(1) }
                } contenido: {
                    Text(T(paso == .hola ? "Empezar" : (paso == .juegos ? "A jugar" : "Siguiente")))
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Tinta.ink)
                        .padding(.vertical, 13)
                        .padding(.horizontal, 24)
                }
                .fixedSize()
            }
        }
        .ventanaArcilla(estilo, esquema)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: paso)
    }

    @ViewBuilder
    private func contenido(_ colores: ColoresUI, _ tumbado: Bool) -> some View {
        switch paso {
        case .hola:
            textos("¡Hola! Soy tu consola", "Ponme a tu gusto y te enseño lo mejor que sé hacer. Es solo un minuto.", colores)
        case .color:
            textos("¿De qué color me quieres?", "Toca uno y me lo pongo.", colores)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(ColorCarcasa.todos) { c in
                    Circle()
                        .fill(Color(hex: c.base))
                        .overlay(Circle().stroke(colores.texto, lineWidth: c == carcasa ? 4 : 0))
                        .frame(width: 48, height: 48)
                        .onTapGesture { Vibracion.toque(); carcasa = c }
                }
            }
        case .estilo:
            textos("¿De qué estoy hecha?", "Cambia los botones y los menús.", colores)
            HStack(spacing: 10) {
                ForEach(EstiloArte.allCases) { e in
                    VStack(spacing: 5) {
                        if let m = Arte.tenida(e.pieza("button"), color: carcasa.base) {
                            Image(uiImage: m).resizable().scaledToFit().frame(height: 54)
                        }
                        Text(e.nombre).font(.system(size: 12, weight: .heavy, design: .rounded))
                    }
                    .foregroundStyle(colores.texto)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 14).stroke(colores.texto, lineWidth: e == estilo ? 3 : 0))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Vibracion.toque()
                        estilo = e
                        // La consola básica solo se hace de lo mismo cuando es brillante
                        materialId = (e == .glossy ? MaterialCarcasa.glossy : .plastic).rawValue
                    }
                }
            }
        case .armar: MuestraArmar(carcasa: $carcasa, colores: colores, tumbado: tumbado)
        case .carcasas: MuestraCarcasas(colores: colores)
        case .menu: MuestraMenu(estilo: estilo, carcasa: carcasa, colores: colores, abierto: $menuAbierto)
        case .calidad: MuestraCalidad(carcasa: carcasa, colores: colores, tumbado: tumbado)
        case .traducir: MuestraTraducir(carcasa: carcasa, colores: colores, tumbado: tumbado, traducido: $traducido)
        case .mas: MuestraMas(estilo: estilo, carcasa: carcasa, colores: colores)
        case .juegos:
            textos("¡Todo listo!", "Toca «Añadir juego» en la estantería y elige tus juegos (.3ds, .cci, .nds, .gba, .gb, .gbc, .iso y .cso de PSP, o un .zip o .7z). Puedes cambiarme de aspecto en la pestaña Aspecto.", colores)
            Text(T("Puedes repetir este paseo cuando quieras, en la pestaña Ayuda."))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .multilineTextAlignment(.center)
        }
    }

    private func textos(_ titulo: String, _ texto: String, _ colores: ColoresUI) -> some View {
        TextosPaseo(titulo: titulo, texto: texto, colores: colores)
    }

    private func mover(_ cuanto: Int) {
        let ahora = Self.pasos.firstIndex(of: paso) ?? 0
        ir(Self.pasos[min(max(ahora + cuanto, 0), Self.pasos.count - 1)])
    }

    private func ir(_ p: Paso) {
        withAnimation { paso = p }
    }

    private func saltar() {
        withAnimation(.easeOut(duration: 0.15)) { salto = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { salto = 0 }
        }
    }
}
