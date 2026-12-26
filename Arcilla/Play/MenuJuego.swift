import SwiftUI

/// Menú de pausa con iconos de arcilla (GameMenu.kt en Android).
struct MenuJuego: View {
    let titulo: String
    let consola: Consola
    let tumbado: Bool
    let acelerado: Bool
    let silenciado: Bool
    let conMicro: Bool
    let microEncendido: Bool
    /// Las cámaras de la 3DS están viendo algo
    let camaraEncendida: Bool
    /// En la DSi el motor no sabe guardar momentos
    let conMomentos: Bool
    let conLogros: Bool
    let accion: (Accion) -> Void

    enum Accion { case seguir, guardar, cargar, traducir, juntos, rebobinar, trucos, logros, pantallas, calidad, reiniciar, salir, acelerar, silenciar, micro, camara, start }

    private struct Ficha: Identifiable {
        let icono: IconoArte
        let texto: String
        let color: UInt32?
        let accion: Accion
        var id: Int { icono.rawValue }
    }

    @AppStorage("color") private var colorId = ColorCarcasa.lila.id
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema
    /// Reiniciar y salir preguntan antes
    @State private var confirmando: Accion?

    private var estilo: EstiloArte { vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay }
    private var carcasa: ColorCarcasa { vestido?.color ?? ColorCarcasa.de(colorId) }

    private var fichas: [Ficha] {
        var f: [Ficha] = []
        if conMomentos {
            f.append(Ficha(icono: .guardar, texto: "Guardar", color: 0x35C4B4, accion: .guardar))
            f.append(Ficha(icono: .cargar, texto: "Cargar", color: 0x5AA7E0, accion: .cargar))
        }
        f.append(Ficha(icono: .chip, texto: "Traducir juego", color: 0x4FB3E8, accion: .traducir))
        if consola.conSalas, conMomentos { f.append(Ficha(icono: .mando, texto: "Jugar juntos", color: 0x8FC25A, accion: .juntos)) }
        if consola.rebobina, conMomentos { f.append(Ficha(icono: .rebobinar, texto: "Rebobinar", color: 0xB6A4F2, accion: .rebobinar)) }
        f.append(Ficha(icono: .trucos, texto: "Trucos", color: 0xE58BB5, accion: .trucos))
        if conLogros { f.append(Ficha(icono: .trofeo, texto: "Logros", color: 0xF6AB2F, accion: .logros)) }
        f.append(Ficha(icono: .pantallas, texto: "Pantallas", color: 0xF6AB2F, accion: .pantallas))
        f.append(Ficha(icono: .paleta, texto: "Calidad", color: nil, accion: .calidad))
        f.append(Ficha(icono: .reiniciar, texto: "Reiniciar", color: 0x7C8CE0, accion: .reiniciar))
        f.append(Ficha(icono: .salir, texto: "Salir", color: 0xF2746A, accion: .salir))
        return f
    }

    var body: some View {
        let colores = ColoresUI(esquema)
        Group {
            if let confirmando {
                confirmar(confirmando, colores)
            } else if tumbado {
                HStack(spacing: 18) {
                    VStack(spacing: 10) {
                        Mascota(postura: .sleep).frame(width: 100, height: 84)
                        Text(titulo).font(.system(size: 17, weight: .heavy, design: .rounded)).lineLimit(2)
                            .multilineTextAlignment(.center)
                        seguir
                    }
                    .frame(width: 200)
                    ScrollView { VStack(spacing: 12) { iconos(5, colores); interruptores(4, colores) } }
                }
                .frame(maxWidth: 700)
            } else {
                // En los móviles pequeños no cabe entero y se desliza
                ViewThatFits(in: .vertical) {
                    alto(colores)
                    ScrollView { alto(colores) }
                }
                .frame(maxWidth: 400)
            }
        }
        .foregroundStyle(colores.texto)
        .ventanaArcilla(estilo, esquema)
        // Un toque en la ventana no cierra el menú
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func alto(_ colores: ColoresUI) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Mascota(postura: .sleep).frame(width: 88, height: 80)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("En pausa")).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(colores.tenue)
                    Text(titulo).font(.system(size: 20, weight: .heavy, design: .rounded)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            seguir
            iconos(fichas.count % 3 == 1 ? 4 : 3, colores)
            interruptores(3, colores)
        }
    }

    private var seguir: some View {
        BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB8741A), accion: { accion(.seguir) }) {
            Text(T("Seguir jugando"))
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundStyle(Tinta.ink)
                .padding(.vertical, 13)
        }
    }

    private func iconos(_ columnas: Int, _ colores: ColoresUI) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columnas), spacing: 10) {
            ForEach(fichas) { f in
                FichaIcono(icono: f.icono, texto: f.texto, color: f.color, estilo: estilo, carcasa: carcasa, colores: colores) {
                    if f.accion == .reiniciar || f.accion == .salir { confirmando = f.accion } else { accion(f.accion) }
                }
            }
        }
    }

    private struct Interruptor: Identifiable {
        let texto: String
        let icono: String
        let activo: Bool
        let accion: Accion
        var id: String { texto }
    }

    private var listaInterruptores: [Interruptor] {
        var lista = [
            Interruptor(texto: "Acelerar", icono: "forward.fill", activo: acelerado, accion: .acelerar),
            Interruptor(texto: "Silenciar", icono: "speaker.slash.fill", activo: silenciado, accion: .silenciar),
        ]
        if conMicro { lista.append(Interruptor(texto: "Micrófono", icono: "mic.fill", activo: microEncendido, accion: .micro)) }
        if consola == .tres { lista.append(Interruptor(texto: "Cámara", icono: "camera.fill", activo: camaraEncendida, accion: .camara)) }
        // Donde START abre este menú, aquí se le manda al juego
        if consola.teclaMenu == .START { lista.append(Interruptor(texto: "Pulsar START", icono: "bolt.fill", activo: false, accion: .start)) }
        return lista
    }

    /// Con más de `maximo`, van en filas de dos para que se lea el nombre.
    private func interruptores(_ maximo: Int, _ colores: ColoresUI) -> some View {
        let lista = listaInterruptores
        let columnas = lista.count > maximo ? 2 : lista.count
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columnas), spacing: 8) {
            ForEach(lista) { interruptor($0.texto, $0.icono, $0.activo, colores, $0.accion) }
        }
    }

    private func interruptor(_ texto: String, _ icono: String, _ activo: Bool, _ colores: ColoresUI, _ cual: Accion) -> some View {
        BotonArcilla(cara: activo ? Tinta.amber : colores.tarjeta, canto: activo ? Color(hex: 0xB8741A) : colores.borde,
                     radio: 15, fondo: 4, accion: { accion(cual) }) {
            VStack(spacing: 3) {
                Image(systemName: icono).font(.system(size: 18, weight: .heavy)).frame(height: 22)
                Text(T(texto)).font(.system(size: 12, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(activo ? Tinta.ink : colores.texto)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
        }
    }

    private func confirmar(_ cual: Accion, _ colores: ColoresUI) -> some View {
        let salir = cual == .salir
        return MensajeArcilla(titulo: salir ? "¿Salir del juego?" : "¿Reiniciar el juego?",
                              texto: T("Lo que no hayas guardado se perderá."),
                              postura: salir ? .doubt : .fix, colores: colores,
                              principal: (salir ? "Salir" : "Reiniciar", { accion(cual) }), peligroso: true,
                              secundario: ("Volver", { confirmando = nil }))
    }
}

/// Algo que hay que saber o decidir, con la mascota y uno o dos botones (RetroMessage en Android).
struct MensajeArcilla: View {
    let titulo: String
    let texto: String
    let postura: PosturaMascota
    let colores: ColoresUI
    /// Sin él no hay nada que decidir, solo esperar
    let principal: (String, () -> Void)?
    var peligroso = false
    var secundario: (String, () -> Void)?
    /// Algo entre el texto y los botones
    var extra: AnyView?

    var body: some View {
        VStack(spacing: 10) {
            Mascota(postura: postura).frame(width: 120, height: 104)
            Text(T(titulo)).font(.system(size: 20, weight: .heavy, design: .rounded)).multilineTextAlignment(.center)
            Text(texto)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            extra
            if let principal {
                HStack(spacing: 10) {
                    if let secundario { boton(secundario, colores.tarjeta, colores.borde, colores.texto) }
                    boton(principal, peligroso ? Color(hex: 0xF2746A) : Tinta.amber, Color(hex: peligroso ? 0xA8443F : 0xB8741A), Tinta.ink)
                }
            }
        }
        .foregroundStyle(colores.texto)
        .frame(maxWidth: 360)
    }

    private func boton(_ b: (String, () -> Void), _ cara: Color, _ canto: Color, _ tinta: Color) -> some View {
        BotonArcilla(cara: cara, canto: canto, accion: b.1) {
            Text(T(b.0))
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.vertical, 13)
                .padding(.horizontal, 6)
        }
    }
}

/// Cuánto lleva algo que tarda (ProgressLine en Android). Si no se sabe, solo se mueve.
struct BarraProgreso: View {
    var progreso: Progress?
    let colores: ColoresUI

    var body: some View {
        // `Progress` cambia fuera del hilo principal: se mira en cada fotograma en vez de esperar su aviso
        TimelineView(.animation(minimumInterval: 1 / 30)) { linea in
            let parte: Double? = progreso.flatMap { $0.totalUnitCount > 0 ? min(max($0.fractionCompleted, 0), 1) : nil }
            let brillo = linea.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            VStack(spacing: 8) {
                GeometryReader { g in
                    let alto = g.size.height - 6
                    let hueco = g.size.width - 6
                    let ancho: CGFloat = parte.map { max(alto, hueco * CGFloat($0)) } ?? hueco * 0.35
                    let x: CGFloat = parte == nil ? 3 - ancho + (hueco + ancho) * CGFloat(brillo) : 3
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hex: 0xF9C978), Tinta.amber], startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .top) {
                            Capsule().fill(.white.opacity(0.4)).frame(height: alto * 0.2).padding(.horizontal, alto / 2).padding(.top, alto * 0.16)
                        }
                        .frame(width: ancho, height: alto)
                        .offset(x: x, y: 3)
                }
                .frame(height: 18)
                .background(Capsule().fill(colores.borde.opacity(0.45)))
                .clipShape(Capsule())
                if let parte {
                    Text(verbatim: "\(Int(parte * 100)) %")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                }
            }
        }
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }
}

/// La primera vez que se abre un juego de 3DS o PSP: con qué calidad (showFirstOptions en Android).
struct PrimeraCalidad: View {
    let consola: Consola
    @Binding var opciones: OpcionesJuego
    let colores: ColoresUI
    let alSalir: () -> Void
    let alJugar: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(T("Calidad del juego")).font(.system(size: 20, weight: .heavy, design: .rounded))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(T("Cuanto más alta, mejor se ve y más trabaja el móvil."))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                        .fixedSize(horizontal: false, vertical: true)
                    SelectorCalidad(calidad: $opciones.calidad, recomendada: PotenciaMovil.calidad(consola), colores: colores)
                    if consola == .tres { Toggle(isOn: $opciones.dibujos) { TextoDibujos(colores: colores) } }
                    Toggle(isOn: $opciones.rapido) { TextoRapido(colores: colores) }
                }
                .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            HStack(spacing: 10) {
                boton("Salir", colores.tarjeta, colores.borde, colores.texto, alSalir)
                boton("Jugar", Tinta.amber, Color(hex: 0xB8741A), Tinta.ink, alJugar)
            }
        }
        .foregroundStyle(colores.texto)
        .tint(Tinta.amber)
        .frame(maxWidth: 380, maxHeight: 520)
    }

    private func boton(_ texto: String, _ cara: Color, _ canto: Color, _ tinta: Color, _ accion: @escaping () -> Void) -> some View {
        BotonArcilla(cara: cara, canto: canto, accion: accion) {
            Text(T(texto)).font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(tinta).padding(.vertical, 13)
        }
    }
}

/// «Calidad» del menú de pausa: la imagen de este juego y los botones que se hayan ocultado.
struct PanelCalidad: View {
    let juego: Juego
    @Binding var opciones: OpcionesJuego
    let hayOcultos: Bool
    let alMostrarBotones: () -> Void
    let alVolver: () -> Void
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 10) {
            HStack {
                Text(T("Calidad del juego")).font(.system(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                Button {
                    Vibracion.toque()
                    alVolver()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .heavy))
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 14).fill(colores.tarjeta))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(T("Cerrar"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if juego.consola.conGPU {
                        pista("Cuanto más alta, mejor se ve y más trabaja el móvil.", colores)
                        SelectorCalidad(calidad: $opciones.calidad, recomendada: PotenciaMovil.calidad(juego.consola), colores: colores)
                        if juego.consola == .tres { Toggle(isOn: $opciones.dibujos) { TextoDibujos(colores: colores) } }
                        Toggle(isOn: $opciones.rapido) { TextoRapido(colores: colores) }
                        pista(juego.consola == .tres ? "Los cambios se ven al seguir jugando." : "Los cambios se ven la próxima vez que abras el juego.", colores)
                    } else if juego.consola == .ds {
                        SelectorImagenDS(opciones: $opciones, colores: colores)
                        pista("Los cambios se ven al seguir jugando.", colores)
                    } else {
                        SelectorFiltro(filtro: $opciones.filtro, colores: colores)
                        pista("Estos juegos tienen muy pocos píxeles. Así se amplían. «Original» los deja como son, sin mejoras.", colores)
                    }
                    if hayOcultos {
                        BotonAjuste("Mostrar los botones ocultos", "eye", accion: alMostrarBotones)
                        pista("Se ocultaron porque este juego no los usaba.", colores)
                    }
                }
                .font(.system(size: 15, weight: .bold, design: .rounded))
            }
        }
        .foregroundStyle(colores.texto)
        .tint(Tinta.amber)
        .frame(maxWidth: 380, maxHeight: 520)
        .ventanaArcilla(vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay, esquema)
    }

    private func pista(_ texto: String, _ colores: ColoresUI) -> some View {
        Text(T(texto))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .fixedSize(horizontal: false, vertical: true)
    }
}
