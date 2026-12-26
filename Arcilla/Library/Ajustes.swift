import SwiftUI
import UniformTypeIdentifiers

/// Los grupos de ajustes, los mismos que en Android.
enum GrupoAjustes: String, CaseIterable, Identifiable {
    case botones, imagen, sonido, partidas, trucos, logros, general, consolaDS, online, creditos

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .botones: T("Mandos y botones")
        case .imagen: T("Imagen")
        case .sonido: T("Sonido")
        case .partidas: T("Partidas")
        case .trucos: T("Trucos")
        case .logros: T("Logros")
        case .general: T("General")
        case .consolaDS: T("Consola DS")
        case .online: T("Jugar online")
        case .creditos: T("Privacidad y licencias")
        }
    }

    var resumen: String {
        switch self {
        case .botones: T("Vibración, opacidad y copia de los botones")
        case .imagen: T("Calidad, filtros y contador")
        case .sonido: T("Volumen y micrófono")
        case .partidas: T("Dónde se guarda tu progreso")
        case .trucos: T("Activar e importar")
        case .logros: T("Cuenta de RetroAchievements")
        case .general: T("Claro u oscuro, velocidad y rebobinar")
        case .consolaDS: T("Nombre, idioma, cumpleaños y archivos de la DSi")
        case .online: T("Cómo jugar por internet con la DS")
        case .creditos: T("Tus datos, y los programas que hacen posible emusoto")
        }
    }

    var icono: IconoArte {
        switch self {
        case .botones: .mando
        case .imagen: .pantallas
        case .sonido: .sonido
        case .partidas: .guardar
        case .trucos: .trucos
        case .general: .ajustes
        case .consolaDS: .chip
        case .online: .jugar
        case .logros, .creditos: .trofeo
        }
    }

    var color: UInt32 {
        switch self {
        case .botones: 0xF2746A
        case .imagen: 0x5AA7E0
        case .sonido: 0xF6AB2F
        case .partidas: 0x35C4B4
        case .trucos: 0xE58BB5
        case .logros: 0xF2CB3A
        case .general: 0x85B650
        case .consolaDS: 0xB6A4F2
        case .online: 0x35C4B4
        case .creditos: 0xF6AB2F
        }
    }
}

/// Pestaña «Ajustes»: los grupos, y cada uno abre su página.
struct PaginaAjustes: View {
    let estilo: EstiloArte
    let colores: ColoresUI
    /// Va a la pestaña Aspecto
    let alConsola: () -> Void

    @State private var abierto: GrupoAjustes?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(T("Ajustes")).font(.system(size: 28, weight: .heavy, design: .rounded))
                titulo("Mientras juegas")
                fila(T("Consola"), T("Colores, estilo, pantallas y botones"), .paleta, 0x8B74D6, alConsola)
                grupos([.botones, .imagen, .sonido])
                titulo("Tus juegos")
                grupos([.partidas, .trucos, .logros])
                titulo("Avanzado")
                grupos([.general, .consolaDS, .online, .creditos])
            }
            .foregroundStyle(colores.texto)
            .padding(18)
        }
        .sheet(item: $abierto) { grupo in PaginaGrupo(grupo: grupo) }
    }

    private func titulo(_ texto: String) -> some View {
        Text(T(texto))
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(colores.tenue)
            .padding(.top, 8)
    }

    private func grupos(_ lista: [GrupoAjustes]) -> some View {
        ForEach(lista) { g in fila(g.nombre, g.resumen, g.icono, g.color) { abierto = g } }
    }

    private func fila(_ nombre: String, _ resumen: String, _ icono: IconoArte, _ color: UInt32, _ accion: @escaping () -> Void) -> some View {
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: accion) {
            HStack(spacing: 14) {
                if let dibujo = icono.imagen(estilo, color: color) {
                    Image(uiImage: dibujo).resizable().scaledToFit().frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(nombre).font(.system(size: 16, weight: .heavy, design: .rounded))
                    Text(resumen)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .heavy)).foregroundStyle(colores.tenue)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }
}

/// La página de un grupo de ajustes.
struct PaginaGrupo: View {
    let grupo: GrupoAjustes
    @AppStorage(Preferencias.tema) private var tema = TemaApp.sistema.rawValue
    @Environment(\.colorScheme) private var esquema
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 0) {
            HStack {
                Text(grupo.nombre).font(.system(size: 24, weight: .heavy, design: .rounded))
                Spacer()
                Button {
                    Vibracion.toque()
                    cerrar()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .heavy))
                        .frame(width: 46, height: 46)
                        .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
                        .background(RoundedRectangle(cornerRadius: 16).fill(colores.borde).offset(y: 3))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(T("Cerrar"))
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch grupo {
                    case .botones: AjustesBotones(colores: colores)
                    case .imagen: AjustesImagen(colores: colores)
                    case .sonido: AjustesSonido(colores: colores)
                    case .partidas: AjustesPartidas(colores: colores)
                    case .trucos: AjustesTrucos(colores: colores)
                    case .logros: AjustesLogros(colores: colores)
                    case .general: AjustesGeneral(colores: colores)
                    case .consolaDS:
                        TarjetaAjustesDS(colores: colores)
                        TarjetaDSi(colores: colores)
                    case .online: PaginaOnline(colores: colores)
                    case .creditos: PaginaCreditos(colores: colores)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(colores.texto)
        .tint(Tinta.amber)
        .background(colores.fondo.ignoresSafeArea())
        // Una hoja abierta no se entera sola del cambio de tema
        .preferredColorScheme(TemaApp(rawValue: tema)?.esquema)
    }
}

// MARK: - Mandos y botones

private struct AjustesBotones: View {
    let colores: ColoresUI
    @AppStorage(Vibracion.clave) private var vibracion = true
    @AppStorage(Preferencias.fuerzaVibracion) private var fuerza = Vibracion.fuerzaInicial
    @AppStorage("opacidadBotones") private var opacidad = 0.75
    @State private var asignando = false

    var body: some View {
        TarjetaAjuste("Vibración", "Vibra un poco al tocar los botones.", colores: colores) {
            Toggle(T("Vibrar al tocar"), isOn: $vibracion)
            if vibracion {
                HStack {
                    Text(T("Fuerza de vibración"))
                    Spacer()
                    Text("\(nivel(fuerza))").monospacedDigit()
                }
                // Diez niveles, como en Android. Vibra de muestra al pasar por cada uno
                Slider(value: Binding(get: { fuerza }, set: { nueva in
                    guard nivel(nueva) != nivel(fuerza) else { return }
                    fuerza = Double(nivel(nueva)) / 10
                    Vibracion.toque()
                }), in: 0.1...1, step: 0.1)
            }
        }
        TarjetaAjuste("Opacidad de los botones", "Así se ven los botones cuando juegas sin carcasa. Con carcasa se usan los suyos.", colores: colores) {
            Slider(value: $opacidad, in: 0.2...1)
        }
        TarjetaAjuste("Botones del mando en DS", "Elige qué hace cada botón de tu mando.", colores: colores) {
            BotonAjuste("Asignar los botones del mando", "gamecontroller.fill") { asignando = true }
        }
        .sheet(isPresented: $asignando) { PaginaBotonesMando() }
        TarjetaCopia(copia: .botones, titulo: "Copia de los botones",
                     texto: "Guarda en un archivo dónde has puesto los botones y su tamaño.", colores: colores)
    }

    private func nivel(_ fuerza: Double) -> Int { Int((fuerza * 10).rounded()) }
}

// MARK: - Imagen

private struct AjustesImagen: View {
    let colores: ColoresUI
    @AppStorage("graficos3ds") private var graficos = EmuGraficos.vulkan.rawValue
    @AppStorage(Preferencias.contador) private var contador = SitioContador.escondido.rawValue
    @State private var opciones: [Consola: OpcionesJuego] = [:]

    var body: some View {
        ForEach([Consola.tres, .psp]) { c in
            TarjetaAjuste(String(format: T("Calidad de la %@"), c.nombre), "Cuanto más alta, mejor se ve y más trabaja el móvil.", colores: colores) {
                SelectorCalidad(calidad: valor(c).calidad, recomendada: PotenciaMovil.calidad(c), colores: colores)
                if c == .tres { Toggle(isOn: valor(c).dibujos) { TextoDibujos(colores: colores) } }
                Toggle(isOn: valor(c).rapido) { TextoRapido(colores: colores) }
            }
        }
        TarjetaAjuste(String(format: T("Calidad de la %@"), Consola.ds.nombre), "Cuanto más alta, mejor se ve y más trabaja el móvil.", colores: colores) {
            SelectorImagenDS(opciones: valor(.ds), colores: colores)
        }
        ForEach([Consola.gba, .gb]) { c in
            TarjetaAjuste(String(format: T("Imagen de %@"), c.nombre), "Estos juegos tienen muy pocos píxeles. Así se amplían. «Original» los deja como son, sin mejoras.", colores: colores) {
                SelectorFiltro(filtro: valor(c).filtro, colores: colores)
            }
        }
        Text(T("Valen para los juegos nuevos. Cada juego recuerda lo que elijas en su menú de pausa."))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
        TarjetaAjuste("Contador de imágenes por segundo", colores: colores) {
            SelectorFichas(valor: $contador, opciones: SitioContador.allCases.map { ($0.rawValue, $0.nombre) }, colores: colores)
        }
        TarjetaAjuste("Imagen de emergencia",
                      "Solo si un juego sale en negro o con la imagen rota. Dibuja con el procesador en vez de con la gráfica, así que siempre va a tirones: no sirve para jugar, solo para comprobar que el juego arranca.",
                      colores: colores) {
            Toggle(T("Usar la imagen de emergencia"), isOn: Binding(
                get: { graficos == EmuGraficos.software.rawValue },
                set: { graficos = ($0 ? EmuGraficos.software : EmuGraficos.vulkan).rawValue }))
        }
    }

    private func valor(_ c: Consola) -> Binding<OpcionesJuego> {
        Binding(get: { opciones[c] ?? OpcionesJuego.de(c) },
                set: { nuevas in
                    opciones[c] = nuevas
                    OpcionesJuego.guardar(nuevas, consola: c)
                })
    }
}

struct TextoRapido: View {
    let colores: ColoresUI

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(T("Modo rápido"))
            Text(T("Va más fluido, con algún fallo pequeño en la imagen."))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
        }
    }
}

struct TextoDibujos: View {
    let colores: ColoresUI
    var consola: Consola = .tres

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(T("Mejorar los dibujos"))
            Text(consola == .ds
                ? T("Redibuja personajes, letras y menús sin escalones de píxel. Funciona desde ×2.")
                : T("Redibuja caras, letras y superficies con más detalle. Funciona desde ×2 y sin el modo rápido."))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
        }
    }
}

/// Calidad ×1 a ×4, con su explicación.
struct SelectorCalidad: View {
    @Binding var calidad: Int
    /// La que va bien en este móvil para esa consola
    let recomendada: Int
    let colores: ColoresUI

    private static let niveles: [(Int, String, String)] = [
        (1, "Ligera", "Como en la consola. La más rápida."),
        (2, "HD", "El doble de nítida."),
        (3, "Full HD", "Para móviles potentes."),
        (4, "Ultra", "Solo para los móviles más potentes."),
    ]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Self.niveles, id: \.0) { nivel in
                let elegida = calidad == nivel.0
                Button {
                    Vibracion.toque()
                    calidad = nivel.0
                } label: {
                    HStack(spacing: 10) {
                        Text("×\(nivel.0)").font(.system(size: 20, weight: .heavy, design: .rounded)).frame(width: 40, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(T(nivel.1)).font(.system(size: 15, weight: .heavy, design: .rounded))
                            if nivel.0 == recomendada {
                                Text(T("Recomendado para tu móvil")).font(.system(size: 12, weight: .heavy, design: .rounded))
                            }
                            Text(T(nivel.2)).font(.system(size: 12, weight: .semibold, design: .rounded)).opacity(0.8)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(elegida ? Tinta.ink : colores.texto)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 16).fill(elegida ? Tinta.amber : colores.borde.opacity(0.45)))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// La DS: el 3D en HD, los dibujos y, con la calidad de la consola, un filtro.
struct SelectorImagenDS: View {
    @Binding var opciones: OpcionesJuego
    let colores: ColoresUI

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SelectorCalidad(calidad: $opciones.calidadDS, recomendada: PotenciaMovil.calidad(.ds), colores: colores)
            Text(T("Mejora lo que el juego dibuja en 3D. Si un juego va lento o el móvil se calienta, bájala."))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $opciones.dibujos) { TextoDibujos(colores: colores, consola: .ds) }
            if opciones.calidadDS == 1 { SelectorFiltro(filtro: $opciones.filtro, colores: colores) }
        }
    }
}

/// Los cuatro filtros, de dos en dos. «Original» es la imagen de la consola sin tocar.
struct SelectorFiltro: View {
    @Binding var filtro: FiltroImagen
    let colores: ColoresUI

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(FiltroImagen.allCases) { f in boton(f) }
        }
    }

    private func boton(_ f: FiltroImagen) -> some View {
        let elegido = filtro == f
        return Button {
            Vibracion.toque()
            filtro = f
        } label: {
            Text(f.nombre)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(elegido ? Tinta.ink : colores.texto)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 14).fill(elegido ? Tinta.amber : colores.borde.opacity(0.45)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sonido

private struct AjustesSonido: View {
    let colores: ColoresUI
    @AppStorage(Preferencias.sonido) private var activo = true
    @AppStorage(Preferencias.volumen) private var volumen = 1.0
    @AppStorage(Preferencias.retraso) private var retraso = Retraso.medio.rawValue
    @AppStorage(Preferencias.interpolacion) private var interpolacion = "disabled"
    @AppStorage(Preferencias.microfono) private var microfono = Preferencias.microDelMovil
    @State private var sinPermiso = false

    var body: some View {
        TarjetaAjuste("Sonido", colores: colores) {
            Toggle(T("Activar sonido"), isOn: $activo)
            if activo {
                HStack {
                    Text(T("Volumen"))
                    Spacer()
                    Text("\(Int((volumen * 100).rounded())) %").foregroundStyle(colores.tenue)
                }
                Slider(value: $volumen, in: 0...1)
            }
        }
        TarjetaAjuste("Retraso del sonido", "Bajo va más al momento. Si oyes cortes, súbelo.", colores: colores) {
            SelectorFichas(valor: $retraso, opciones: Retraso.allCases.map { ($0.rawValue, $0.nombre) }, columnas: 3, colores: colores)
        }
        TarjetaAjuste("Sonido de la DS", "Suaviza el sonido de los juegos de DS.", colores: colores) {
            SelectorFichas(valor: $interpolacion, opciones: [("disabled", T("Ninguno")), ("linear", T("Lineal")),
                                                             ("cosine", T("Coseno")), ("cubic", T("Cúbico"))], colores: colores)
        }
        TarjetaAjuste("Micrófono de la DS", "Algunos juegos te piden soplar o hablar. Se enciende y se apaga en el menú de pausa.", colores: colores) {
            SelectorFichas(valor: $microfono, opciones: [("silence", T("Ninguno")), ("blow", T("Soplar")),
                                                         (Preferencias.microDelMovil, T("Micrófono del iPhone"))], colores: colores)
            .onChange(of: microfono) { _, nuevo in
                guard nuevo == Preferencias.microDelMovil else { return }
                Task {
                    // Sin permiso se queda en «Soplar», como en Android
                    if await !Preferencias.pedirMicro() {
                        microfono = "blow"
                        sinPermiso = true
                    }
                }
            }
            .preguntaMicro($sinPermiso)
        }
        Text(T("Estos ajustes se aplican al abrir un juego."))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
    }
}

// MARK: - Partidas

private struct AjustesPartidas: View {
    let colores: ColoresUI

    var body: some View {
        TarjetaAjuste("Tus partidas", "Se guardan en Archivos → En mi iPhone → emusoto → Partidas. Puedes copiarlas para tener una copia de seguridad.", colores: colores) {
            EmptyView()
        }
        BotonTraer(colores: colores)
        BotonTraer(colores: colores, paraCopias: true)
    }
}

// MARK: - Trucos

private struct AjustesTrucos: View {
    let colores: ColoresUI
    @AppStorage(Preferencias.trucos) private var activos = true
    @State private var eligiendo = false
    @State private var importando = false
    @State private var cuantos = BaseTrucos.cuantos
    @State private var aviso: String?

    var body: some View {
        TarjetaAjuste("Trucos", "En todas las consolas. Los de cada juego se ponen en su menú de pausa.", colores: colores) {
            Toggle(T("Habilitar trucos"), isOn: $activos)
        }
        TarjetaAjuste("Importar trucos", "Trae trucos de DS desde un archivo XML. Los que importaras antes se borran.", colores: colores) {
            if cuantos > 0 {
                Text(String(format: T("Juegos con trucos: %d"), cuantos)).foregroundStyle(colores.tenue)
            }
            if importando {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(T("Importando trucos…"))
                }
            } else {
                BotonAjuste("Elegir archivo", "square.and.arrow.down") { eligiendo = true }
                if cuantos > 0 {
                    BotonAjuste("Borrar los importados", "trash") {
                        BaseTrucos.borrar()
                        cuantos = 0
                    }
                }
            }
        }
        .fileImporter(isPresented: $eligiendo, allowedContentTypes: [.xml]) { resultado in
            switch resultado {
            case .success(let url): importar(url)
            case .failure(let error): aviso = error.localizedDescription
            }
        }
        .avisoSimple($aviso)
    }

    private func importar(_ url: URL) {
        importando = true
        Task {
            let resultado = await Task.detached(priority: .userInitiated) { Result { try BaseTrucos.importar(url) } }.value
            importando = false
            switch resultado {
            case .success(let n):
                cuantos = n
                aviso = String(format: T("Trucos importados. Juegos: %d"), n)
            case .failure(let error):
                aviso = error.localizedDescription
            }
        }
    }
}

// MARK: - General

private struct AjustesGeneral: View {
    let colores: ColoresUI
    @AppStorage(Preferencias.tema) private var tema = TemaApp.sistema.rawValue
    @AppStorage(Preferencias.velocidad) private var velocidad = 2.0
    @AppStorage(Preferencias.rebobinar) private var rebobinar = true
    @AppStorage(Preferencias.rebobinarCada) private var cada = 10
    @AppStorage(Preferencias.rebobinarDuracion) private var duracion = 60
    @AppStorage(Soplido.clave) private var soplido = true

    var body: some View {
        TarjetaAjuste("Tema", colores: colores) {
            SelectorFichas(valor: $tema, opciones: TemaApp.allCases.map { ($0.rawValue, $0.nombre) }, columnas: 3, colores: colores)
        }
        TarjetaAjuste("Idioma", "emusoto está en español, inglés, francés, italiano, portugués, ruso, indonesio y chino. Se cambia en los Ajustes del iPhone.", colores: colores) {
            BotonAjuste("Cambiar idioma", "globe") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        }
        TarjetaAjuste("Soplar el cartucho", "Al abrir un juego, limpia su cartucho soplando al micrófono. Si lo desactivas, el cartucho entra directamente en la consola.", colores: colores) {
            Toggle(T("Soplar antes de jugar"), isOn: $soplido)
        }
        TarjetaAjuste("Velocidad al acelerar", "Lo rápido que va el juego con el botón de acelerar. Si el móvil no llega, irá a lo que pueda.", colores: colores) {
            SelectorFichas(valor: $velocidad, opciones: Preferencias.velocidades.map { ($0, Preferencias.nombreVelocidad($0)) },
                           columnas: 3, colores: colores)
        }
        TarjetaAjuste("Rebobinar", "Vuelve unos segundos atrás cuando algo sale mal. En todas las consolas menos la 3DS. Gasta más memoria y batería.", colores: colores) {
            Toggle(T("Guardar momentos para volver atrás"), isOn: $rebobinar)
            if rebobinar {
                Stepper(value: $cada, in: 1...60) { Text(String(format: T("Guardar cada %d s"), cada)) }
                Stepper(value: $duracion, in: 10...300, step: 10) { Text(String(format: T("Recordar los últimos %d s"), duracion)) }
            }
        }
        TarjetaCopia(copia: .ajustes, titulo: "Copia de los ajustes",
                     texto: "Guarda tus ajustes en un archivo para recuperarlos o llevarlos a otro iPhone. No incluye los juegos, las partidas ni la foto de fondo.", colores: colores)
        if FileManager.default.fileExists(atPath: Juegos.registro.path) {
            TarjetaAjuste("Si algo falla", "Manda el registro de la última partida para saber qué pasó.", colores: colores) {
                ShareLink(item: Juegos.registro) { Label(T("Enviar el registro"), systemImage: "doc.text") }
            }
        }
    }
}

// MARK: - Piezas

/// Un botón ámbar con icono dentro de una tarjeta de ajustes.
struct BotonAjuste: View {
    let texto: String
    let icono: String
    let accion: () -> Void

    init(_ texto: String, _ icono: String, accion: @escaping () -> Void) {
        self.texto = texto
        self.icono = icono
        self.accion = accion
    }

    var body: some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            Label(T(texto), systemImage: icono)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Tinta.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Tinta.amber))
        }
        .buttonStyle(.plain)
    }
}

/// Guardar y recuperar una copia en un archivo.
private struct TarjetaCopia: View {
    let copia: CopiaAjustes
    let titulo: String
    let texto: String
    let colores: ColoresUI
    @State private var archivo: ArchivoCopia?
    @State private var guardando = false
    @State private var abriendo = false
    @State private var aviso: String?

    var body: some View {
        TarjetaAjuste(titulo, texto, colores: colores) {
            HStack(spacing: 8) {
                BotonAjuste("Guardar copia", "square.and.arrow.up") {
                    archivo = copia.crear()
                    guardando = true
                }
                .fileExporter(isPresented: $guardando, document: archivo, contentType: .propertyList,
                              defaultFilename: copia.nombreArchivo) { resultado in
                    switch resultado {
                    case .success: aviso = T("Copia guardada.")
                    case .failure(let error): aviso = error.localizedDescription
                    }
                }
                BotonAjuste("Recuperar", "arrow.counterclockwise") { abriendo = true }
                    .fileImporter(isPresented: $abriendo, allowedContentTypes: [.propertyList, .xmlPropertyList, .xml]) { resultado in
                        do {
                            try copia.restaurar(resultado.get())
                            aviso = T("Copia recuperada.")
                        } catch {
                            aviso = error.localizedDescription
                        }
                    }
            }
        }
        .avisoSimple($aviso)
    }
}

extension View {
    /// Un aviso con un solo botón; se cierra al ponerlo a nil.
    func avisoSimple(_ texto: Binding<String?>) -> some View {
        alert(T("Aviso"), isPresented: Binding(get: { texto.wrappedValue != nil }, set: { if !$0 { texto.wrappedValue = nil } })) {
            Button(T("Vale"), role: .cancel) {}
        } message: {
            Text(texto.wrappedValue ?? "")
        }
    }
}
