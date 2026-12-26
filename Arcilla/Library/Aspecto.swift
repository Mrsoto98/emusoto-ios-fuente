import SwiftUI

/// Pestaña «Aspecto»: diseñar la consola, marco de los juegos, estilo y color.
struct PaginaAspecto: View {
    @Binding var estilo: EstiloArte
    @Binding var carcasa: ColorCarcasa
    let colores: ColoresUI

    @AppStorage("marcoJuegos") private var marco = Marcos.inicial
    @AppStorage("tema3ds") private var tema = Consola.temaInicial
    @AppStorage("temands") private var temaDS = Consola.temaInicial
    @AppStorage("temapsp") private var temaPSP = Consola.temaInicial
    @AppStorage("temagba") private var temaGBA = Consola.temaInicial
    @AppStorage("temagb") private var temaGB = Consola.temaInicial
    @AppStorage(Consola.tres.claveModoV) private var modoTres = ModoPantallas.vertical.rawValue
    @AppStorage(Consola.ds.claveModoV) private var modoDS = ModoPantallas.vertical.rawValue
    @AppStorage(Consola.tres.claveCambiadas) private var cambiadasTres = false
    @AppStorage(Consola.ds.claveCambiadas) private var cambiadasDS = false
    @State private var editando: Consola?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Diseña tus consolas")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                Text("Toca una para empezar. Cada consola tiene su carcasa, su fondo y sus botones.")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 180), spacing: 12)], spacing: 14) {
                    tarjetaConsola(.gba, tema: temaGBA, modo: "")
                    tarjetaConsola(.gb, tema: temaGB, modo: "")
                    tarjetaConsola(.ds, tema: temaDS, modo: modoDS)
                    tarjetaConsola(.tres, tema: tema, modo: modoTres)
                    tarjetaConsola(.psp, tema: temaPSP, modo: "")
                }
                Text("En vertical y en horizontal los botones se guardan por separado. Dentro del editor, usa el botón de girar para cambiar cada uno.")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)

                titulo("Marco de los juegos")
                Text("Cómo se ven los juegos en tu biblioteca. Cada uno lleva el color de su consola.")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 10) {
                    ForEach(Array(Marcos.estilos.enumerated()), id: \.element.id) { i, m in
                        Opcion(nombre: m.nombre, elegida: Marcos.valido(marco) == m.id, colores: colores) {
                            MarcoDeMuestra(marco: m.id, consola: [.ds, .gb, .gba, .psp, .tres][i % 5]).padding(6)
                        } accion: { marco = m.id }
                    }
                }

                titulo("Estilo de la app")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12)], spacing: 12) {
                    ForEach(EstiloArte.allCases) { e in
                        Opcion(nombre: e.nombre, elegida: estilo == e, colores: colores) {
                            if let boton = Arte.tenida(e.pieza("button"), color: carcasa.base) {
                                Image(uiImage: boton).resizable().scaledToFit().padding(14)
                            }
                        } accion: { estilo = e }
                    }
                }

                titulo("Color")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 10)], spacing: 10) {
                    ForEach(ColorCarcasa.todos) { c in
                        Circle()
                            .fill(Color(hex: c.base))
                            .overlay(Circle().stroke(colores.texto, lineWidth: c == carcasa ? 3 : 0).padding(-4))
                            .frame(width: 44, height: 44)
                            .padding(4)
                            .contentShape(Circle())
                            .onTapGesture {
                                Vibracion.toque()
                                carcasa = c
                            }
                    }
                }

                titulo("Colores mezclados")
                ColoresMezclados(elegido: carcasa, texto: colores.texto) { carcasa = $0 }
            }
            .foregroundStyle(colores.texto)
            .padding(18)
        }
        .fullScreenCover(item: $editando) { consola in
            Partida(juego: nil, consola: consola, graficos: .vulkan, editando: true) { editando = nil }
        }
    }

    private func titulo(_ texto: String) -> some View {
        Text(T(texto))
            .font(.system(size: 19, weight: .heavy, design: .rounded))
            .padding(.top, 10)
    }

    /// La consola como está ahora y su etiqueta debajo.
    private func tarjetaConsola(_ consola: Consola, tema: String, modo: String) -> some View {
        VStack(spacing: 8) {
            MiniConsola(consola: consola, tema: tema, modo: ModoPantallas(rawValue: modo) ?? .iguales,
                        cambiadas: consola == .tres ? cambiadasTres : (consola == .ds && cambiadasDS), pintura: .de(consola))
            Text(consola.etiqueta)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(hex: consola.colorEtiqueta)))
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.tarjeta))
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.borde).offset(y: 4))
        .padding(.bottom, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            Vibracion.toque()
            editando = consola
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Un marco vacío con el nombre de una consola dentro.
struct MarcoDeMuestra: View {
    let marco: String
    let consola: Consola

    var body: some View {
        if let dibujo = Arte.imagen(Marcos.archivo(marco, consola: consola), carpeta: "Marcos") {
            Image(uiImage: dibujo).resizable().scaledToFit()
                .overlay {
                    GeometryReader { g in
                        let z = Marcos.zona(marco, consola: consola)
                        Text(consola.etiqueta)
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(hex: consola.colorEtiqueta))
                            .position(x: g.size.width * (z[0] + z[2]) / 2, y: g.size.height * (z[1] + z[3]) / 2)
                    }
                }
        }
    }
}

/// Una casilla para elegir: dibujo arriba y nombre debajo; la elegida lleva borde.
struct Opcion<Dibujo: View>: View {
    let nombre: String
    let elegida: Bool
    let colores: ColoresUI
    @ViewBuilder let dibujo: () -> Dibujo
    let accion: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            dibujo()
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
            Text(nombre)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.bottom, 6)
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(elegida ? colores.texto : .clear, lineWidth: 2.5))
        .contentShape(Rectangle())
        .onTapGesture {
            Vibracion.toque()
            accion()
        }
    }
}

/// Los colores que mezclan dos o tres, más grandes que los lisos para que se vean sus formas, y con su nombre.
struct ColoresMezclados: View {
    let elegido: ColorCarcasa
    let texto: Color
    let accion: (ColorCarcasa) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 10) {
            ForEach(ColorCarcasa.mezclas) { c in
                VStack(spacing: 4) {
                    muestra(c)
                        .frame(width: 52, height: 52)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(texto, lineWidth: c == elegido ? 3 : 0).padding(-4))
                        .padding(4)
                    Text(c.nombre)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(texto.opacity(c == elegido ? 1 : 0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    Vibracion.toque()
                    accion(c)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(c == elegido ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    @ViewBuilder
    private func muestra(_ c: ColorCarcasa) -> some View {
        if let nombre = c.lamina, let imagen = Laminas.muestra(nombre) {
            Image(uiImage: imagen).resizable().scaledToFill()
        } else {
            Color(hex: c.base)
        }
    }
}
