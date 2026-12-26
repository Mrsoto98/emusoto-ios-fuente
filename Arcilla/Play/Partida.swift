import SwiftUI
import UIKit

// MARK: - Dónde va cada cosa

/// Todo lo que hay en la pantalla de juego, en puntos de la pantalla entera.
struct Escena: Equatable {
    var tumbado = false
    var colocacion = Colocacion()
    /// Con carcasa: el dibujo y sus botones. Sin carcasa: nil
    var carcasa: PlanCarcasa?
    /// Sin carcasa: dónde van los botones dibujados por la app
    var mandos = CGRect.zero
    /// Con carcasa: los botones que no vienen en el dibujo
    var extras: [ExtraCarcasa: CGRect] = [:]
    /// El sitio que queda libre para los botones pequeños
    var utiles = CGRect.zero
    /// Dónde está cada botón pequeño
    var pequenos: [BotonPequeno: CGRect] = [:]
    /// Con carcasa: dónde está «emesoto.es»
    var nombre: CGRect?
    /// Si queda algún sitio donde no choque con nada
    var cabeElNombre = true

    init() {}

    /// Todo en su sitio, con lo que la persona haya movido a mano.
    init(tamano: CGSize, seguro: EdgeInsets, modo: ModoPantallas, dibujo: DibujoCarcasa?, cambiadas: Bool,
         consola: Consola, ajustes: [String: AjusteMando], soloJuego: Bool = false) {
        self.init(tamano: tamano, seguro: seguro, modo: modo, dibujo: dibujo, cambiadas: cambiadas, forma: consola.forma, soloJuego: soloJuego)
        ajustar(ajustes, consola: consola, modo: modo, cambiadas: cambiadas, vista: tamano, dibujo: dibujo, seguro: seguro)
    }

    init(tamano: CGSize, seguro: EdgeInsets, modo: ModoPantallas, dibujo: DibujoCarcasa?, cambiadas: Bool,
         forma: FormaPantallas = .tres, soloJuego: Bool = false) {
        let w = tamano.width
        let h = tamano.height
        tumbado = w > h
        if let dibujo {
            var plan = PlanCarcasa(dibujo: dibujo, vista: tamano, cambiadas: cambiadas, seguro: seguro, modo: modo, forma: forma)
            plan.subirBotones(vista: tamano, seguro: seguro)
            plan.apartarDeCamara(vista: tamano, seguro: seguro, consola: dibujo.consola)
            carcasa = plan
            colocacion = plan.colocacion
            utiles = plan.libre
            return
        }
        let proporcion = Pantallas3DS.proporcion(tumbado: tumbado, modo: modo, forma: forma)
        if !tumbado {
            // Vertical: el juego arriba y los botones debajo
            var ancho = w
            var alto = ancho / proporcion
            if alto > h * 0.62 {
                alto = h * 0.62
                ancho = alto * proporcion
            }
            let zona = CGRect(x: (w - ancho) / 2, y: seguro.top + 12, width: ancho, height: alto)
            colocacion = Pantallas3DS.colocar(en: zona, tumbado: false, modo: modo, cambiadas: cambiadas, forma: forma)
            let fondo = colocacion.trozos.map(\.destino.maxY).max() ?? zona.maxY
            mandos = CGRect(x: seguro.leading, y: fondo + 4, width: w - seguro.leading - seguro.trailing,
                            height: max(0, h - fondo - 4 - seguro.bottom))
            utiles = CGRect(x: w - seguro.trailing - 132, y: max(seguro.top - 40, 4), width: 128, height: 36)
        } else {
            // Horizontal: columnas de botones a los lados y el juego en medio
            // Con un mando no hacen falta: el juego se queda con todo
            let columna: CGFloat = soloJuego ? 0 : 140
            let caja = CGRect(x: seguro.leading + columna, y: 6,
                              width: max(0, w - seguro.leading - seguro.trailing - columna * 2), height: h - 12)
            var zona = Pantallas3DS.encajar(caja, proporcion)
            // Con «Grande arriba» la pantalla pequeña va pegada arriba, como en la DS
            if modo == .grandeArriba { zona.origin.y = caja.minY }
            colocacion = Pantallas3DS.colocar(en: zona, tumbado: true, modo: modo, cambiadas: cambiadas, forma: forma)
            mandos = CGRect(x: seguro.leading, y: 0, width: w - seguro.leading - seguro.trailing, height: h)
            utiles = CGRect(x: caja.midX - 84, y: h - 44, width: 168, height: 36)
            if soloJuego {
                // En la esquina, donde menos tapa
                utiles = CGRect(x: w - seguro.trailing - 132, y: 6, width: 128, height: 36)
            } else if modo == .grandeArriba, let pequena = colocacion.trozos.last?.destino, colocacion.trozos.count == 2 {
                // Debajo de la pantalla pequeña queda sitio libre
                let ancho = max(128, min(168, pequena.width))
                utiles = CGRect(x: pequena.midX - ancho / 2, y: pequena.maxY + 12, width: ancho, height: 36)
            }
        }
    }
}

// MARK: - Vista de Metal donde dibuja Vulkan

final class PantallaMetal: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var capaMetal: CAMetalLayer { layer as! CAMetalLayer }
    var alEstarLista: ((CAMetalLayer) -> Void)?
    private var avisada = false
    /// La de la partida que se está jugando
    private(set) static weak var actual: PantallaMetal?

    /// Solo el juego, sin lo que haya encima. `zona`: en puntos de esta vista
    func foto(de zona: CGRect) -> UIImage? {
        guard window != nil, zona.width >= 1, zona.height >= 1 else { return nil }
        let formato = UIGraphicsImageRendererFormat()
        // Con menos, las letras no se leen bien; con más, se tarda demasiado
        formato.scale = min(max(800 / zona.width, 1), 2)
        formato.opaque = true
        return UIGraphicsImageRenderer(size: zona.size, format: formato).image { _ in
            drawHierarchy(in: CGRect(x: -zona.minX, y: -zona.minY, width: bounds.width, height: bounds.height), afterScreenUpdates: false)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        Self.actual = self
        backgroundColor = .black
        isOpaque = true
        isUserInteractionEnabled = false
        capaMetal.pixelFormat = .bgra8Unorm
        capaMetal.isOpaque = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Al girar la vista cambia de tamaño sin crearse otra vez: hay que avisar al dibujo del tamaño nuevo
        let escala = window?.screen.scale ?? UIScreen.main.scale
        capaMetal.contentsScale = escala
        capaMetal.drawableSize = CGSize(width: bounds.width * escala, height: bounds.height * escala)
        EmuCore.shared.vistaCambiada()
        if !avisada, window != nil, bounds.width > 0, bounds.height > 0 {
            avisada = true
            alEstarLista?(capaMetal)
        }
    }
}

struct VistaMetal: UIViewRepresentable {
    let alEstarLista: (CAMetalLayer) -> Void

    func makeUIView(context: Context) -> PantallaMetal {
        let vista = PantallaMetal(frame: .zero)
        vista.alEstarLista = alEstarLista
        return vista
    }

    func updateUIView(_ uiView: PantallaMetal, context: Context) {}
}

// MARK: - Partida

struct Partida: View {
    /// nil: solo para ver y cambiar la consola, sin juego
    let juego: Juego?
    let consola: Consola
    let graficos: EmuGraficos
    /// El juego se abre con la DSi, que no tiene momentos guardados (ni «Seguir», ni rebobinar) ni salas
    private let enDSi: Bool
    /// Empieza con el editor de la consola abierto
    var editando = false
    /// Vuelve directamente a donde se dejó, sin preguntar
    let continuar: Bool
    /// Solo la consola, para sacarle una foto: ni juego ni nada que se mueva
    private var quieta = false
    let alSalir: () -> Void

    @AppStorage private var modoV: String
    @AppStorage private var modoH: String
    @AppStorage private var tema: String
    /// La de arriba en el sitio de la táctil y al revés
    @AppStorage private var cambiadas: Bool

    init(juego: Juego?, consola: Consola? = nil, graficos: EmuGraficos, editando: Bool = false,
         continuar: Bool = false, alSalir: @escaping () -> Void) {
        let c = consola ?? juego?.consola ?? .tres
        self.juego = juego
        self.consola = c
        self.graficos = c.conGPU ? graficos : .software
        enDSi = juego.map(DSi.usa) ?? false
        self.editando = editando
        self.continuar = continuar
        self.alSalir = alSalir
        _modoV = AppStorage(wrappedValue: c.modoVertical.rawValue, c.claveModoV)
        _modoH = AppStorage(wrappedValue: c.modoHorizontal.rawValue, c.claveModoH)
        let claveTema = CarcasaJuego.claveTema(juego, consola: c)
        _tema = AppStorage(wrappedValue: Consola.temaInicial, claveTema)
        _pestanaEditor = State(initialValue: .primera(tema: UserDefaults.standard.string(forKey: claveTema) ?? Consola.temaInicial))
        _cambiadas = AppStorage(wrappedValue: false, c.claveCambiadas)
        _colorId = AppStorage(ClavesAspecto.color, de: c)
        _estiloId = AppStorage(ClavesAspecto.estilo, de: c)
        _opacidad = AppStorage(ClavesAspecto.opacidad, de: c)
        _dibujoId = AppStorage(ClavesAspecto.dibujo, de: c)
        _fotoFondo = AppStorage(FotoFondo.clave, de: c)
        _materialId = AppStorage(MaterialCarcasa.clave, de: c)
        _paletaId = AppStorage(PaletaBotones.clave, de: c)
        _tipoBotones = AppStorage(TipoBotones.clave, de: c)
        _tamanoBotones = AppStorage(ClavesAspecto.tamano, de: c)
        _ladoCambiado = AppStorage(ClavesAspecto.lado, de: c)
        _sala = StateObject(wrappedValue: SalaJuego(consola: c))
        _opciones = State(initialValue: juego.map(OpcionesJuego.de) ?? OpcionesJuego.de(c))
        _ocultos = State(initialValue: BotonesSinUsar.ocultos(juego))
    }

    /// La consola tal como se verá al empezar ese juego, para la animación de soplar el cartucho (Soplido.swift).
    init(quieta juego: Juego, tamano: CGSize) {
        self.init(juego: juego, graficos: .software, alSalir: {})
        quieta = true
        _tamano = State(initialValue: tamano)
        _escena = State(initialValue: Escena(tamano: tamano, seguro: margenes(), modo: modo, dibujo: dibujoCarcasa, cambiadas: cambiadas,
                                             consola: consola, ajustes: soloJuego ? [:] : ajustes, soloJuego: soloJuego))
    }

    /// Dónde sale cada pantalla del juego
    var sitiosJuego: [CGRect] { escena.colocacion.trozos.map(\.destino) }

    @AppStorage private var colorId: String
    @AppStorage private var estiloId: String
    @AppStorage private var opacidad: Double
    @AppStorage private var dibujoId: String
    @AppStorage private var fotoFondo: Double
    @AppStorage private var materialId: String
    @AppStorage private var paletaId: String
    @AppStorage private var tipoBotones: String
    @AppStorage("mandosV") private var datosV = Data()
    @AppStorage("mandosH") private var datosH = Data()
    @AppStorage private var tamanoBotones: Double
    @AppStorage private var ladoCambiado: Bool
    @AppStorage(GiroPantalla.clave) private var giro = GiroPantalla.automatica.rawValue
    @AppStorage(BotonesCarcasa.claveCambios) private var cambiosBotones = 0
    @AppStorage(BordeCarcasa.claveCambios) private var cambiosMarco = 0
    /// Lo que se está arrastrando ahora, sin guardar
    @State private var provisional: [String: AjusteMando]?
    @State private var pestanaEditor: EditorConsola.Pestana

    @Environment(\.scenePhase) private var fase
    @State private var tamano = CGSize.zero
    @State private var escena = Escena()
    @State private var ips: Double = 0
    @State private var empezado = false
    @State private var cerrando = false
    @State private var error: String?
    /// Dónde dibuja el juego, desde que la vista está lista
    @State private var capa: CAMetalLayer?
    /// Lo que hay que contestar antes de encender el juego
    @State private var pregunta: Pregunta?
    /// Se está volviendo a donde se dejó: todavía no se puede guardar encima
    @State private var volviendo = false
    /// La pantalla del juego justo antes de salir de la app
    @State private var fotoPausa: UIImage?

    enum Pregunta { case calidad, seguir }
    @State private var acelerado = false
    @State private var silenciado = Preferencias.estaSilenciado
    @State private var menu = false
    @State private var editor = false
    /// true: eligiendo dónde guardar; false: qué cargar
    @State private var ranuras: Bool?
    /// Dentro del menú: volver atrás o trucos
    @State private var subpanel: Subpanel?

    enum Subpanel { case rebobinar, trucos, logros, sinMandar, calidad, juntos, camara, sinUsar, traduciendo }
    /// Calidad, filtro y modo rápido de este juego
    @State private var opciones: OpcionesJuego
    @State private var ocultos: Set<BotonesSinUsar.Boton>
    @State private var microEncendido = false
    @State private var sinPermisoMicro = false
    /// Tiempo jugado de verdad (sin pausas), para el historial y para preguntar por los botones sin usar
    @State private var jugado: TimeInterval = 0
    /// La parte de `jugado` que ya está en el historial
    @State private var apuntado: TimeInterval = 0
    private let reloj = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
    @AppStorage(Preferencias.contador) private var contador = SitioContador.escondido.rawValue
    @Environment(\.colorScheme) private var esquema
    @State private var foto: UIImage?
    @StateObject private var traductor = TraductorEnVivo()
    @StateObject private var sala: SalaJuego
    @StateObject private var logros = AvisosLogros()
    @StateObject private var camara = CamaraJuego()
    /// Modo Hardcore de RetroAchievements en esta partida: no se puede volver atrás ni hacer trucos
    @State private var duro = false
    @State private var aviso: String?
    @State private var colocando = false
    @ObservedObject private var mando = MandoFisico.shared
    @ObservedObject private var descargas = DescargasCarcasas.shared

    private var color: ColorCarcasa { ColorCarcasa.de(colorId) }

    private var tumbado: Bool { tamano.width > tamano.height }

    private var modo: ModoPantallas {
        ModoPantallas(rawValue: tumbado ? modoH : modoV) ?? (tumbado ? consola.modoHorizontal : consola.modoVertical)
    }

    private var pantalla: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.black
                capaJuego(geo.size)
                capaConsola(geo.size)
                if let tactil = escena.colocacion.tactil {
                    ZonaTactil(destino: tactil, forma: consola.forma)
                }
                capaBotones(geo.size)
                medidor
                if menu { capaMenu(geo.size) }
                capaAviso(geo.size)
                CapaLogros(avisos: logros, vista: geo.size, margenes: margenes())
                if colocando {
                    Colocador(piezas: piezasMovibles, vista: geo.size, margenes: margenes(), ajustes: ajustes,
                              alMover: { if escena(con: $0).cabeElNombre { provisional = $0 } }, alGuardar: guardarColocado,
                              alCambiar: consola.unica ? nil : { cambiadas.toggle() }) {
                        provisional = nil
                        colocando = false
                        // Sin juego se vuelve al editor, que es de donde se venía
                        if juego == nil { editor = true }
                    }
                }
                if editor {
                    panelEditor(geo.size)
                }
                if (!empezado || cerrando || error != nil), let juego { capaEspera(geo.size, juego) }
            }
            .onAppear { tamano = geo.size; colocar() }
            .onChange(of: geo.size) { _, nuevo in tamano = nuevo; colocar() }
            // De un lado al otro el tamaño no cambia, pero la cámara sí. La ventana lo dice cuando acaba de girar
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    colocar()
                }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        // Al colocar, el primer toque de abajo es para la app y no para cerrarla. Con la barra de inicio escondida iOS no hace caso
        .persistentSystemOverlays(colocando ? .automatic : .hidden)
        .defersSystemGestures(on: colocando ? .bottom : [])
        .onChange(of: cambiadas) { _, _ in colocar() }
        .onChange(of: modoV) { _, _ in colocar() }
        .onChange(of: modoH) { _, _ in colocar() }
        .onChange(of: tema) { _, _ in colocar() }
        .onChange(of: descargas.terminadas) { _, _ in colocar() }
        .task(id: tema) { await descargas.traer(tema) }
        .onChange(of: provisional) { _, _ in colocar() }
        .onChange(of: datosV) { _, _ in colocar() }
        .onChange(of: datosH) { _, _ in colocar() }
    }

    /// Todo lo que se pulsa y el borde de la carcasa.
    @ViewBuilder
    private func capaBotones(_ vista: CGSize) -> some View {
        if let carcasa = escena.carcasa {
            MandosCarcasa(teclas: carcasa.teclas.filter { !carcasa.ocultas.contains($0.key) }, imagen: imagenBotones(carcasa),
                          lienzo: carcasa.imagen, lienzos: carcasa.lienzos,
                          extras: escena.extras, consola: consola, ocultos: ocultos,
                          dibujo: dibujoCarcasa, carcasaEntera: carcasaEntera(carcasa),
                          modo: modo, ajustes: ajustes,
                          colocando: colocando, alMenu: abrirMenu)
            // Debajo del borde, para esconderse en él como los de la carcasa
            pequenos
            if let dibujo = dibujoCarcasa, conMarco(dibujo) {
                BordeEncima(plan: carcasa, dibujo: dibujo, pintura: pintura, tamano: vista)
            }
        } else if !mando.conectado || colocando {
            mandos
                .opacity(colocando ? 1 : opacidad)
                .id("\(estiloId)-\(colorId)")
        }
        if escena.carcasa == nil { pequenos }
    }

    private var fotoQuieta: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            capaConsola(tamano)
            capaBotones(tamano)
        }
        .frame(width: tamano.width, height: tamano.height)
        .ignoresSafeArea()
    }

    private var pantallaConPausas: some View {
        pantalla
        .onChange(of: giro) { _, _ in DelegadoApp.permitir(GiroPantalla.elegido.mascara) }
        .onChange(of: editor) { _, abierto in
            EmuCore.shared.pausar(abierto || menu || colocando)
            colocar()
        }
        .onChange(of: menu) { _, abierto in EmuCore.shared.pausar(abierto || editor || colocando) }
        .onChange(of: colocando) { _, si in
            EmuCore.shared.pausar(si || editor || menu)
            colocar()
        }
        .onAppear { if editando { editor = true } }
        .onChange(of: viendoJuego) { _, si in traductor.jugando = si }
        .onChange(of: opciones) { _, nuevas in
            guard let juego else { return }
            OpcionesJuego.guardar(nuevas, juego: juego)
            EmuCore.shared.filtro = nuevas.filtroMotor(consola)
            if consola == .tres { EmuCore.shared.cambiarOpciones(Preferencias.imagenDe3DS(nuevas)) }
            if consola == .ds { EmuCore.shared.cambiarOpciones(Preferencias.imagenDeDS(nuevas)) }
        }
    }

    var body: some View {
        if quieta { fotoQuieta } else { partida }
    }

    private var partida: some View {
        pantallaConPausas
        .onReceive(reloj) { _ in contarJugado() }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            DelegadoApp.permitir(GiroPantalla.elegido.mascara)
            let core = EmuCore.shared
            core.alEmpezar = {
                empezado = true
                if volviendo { volverAlMomento() }
            }
            core.alMedir = { ips = $0 }
            core.alFallar = { error = $0 }
            if consola == .psp {
                core.alFotografiar = {
                    guard !menu, !editor, !colocando, let zona = escena.colocacion.trozos.first?.destino else { return nil }
                    return Momentos.foto(de: zona)
                }
            }
            core.alMarcoSoftware = { VistaSoftware.mostrar($0) }
            if consola == .ds { logros.escuchar() }
            traductor.pantallas = { pantallasParaTraducir() }
            traductor.alFallar = { texto in
                avisar(texto, segundos: 4)
                if subpanel == .traduciendo { cerrarMenu() }
            }
            mando.alMenu = { abrirMenu() }
            mando.alAcelerar = { if !menu && !editor { cambiarVelocidad() } }
            if juego != nil {
                mando.empezar(consola)
                mando.alFuncion = { hacer($0) }
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            DelegadoApp.permitir(.allButUpsideDown)
            traductor.parar()
            traductor.pantallas = nil
            sala.cerrar()
            camara.cerrar()
            logros.parar()
            let core = EmuCore.shared
            core.alEmpezar = nil
            core.alMedir = nil
            core.alFallar = nil
            core.alFotografiar = nil
            core.alMarcoSoftware = nil
            mando.alMenu = nil
            mando.alAcelerar = nil
            mando.acabar()
        }
        .onChange(of: mando.conectado) { _, si in
            avisar(T(si ? "Mando conectado" : "Mando desconectado"))
            colocar()
            // Sin mando no se puede seguir jugando: se para, como en Android
            if !si, viendoJuego { abrirMenu() }
        }
        .onChange(of: fase) { _, nueva in
            EmuCore.shared.appVisible(nueva != .background)
            EmuCore.shared.pausar(nueva != .active || menu || editor || colocando)
            if nueva == .inactive {
                apuntarJugado()
                fotoPausa = menu ? foto : escena.colocacion.trozos.first.flatMap { Momentos.foto(de: $0.destino) }
                // Necesitan la GPU, que iOS no deja usar cuando la app ya no se ve: se guardan al empezar a irse
                if consola.conGPU { guardarAlIrse() }
            } else if nueva == .background, !consola.conGPU {
                guardarAlIrse()
            }
        }
        .environment(\.botonesCarcasa, botonesCarcasa)
        .environment(\.aspectoConsola, AspectoConsola(color: color, estilo: EstiloArte(rawValue: estiloId) ?? .clay))
        .preguntaMicro($sinPermisoMicro)
    }

    /// El juego y, encima, sus traducciones.
    @ViewBuilder
    private func capaJuego(_ vista: CGSize) -> some View {
        VistaMetal { capa in arrancar(capa) }
        if graficos == .software && juego != nil {
            VistaSoftware(trozos: escena.colocacion.trozos)
                .frame(width: vista.width, height: vista.height)
        }
        ForEach(Array(escena.colocacion.trozos.enumerated()), id: \.offset) { _, t in
            if let puestos = traductor.puestos.first(where: { $0.origen == t.origen }), !puestos.rotulos.isEmpty {
                VistaRotulos(rotulos: puestos.rotulos, zona: t.destino)
                    .frame(width: vista.width, height: vista.height)
                    .allowsHitTesting(false)
            }
        }
        if juego == nil {
            // Vista previa sin juego: las pantallas en gris oscuro
            ForEach(Array(escena.colocacion.trozos.enumerated()), id: \.offset) { _, t in
                Color(hex: 0x2A2440).frame(width: t.destino.width, height: t.destino.height)
                    .offset(x: t.destino.minX, y: t.destino.minY)
            }
        }
    }

    /// La carcasa o, sin ella, el fondo.
    @ViewBuilder
    private func capaConsola(_ vista: CGSize) -> some View {
        if let carcasa = escena.carcasa {
            if let dibujo = dibujoCarcasa, dibujo.esBasica {
                BasicaEncima(plan: carcasa, dibujo: dibujo, pintura: pintura, tamano: vista, colocando: colocando)
            } else if let dibujo = dibujoCarcasa {
                DibujoEncima(plan: carcasa, dibujo: dibujo, tamano: vista, colocando: colocando)
            }
            if let nombre = escena.nombre, let dibujo = dibujoCarcasa { NombreEncima(sitio: nombre, tema: dibujo.tema) }
        } else {
            // Sin carcasa: el color de la consola alrededor de las pantallas
            FondoConsola(color: color, dibujo: DibujoFondo(rawValue: dibujoId) ?? .lisa,
                         pantallas: escena.colocacion.trozos.map(\.destino),
                         foto: FotoFondo.imagen(fotoFondo))
                .frame(width: vista.width, height: vista.height)
                .mask(Recortada(agujeros: escena.colocacion.trozos.map(\.destino)).fill(style: FillStyle(eoFill: true)))
                .allowsHitTesting(false)
        }
    }

    /// El menú de pausa y lo que se abre desde él.
    @ViewBuilder
    private func capaMenu(_ vista: CGSize) -> some View {
        Color.black.opacity(0.55)
            .frame(width: vista.width, height: vista.height)
            // Escribiendo, el primer toque fuera solo cierra el teclado: cerrar el menú perdería lo escrito
            .onTapGesture { if Teclado.comun.alto > 0 { Teclado.cerrar() } else { cerrarMenu() } }
        if let panel = subpanel, let juego {
            Group {
                if panel == .rebobinar {
                    PanelRebobinar { m in
                        EmuCore.shared.rebobinarA(m) { bien in avisar(T(bien ? "Has vuelto atrás" : "No se pudo volver atrás")) }
                        cerrarMenu()
                    } alVolver: { subpanel = nil }
                } else if panel == .trucos {
                    PanelTrucos(juego: juego) { subpanel = nil }
                } else if panel == .logros {
                    PanelLogros(duro: duro) { subpanel = nil }
                } else if panel == .sinMandar {
                    preguntaSinMandar
                } else if panel == .calidad {
                    PanelCalidad(juego: juego, opciones: $opciones, hayOcultos: !ocultos.isEmpty,
                                 alMostrarBotones: {
                                     BotonesSinUsar.mostrarTodos(juego)
                                     ocultos = []
                                     cerrarMenu()
                                 }, alVolver: { subpanel = nil })
                } else if panel == .juntos {
                    PanelJugarJuntos(sala: sala, alJugar: cerrarMenu) { subpanel = nil }
                } else if panel == .camara {
                    PanelCamara(camara: camara, alJugar: cerrarMenu) { subpanel = nil }
                } else if panel == .traduciendo {
                    PanelTraduciendo(traductor: traductor, conGPU: consola.conGPU, alJugar: cerrarMenu) {
                        traductor.parar()
                        cerrarMenu()
                    }
                } else {
                    preguntaSinUsar(juego)
                }
            }
            .padding(16)
            .frame(width: vista.width, height: vista.height)
        } else if let guardando = ranuras, let juego {
            PanelRanuras(juego: juego, guardando: guardando) { r in
                elegir(r, guardando: guardando)
            } alVolver: {
                ranuras = nil
            }
            .padding(16)
            .frame(width: vista.width, height: vista.height)
        } else {
        MenuJuego(titulo: juego?.nombre ?? consola.nombre, consola: consola, tumbado: tumbado, acelerado: acelerado, silenciado: silenciado,
                  conMicro: consola == .ds && Preferencias.conMicrofono, microEncendido: microEncendido, camaraEncendida: camara.fuente != .nada,
                  conMomentos: !enDSi, conLogros: logros.hayLogros, accion: elegirDelMenu)
        .padding(14)
        .frame(width: vista.width, height: vista.height)
        }
    }

    @ViewBuilder
    private func capaAviso(_ vista: CGSize) -> some View {
        if let aviso {
            Text(aviso)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Tinta.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20).fill(Tinta.amber))
                .padding(.horizontal, 24)
                .frame(width: vista.width)
                .offset(y: vista.height * 0.42)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    /// Lo que se ve mientras no se juega: preguntas de antes de empezar, el arranque, un fallo o el guardado al salir.
    private func capaEspera(_ vista: CGSize, _ juego: Juego) -> some View {
        let colores = ColoresUI(esquema)
        let estilo = EstiloArte(rawValue: estiloId) ?? .clay
        return Group {
            if cerrando {
                MensajeArcilla(titulo: "Guardando…", texto: T("Tarda un momento. No cierres la app todavía."), postura: .fix, colores: colores,
                               principal: nil, extra: AnyView(BarraProgreso(colores: colores)))
                    .ventanaArcilla(estilo, esquema)
            } else if let error {
                MensajeArcilla(titulo: "Este juego no se ha podido abrir", texto: T(error), postura: .sad, colores: colores,
                               principal: ("Salir", salir))
                    .ventanaArcilla(estilo, esquema)
            } else if pregunta == .calidad {
                PrimeraCalidad(consola: consola, opciones: $opciones, colores: colores, alSalir: salir) {
                    OpcionesJuego.guardar(opciones, juego: juego)
                    preparar(juego)
                }
                .ventanaArcilla(estilo, esquema)
            } else if pregunta == .seguir {
                MensajeArcilla(titulo: juego.nombre, texto: T("¿Seguimos justo donde lo dejaste?"), postura: .play, colores: colores,
                               principal: ("Seguir", { encender(juego, volviendo: true) }),
                               secundario: ("Empezar desde el principio", { encender(juego, volviendo: false) }),
                               extra: AnyView(botonSalir(colores)))
                    .ventanaArcilla(estilo, esquema)
            } else {
                MensajeArcilla(titulo: "Encendiendo…", texto: T(consola.conGPU ? "La primera vez puede tardar un poco." : "Un segundo."),
                               postura: .run, colores: colores, principal: ("Cancelar", salir),
                               extra: consola.conGPU ? AnyView(BarraProgreso(colores: colores)) : nil)
                    .ventanaArcilla(estilo, esquema)
            }
        }
        .padding(14)
        .frame(width: vista.width, height: vista.height)
        .background(Color.black.opacity(0.55))
    }

    /// En el iPhone no hay botón de atrás para arrepentirse.
    private func botonSalir(_ colores: ColoresUI) -> some View {
        Button {
            Vibracion.toque()
            salir()
        } label: {
            Text(T("Salir"))
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(colores.tenue)
                .frame(minWidth: 88, minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Mientras se descarga la carcasa elegida, se juega con la básica
    private var temaPuesto: String { DescargasCarcasas.lista(tema) ? tema : Carcasas.basica }

    /// Con un mando no hacen falta la carcasa ni sus botones: el juego ocupa toda la pantalla, como en Android
    private var soloJuego: Bool { mando.conectado && juego != nil && !editor && !colocando }

    private var dibujoCarcasa: DibujoCarcasa? {
        soloJuego ? nil : Carcasas.dibujo(tema: temaPuesto, tumbado: tumbado, modo: modo, consola: consola, cambiadas: cambiadas)
    }

    /// Si el usuario quiere el marco con brillo en esa carcasa
    private func conMarco(_ dibujo: DibujoCarcasa) -> Bool {
        // Sin leerlo, ponerlo o quitarlo en el editor no volvería a pintar la partida
        _ = cambiosMarco
        return BordeCarcasa.puesto(dibujo.tema)
    }

    /// Los de la app, a juego con la carcasa
    private var botonesCarcasa: BotonesCarcasa? {
        // Sin leerlo, elegir otros en el editor no volvería a pintar la partida
        _ = cambiosBotones
        guard escena.carcasa != nil else { return nil }
        if let dibujo = dibujoCarcasa, dibujo.esBasica {
            return BotonesCarcasa(tema: temaPuesto, estilo: 1, basica: pintura)
        }
        return BotonesCarcasa.de(BotonesCarcasa.hoja(temaPuesto, consola))
    }

    private var archivoCarcasa: String { dibujoCarcasa?.clave ?? "" }

    /// Los colores de la consola básica
    private var pintura: PinturaCarcasa {
        PinturaCarcasa(color: color, paleta: PaletaBotones(rawValue: paletaId) ?? .candy, material: MaterialCarcasa(rawValue: materialId) ?? .plastic,
                       dibujo: DibujoFondo(rawValue: dibujoId) ?? .lisa, estilo: EstiloArte(rawValue: estiloId) ?? .clay, foto: fotoFondo,
                       botones: TipoBotones(rawValue: tipoBotones) ?? .rubber)
    }

    /// De dónde se recortan los botones al pulsarlos
    private func imagenBotones(_ plan: PlanCarcasa) -> UIImage? {
        guard let dibujo = dibujoCarcasa, dibujo.esBasica else { return Arte.imagen(archivoCarcasa, carpeta: "Carcasas") }
        return ConsolaBasica.carcasa(dibujo, pintura, soloBotones: plan.movida)
    }

    /// Al mover algo en la básica, de `imagenBotones` salen los botones sin plástico: aquí va con él, para lo que hay debajo de la cruceta
    private func carcasaEntera(_ plan: PlanCarcasa) -> UIImage? {
        guard plan.movida, let dibujo = dibujoCarcasa, dibujo.esBasica else { return nil }
        return ConsolaBasica.carcasa(dibujo, pintura)
    }

    /// Acelerar, cambiar pantallas, silenciar y menú (como en Android), cada uno donde se haya dejado.
    private var pequenos: some View {
        let con = escena.carcasa != nil
        return ForEach(soloJuego ? [.menu] : BotonPequeno.de(consola), id: \.self) { b in
            let a = ajustes[ClaveAjuste.pequeno(b, consola, modo, conCarcasa: con)] ?? AjusteMando()
            if let r = escena.pequenos[b], colocando || !a.estaOculto {
                pequeno(b, r.width)
                    .environment(\.aspectoPieza, a.aspecto)
                    .accessibilityLabel(b.nombre)
                    .opacity(a.estaOculto ? AjusteMando.difuminado : 1)
                    .posicion(x: r.minX, y: r.minY, ancho: r.width, alto: r.height)
            }
        }
    }

    @ViewBuilder private func pequeno(_ cual: BotonPequeno, _ lado: CGFloat) -> some View {
        switch cual {
        case .velocidad: BotonUtil(icono: "forward.fill", pieza: .SPEED, lado: lado, activo: acelerado) { cambiarVelocidad() }
        case .cambiar: BotonUtil(icono: "arrow.up.arrow.down", pieza: .SWAP, lado: lado) { cambiadas.toggle() }
        case .sonido:
            BotonUtil(icono: silenciado ? "speaker.slash.fill" : "speaker.wave.2.fill", pieza: .MUTE, lado: lado, activo: silenciado) { cambiarSonido() }
        case .menu: BotonUtil(icono: "line.3.horizontal", pieza: .MENU, lado: lado) { abrirMenu() }
        }
    }

    /// Se está jugando, sin nada encima
    private var viendoJuego: Bool { empezado && !cerrando && !menu && !editor && !colocando && fase == .active }

    /// «Traducir juego»
    private func traducir() {
        guard let juego else { return }
        if traductor.encendido {
            traductor.parar()
            cerrarMenu()
            avisar(T("Traducción desactivada"))
        } else if Traductor.idioma == nil {
            cerrarMenu()
            avisar(T("El móvil está en inglés: no hay nada que traducir."), segundos: 4)
        } else {
            traductor.empezar(juego)
            subpanel = .traduciendo
        }
    }

    /// Las pantallas que se ven, tal como las ha dibujado el procesador o, si las dibuja la GPU, en una foto de la vista del juego
    private func pantallasParaTraducir() -> [TraductorEnVivo.Pantalla] {
        let trozos = escena.colocacion.trozos
        if graficos == .software {
            guard let imagen = EmuCore.shared.marcoActual().flatMap(ImagenJuego.init) else { return [] }
            return trozos.compactMap { t in imagen.recorte(t.origen).map { TraductorEnVivo.Pantalla(origen: t.origen, imagen: $0) } }
        }
        return trozos.compactMap { t in
            PantallaMetal.actual?.foto(de: t.destino)?.cgImage.flatMap(ImagenJuego.init).map { TraductorEnVivo.Pantalla(origen: t.origen, imagen: $0) }
        }
    }

    private func ponerMicro(_ si: Bool) {
        guard !cerrando else { return }
        microEncendido = si
        EmuCore.shared.boton(.micro, pulsado: si)
        avisar(T(si ? "Micrófono encendido" : "Micrófono apagado"))
    }

    private func cambiarMicro() {
        if microEncendido || !Preferencias.microReal {
            ponerMicro(!microEncendido)
        } else {
            Task {
                if await Preferencias.pedirMicro() { ponerMicro(true) } else { sinPermisoMicro = true }
            }
        }
    }

    /// Los botones del mando que, en la DS, hacen algo de la app.
    private func hacer(_ f: FuncionMando) {
        guard let juego, empezado, !cerrando, !menu, !editor, !colocando else { return }
        switch f {
        case .pausa: abrirMenu()
        case .acelerar: cambiarVelocidad()
        case .micro: if Preferencias.conMicrofono { cambiarMicro() }
        case .silenciar:
            cambiarSonido()
            avisar(T(silenciado ? "Sonido quitado" : "Sonido puesto"))
        case .reiniciar: EmuCore.shared.reiniciar()
        case .pantallas: cambiadas.toggle()
        case .guardar:
            foto = escena.colocacion.trozos.first.flatMap { Momentos.foto(de: $0.destino) }
            elegir(Momentos.rapida(juego), guardando: true)
        case .cargar:
            guard !vetado("Los momentos guardados no están disponibles en modo Hardcore") else { return }
            let rapida = Momentos.rapida(juego)
            if rapida.existe { elegir(rapida, guardando: false) } else { avisar(T("No hay ninguna partida rápida guardada")) }
        case .rebobinar:
            guard !vetado("El rebobinado no está disponible en modo Hardcore") else { return }
            abrirMenu()
            subpanel = .rebobinar
        case .tapa: EmuCore.shared.cambiarTapa()
        case .a, .b, .x, .y, .izquierda, .derecha, .arriba, .abajo, .l, .r, .start, .select: break
        }
    }

    private func cambiarSonido() {
        silenciado.toggle()
        Preferencias.silenciar(silenciado)
    }

    private func cambiarVelocidad() {
        if !acelerado, sala.dentro {
            avisar(T("En una sala no se puede acelerar el juego"))
            return
        }
        acelerado.toggle()
        EmuCore.shared.acelerar(acelerado)
    }

    private func elegirDelMenu(_ accion: MenuJuego.Accion) {
        switch accion {
        case .seguir: cerrarMenu()
        case .guardar: ranuras = true
        case .cargar: if !vetado("Los momentos guardados no están disponibles en modo Hardcore") { ranuras = false }
        case .traducir: traducir()
        case .juntos:
            // Los dos tienen que ir a la misma velocidad
            if acelerado { cambiarVelocidad() }
            subpanel = .juntos
        case .rebobinar: if !vetado("El rebobinado no está disponible en modo Hardcore") { subpanel = .rebobinar }
        case .trucos: if !vetado("Los trucos no están disponibles en modo Hardcore") { subpanel = .trucos }
        case .logros: subpanel = .logros
        case .calidad: subpanel = .calidad
        case .pantallas:
            menu = false
            pestanaEditor = .pantallas
            editor = true
        case .reiniciar:
            EmuCore.shared.reiniciar()
            cerrarMenu()
        case .salir:
            if logros.sinConexion {
                subpanel = .sinMandar
            } else {
                menu = false
                guardarYSalir(foto)
            }
        case .acelerar:
            cambiarVelocidad()
            cerrarMenu()
        case .silenciar:
            cambiarSonido()
            cerrarMenu()
        case .micro:
            cerrarMenu()
            cambiarMicro()
        case .camara: subpanel = .camara
        case .start:
            cerrarMenu()
            // Con el juego ya en marcha, para que llegue a verlo
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                EmuCore.shared.boton(.start, pulsado: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { EmuCore.shared.boton(.start, pulsado: false) }
            }
        }
    }

    /// Cada 5 segundos: cuenta el tiempo jugado y, a los 20 minutos, pregunta una vez por los botones que no se han tocado.
    private func contarJugado() {
        guard let juego, empezado, !cerrando, !menu, !editor, !colocando, fase == .active else { return }
        jugado += 5
        guard juego.consola == .tres, jugado >= BotonesSinUsar.preguntarTras, !mando.conectado,
              !BotonesSinUsar.preguntado(juego) else { return }
        if sinUsar.isEmpty {
            BotonesSinUsar.dejar(juego)
        } else {
            subpanel = .sinUsar
            menu = true
        }
    }

    private func apuntarJugado() {
        guard let juego, empezado, !volviendo else { return }
        Historial.apuntar(juego, segundos: jugado - apuntado)
        apuntado = jugado
    }

    /// En modo Hardcore hay cosas que no se pueden hacer: se dice y se vuelve al juego.
    private func vetado(_ motivo: String) -> Bool {
        guard duro else { return false }
        cerrarMenu()
        avisar(T(motivo), segundos: 3)
        return true
    }

    /// Al salir con logros que aún no se han podido mandar. Si se mandan mientras tanto, sale solo.
    private var preguntaSinMandar: some View {
        MensajeArcilla(titulo: "Datos de RetroAchievements sin sincronizar",
                       texto: T("Conéctate a internet para sincronizarlos.") + "\n" + T("¡Si sales ahora, se perderán!"),
                       postura: .doubt, colores: ColoresUI(esquema),
                       principal: ("Salir", {
                           menu = false
                           guardarYSalir(foto)
                       }), peligroso: true,
                       secundario: ("Volver", { subpanel = nil }))
            .ventanaArcilla(EstiloArte(rawValue: estiloId) ?? .clay, esquema)
            .onChange(of: logros.sinConexion) { _, sigue in
                if !sigue {
                    menu = false
                    guardarYSalir(foto)
                }
            }
    }

    private var sinUsar: Set<BotonesSinUsar.Boton> {
        Set(BotonesSinUsar.Boton.allCases).subtracting(BotonesSinUsar.usados).subtracting(ocultos)
    }

    private func preguntaSinUsar(_ juego: Juego) -> some View {
        let botones = sinUsar
        let nombres = BotonesSinUsar.Boton.allCases.filter(botones.contains).map(\.nombre).joined(separator: ", ")
        return MensajeArcilla(titulo: "¿Usas estos botones?",
                              texto: String(format: T("En este juego no has tocado %@. ¿Los ocultamos para que la consola se vea más limpia?"), nombres),
                              postura: .doubt, colores: ColoresUI(esquema),
                              principal: ("Ocultarlos", {
                                  BotonesSinUsar.ocultar(botones, en: juego)
                                  ocultos = BotonesSinUsar.ocultos(juego)
                                  cerrarMenu()
                              }),
                              secundario: ("Dejarlos", {
                                  BotonesSinUsar.dejar(juego)
                                  cerrarMenu()
                              }))
            .ventanaArcilla(EstiloArte(rawValue: estiloId) ?? .clay, esquema)
    }

    private func abrirMenu() {
        if juego == nil { editor = true; return }
        // Si ya está abierto (por ejemplo con el mando) no se vuelve a hacer la foto, que saldría con el menú
        guard !menu else { return }
        // La foto se hace antes de que el menú tape el juego
        if let arriba = escena.colocacion.trozos.first?.destino {
            foto = Momentos.foto(de: arriba)
        }
        menu = true
    }

    private func cerrarMenu() {
        // Cerrar la pregunta sin contestar cuenta como dejar los botones: no se vuelve a preguntar
        if subpanel == .sinUsar, let juego { BotonesSinUsar.dejar(juego) }
        menu = false
        ranuras = nil
        subpanel = nil
    }

    private func elegir(_ r: Ranura, guardando: Bool) {
        let core = EmuCore.shared
        if guardando {
            let imagen = foto
            // La 3DS y la PSP tardan, y sin esto parecía que no hacía nada
            if consola.conGPU { avisar(T("Guardando…"), segundos: 20) }
            core.guardarEstadoEn(r.estado.path) { bien in
                if bien, let datos = imagen?.pngData() { try? datos.write(to: r.foto) }
                avisar(bien ? String(format: T("Guardado en %@"), r.nombre) : T("No se pudo guardar"), segundos: 3)
            }
        } else {
            core.cargarEstadoDe(r.estado.path) { bien in
                avisar(T(bien ? "Cargado" : "No se pudo cargar"))
            }
        }
        // El núcleo lo hace al seguir; el menú se cierra para que pueda
        cerrarMenu()
    }

    private func avisar(_ texto: String, segundos: Double = 1.8) {
        withAnimation { aviso = texto }
        DispatchQueue.main.asyncAfter(deadline: .now() + segundos) {
            withAnimation { if aviso == texto { aviso = nil } }
        }
    }

    private var ajustes: [String: AjusteMando] {
        let leidos = provisional ?? AjustesMandos.leer(tumbado ? datosH : datosV)
        let con = dibujoCarcasa != nil
        guard tamano.width > 0, tamano.height > 0,
              leidos[ClaveAjuste.pequenosJuntos(consola, modo, conCarcasa: con)] != nil else { return leidos }
        let fija = Escena(tamano: tamano, seguro: margenes(), modo: modo, dibujo: dibujoCarcasa, cambiadas: cambiadas, forma: consola.forma)
        return ClaveAjuste.separarPequenos(leidos, consola: consola, modo: modo, conCarcasa: con, zona: fija.utiles, vista: tamano)
    }

    private func escena(con ajustes: [String: AjusteMando]) -> Escena {
        Escena(tamano: tamano, seguro: margenes(), modo: modo, dibujo: dibujoCarcasa, cambiadas: cambiadas, consola: consola, ajustes: ajustes)
    }

    /// Lo que se ha movido en el editor. Si dejaría a «emesoto.es» sin sitio, se queda como estaba antes de eso.
    private func guardarColocado(_ nuevos: [String: AjusteMando]) {
        let nueva = escena(con: nuevos)
        guard nueva.cabeElNombre else { return guardarAjustes(ajustes) }
        var todos = nuevos
        let clave = ClaveAjuste.nombre(consola, modo)
        // El nombre se queda donde se ha parado, y no debajo del dedo
        if let r = nueva.nombre, todos[clave]?.x != nil, todos[clave] != AjustesMandos.leer(tumbado ? datosH : datosV)[clave] {
            todos[clave]?.x = Double(r.midX / max(tamano.width, 1))
            todos[clave]?.y = Double(r.midY / max(tamano.height, 1))
        }
        guardarAjustes(todos)
    }

    private func guardarAjustes(_ nuevos: [String: AjusteMando]) {
        let datos = AjustesMandos.datos(nuevos.filter { $0.value != AjusteMando() })
        if tumbado { datosH = datos } else { datosV = datos }
        provisional = nil
    }

    private var mandos: Mandos {
        Mandos(zona: escena.mandos, tumbado: escena.tumbado, consola: consola, modo: modo, alMenu: abrirMenu, ajustes: ajustes,
               tamano: tamanoBotones, cambiado: ladoCambiado, ocultos: ocultos, colocando: colocando, seguro: margenes())
    }

    /// Todo lo que se puede mover ahora mismo: las pantallas debajo y los botones encima.
    private var piezasMovibles: [PiezaMovible] {
        let dibujo = Carcasas.dibujo(tema: temaPuesto, tumbado: tumbado, modo: modo, consola: consola, cambiadas: cambiadas)
        let fija = Escena(tamano: tamano, seguro: margenes(), modo: modo, dibujo: dibujo, cambiadas: cambiadas,
                          consola: consola, ajustes: [:])
        let con = escena.carcasa != nil
        guard fija.colocacion.trozos.count == escena.colocacion.trozos.count, (fija.carcasa != nil) == con else { return [] }
        var todo: [PiezaMovible] = []
        for (i, t) in escena.colocacion.trozos.enumerated() {
            let tactil = !consola.unica && t.origen == consola.forma.abajo
            todo.append(PiezaMovible(id: ClaveAjuste.pantalla(i, consola, modo, conCarcasa: con, cambiadas: cambiadas),
                                     nombre: T(consola.unica ? "Pantalla" : (tactil ? "Pantalla táctil" : "Pantalla de arriba")),
                                     base: fija.colocacion.trozos[i].destino, marco: t.destino, unidad: tamano, pantalla: tactil ? 1 : 0))
        }
        if let plan = escena.carcasa, let antes = fija.carcasa {
            // X, Y, A y B van juntos, como la cruceta
            var caras: [PiezaMovible] = []
            for t in TeclaCarcasa.allCases {
                guard let s = plan.teclas[t], let s0 = antes.teclas[t] else { continue }
                let clave = ClaveAjuste.tecla(t, consola, modo)
                let nombre = consola.conSimbolos ? Self.formas[t] ?? t.nombre : t.nombre
                let pieza = PiezaMovible(id: clave, nombre: nombre, base: s0.rect, marco: s.rect, unidad: tamano,
                                         ocultables: [BotonOcultable(clave: clave, nombre: nombre)])
                if t.esCara { caras.append(pieza) } else { todo.append(pieza) }
            }
            if let primera = caras.first {
                todo.append(PiezaMovible(id: "caras", nombre: caras.map(\.nombre).joined(separator: " "),
                                         base: caras.dropFirst().reduce(primera.base) { $0.union($1.base) },
                                         marco: caras.dropFirst().reduce(primera.marco) { $0.union($1.marco) }, unidad: tamano, miembros: caras,
                                         ocultables: caras.flatMap(\.ocultables)))
            }
            for e in ExtraCarcasa.allCases {
                guard let r = escena.extras[e], let r0 = fija.extras[e], !oculto(e) else { continue }
                let clave = ClaveAjuste.extra(e, consola, modo)
                todo.append(PiezaMovible(id: clave, nombre: e.nombre, base: r0, marco: r, unidad: tamano,
                                         conAspecto: true, ocultables: [BotonOcultable(clave: clave, nombre: e.nombre)]))
            }
        } else {
            let sitios = mandos.marcos(en: tamano)
            for p in PiezaMando.allCases {
                guard let r = sitios[p], !(p == .cstick && ocultos.contains(.cstick)) else { continue }
                let clave = ClaveAjuste.pieza(p, consola, modo)
                let conZ = consola.conZ && !ocultos.contains(p == .gatilloL ? .zl : .zr)
                let partes = p.partes(consola, conZ: conZ).map { BotonOcultable(clave: clave, parte: $0.boton.rawValue, nombre: $0.nombre) }
                todo.append(PiezaMovible(id: clave, nombre: p.nombre, base: r.base, marco: r.ahora, unidad: escena.mandos.size, conAspecto: true,
                                         ocultables: partes.isEmpty ? [BotonOcultable(clave: clave, nombre: p.nombre)] : partes))
            }
        }
        for b in BotonPequeno.de(consola) {
            guard let r = escena.pequenos[b], let r0 = fija.pequenos[b] else { continue }
            let clave = ClaveAjuste.pequeno(b, consola, modo, conCarcasa: con)
            todo.append(PiezaMovible(id: clave, nombre: b.nombre, base: r0, marco: r, unidad: tamano, conAspecto: true,
                                     ocultables: b == .menu ? [] : [BotonOcultable(clave: clave, nombre: b.nombre)]))
        }
        if let r = escena.nombre, let dibujo, let suyo = dibujo.nombre, let plan = fija.carcasa {
            todo.append(PiezaMovible(id: ClaveAjuste.nombre(consola, modo), nombre: NombreCarcasa.rotulo, base: plan.enVista(suyo, dibujo), marco: r,
                                     unidad: tamano, choca: true))
        }
        return todo
    }

    /// Lo que llevan los botones de la PSP en vez de letras
    private static let formas: [TeclaCarcasa: String] = [.X: "△", .Y: "□", .A: "○", .B: "✕"]

    private func oculto(_ e: ExtraCarcasa) -> Bool {
        switch e {
        case .ZL: ocultos.contains(.zl)
        case .ZR: ocultos.contains(.zr)
        case .CSTICK: ocultos.contains(.cstick)
        case .gatilloL, .gatilloR: false
        }
    }

    /// El editor va encima de las pantallas del juego, como en Android (mínimo 250 de alto en vertical).
    private func panelEditor(_ vista: CGSize) -> some View {
        // Donde irían las pantallas sin moverlas: si están pequeñas o a un lado, el editor sigue cabiendo
        let dibujo = Carcasas.dibujo(tema: temaPuesto, tumbado: tumbado, modo: modo, consola: consola, cambiadas: cambiadas)
        let fija = Escena(tamano: vista, seguro: margenes(), modo: modo, dibujo: dibujo, cambiadas: cambiadas, forma: consola.forma)
        let destinos = fija.colocacion.trozos.map(\.destino)
        var zona = destinos.reduce(destinos.first ?? .zero) { $0.union($1) }
        // La pantalla pequeña de la DS tumbada va encima de X, Y, A y B: ocupando las dos, el editor los taparía
        if tumbado, consola == .ds, let grande = destinos.max(by: { $0.width < $1.width }),
           destinos.contains(where: { $0.width < grande.width * 0.9 }) {
            zona = grande
        }
        let m = margenes()
        // Que quepan los cuatro apartados y no se meta debajo de la isla
        let ancho = min(vista.width - m.leading - m.trailing, max(zona.width, tumbado ? 420 : vista.width - 16))
        zona = CGRect(x: min(max(zona.midX - ancho / 2, m.leading), vista.width - m.trailing - ancho), y: zona.minY,
                      width: ancho, height: zona.height)
        let techo = tumbado ? 8 : max(zona.minY, m.top)
        let fondo = tumbado ? vista.height - 8 : max(zona.maxY, techo + min(400, vista.height * 0.52))
        zona = CGRect(x: zona.minX, y: techo, width: zona.width, height: fondo - techo)
        return EditorConsola(tumbado: tumbado, consola: consola, juego: juego, pestana: $pestanaEditor) {
            editor = false
            if juego == nil { alSalir() }
        } alColocar: {
            editor = false
            colocando = true
        } alRestablecer: {
            var nuevos = ajustes
            for p in piezasMovibles {
                // X, Y, A y B van juntos, pero cada uno se guarda aparte. Los colores y las formas se quedan
                for id in [p.id] + p.miembros.map(\.id) { nuevos[id] = nuevos[id]?.enSuSitio }
            }
            guardarAjustes(nuevos)
        }
        .frame(width: zona.width, height: zona.height)
        .offset(x: zona.minX, y: zona.minY)
    }

    private var medidor: some View {
        let sitio = SitioContador(rawValue: contador) ?? .escondido
        let m = margenes()
        return Group {
            if empezado && juego != nil && sitio != .escondido {
                Text("\(Int(ips.rounded())) img/s\(acelerado ? " · " + Preferencias.nombreVelocidad(Preferencias.velocidadRapida) : "")")
                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.5)))
                    .foregroundStyle(ips >= 55 ? .green : (ips >= 30 ? .yellow : .orange))
                    .padding(.horizontal, 8 + max(m.leading, m.trailing))
                    .padding(.top, tumbado ? 6 : max(m.top - 26, 4))
                    .padding(.bottom, 6)
                    .frame(width: tamano.width, height: tamano.height, alignment: sitio.sitio)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Márgenes del sistema (isla, barra de inicio). La vista los ignora, así que se leen de la ventana.
    private func margenes() -> EdgeInsets {
        let ventana = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        let m = ventana?.safeAreaInsets ?? .zero
        switch ventana?.windowScene?.interfaceOrientation {
        case .landscapeRight: NombreCarcasa.camaraIzquierda = true
        case .landscapeLeft: NombreCarcasa.camaraIzquierda = false
        default: NombreCarcasa.camaraIzquierda = nil
        }
        return EdgeInsets(top: m.top, leading: m.left, bottom: m.bottom, trailing: m.right)
    }

    private func colocar() {
        guard tamano.width > 0, tamano.height > 0 else { return }
        let nueva = Escena(tamano: tamano, seguro: margenes(), modo: modo, dibujo: dibujoCarcasa, cambiadas: cambiadas,
                           consola: consola, ajustes: soloJuego ? [:] : ajustes, soloJuego: soloJuego)
        escena = nueva
        let trozos = nueva.colocacion.trozos
        let a = trozos.first ?? Trozo(origen: .zero, destino: .zero)
        let b = trozos.count > 1 ? trozos[1] : Trozo(origen: .zero, destino: .zero)
        EmuCore.shared.pantallaA(a.destino, desde: a.origen, pantallaB: b.destino, desde: b.origen,
                                 escala: UIScreen.main.scale)
    }

    private func arrancar(_ capa: CAMetalLayer) {
        guard let juego, self.capa == nil, !EmuCore.shared.enMarcha else { return }
        self.capa = capa
        preparar(juego)
    }

    /// Pregunta lo que haga falta y enciende el juego, en el mismo orden que Android (`prepare` en RetroActivity).
    private func preparar(_ juego: Juego) {
        if consola.conGPU, !OpcionesJuego.elegidas(juego) {
            pregunta = .calidad
        } else if enDSi, !DSi.completa {
            error = DSi.faltan
        } else if enDSi || !Momentos.sePuedeSeguir(juego) {
            encender(juego, volviendo: false)
        } else if consola == .ds, CuentaLogros.duro {
            // Lo que había queda en «Antes de empezar de nuevo»
            encender(juego, volviendo: false)
            if continuar { avisar(T("Los momentos guardados no están disponibles en modo Hardcore"), segundos: 4) }
        } else if continuar || consola == .ds {
            // La DS no pregunta: solo vuelve desde «Seguir»
            encender(juego, volviendo: continuar)
        } else {
            pregunta = .seguir
        }
    }

    private func encender(_ juego: Juego, volviendo: Bool) {
        guard let capa, !cerrando, !EmuCore.shared.enMarcha else { return }
        pregunta = nil
        self.volviendo = volviendo
        let core = EmuCore.shared
        if consola == .ds {
            AjustesDS.preparar()
            duro = CuentaLogros.duro
            CuentaLogros.preparar()
            if enDSi { core.opcionesExtra = (core.opcionesExtra ?? [:]).merging(DSi.opciones) { $1 } }
        } else {
            core.opcionesExtra = nil
            core.nombreJugador = nil
        }
        Preferencias.preparar(consola: consola, opciones: opciones)
        BotonesSinUsar.empezar()
        if !volviendo, !enDSi { Momentos.guardarAnterior(juego) }
        Momentos.apuntarAbierto(juego)
        core.abrirJuego(juego.url.path, consola: consola.nucleo, capa: capa, graficos: graficos, escala: opciones.calidad)
        if !duro { Trucos.aplicar(juego) }
    }

    /// Los motores no admiten un momento guardado hasta que han dado alguna vuelta.
    private func volverAlMomento() {
        guard let juego else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            EmuCore.shared.cargarEstadoDe(Momentos.rapida(juego).estado.path) { bien in
                if !bien {
                    // El juego ha empezado desde el principio y pronto guardará encima: el momento se queda en «Antes de empezar de nuevo»
                    Momentos.guardarAnterior(juego)
                    avisar(T("No se pudo cargar"))
                }
                volviendo = false
            }
        }
    }

    /// iOS puede cerrar la app en cualquier momento cuando no se ve: se guarda dónde se queda la partida.
    private func guardarAlIrse() {
        guard let juego, !enDSi, empezado, !cerrando, !volviendo else { return }
        let rapida = Momentos.rapida(juego)
        let datos = fotoPausa?.pngData()
        let tarea = TareaDeFondo()
        tarea.empezar("guardar")
        EmuCore.shared.guardarEstadoEn(rapida.estado.path) { bien in
            if bien, let datos { try? datos.write(to: rapida.foto) }
            tarea.acabar()
        }
    }

    /// Guardado automático en la ranura «Rápida», como en Android
    private func guardarRapida(_ juego: Juego, _ imagen: UIImage?) {
        let rapida = Momentos.rapida(juego)
        if let arriba = escena.colocacion.trozos.first?.destino, let datos = (imagen ?? Momentos.foto(de: arriba))?.pngData() {
            try? FileManager.default.createDirectory(at: Momentos.carpeta(juego), withIntermediateDirectories: true)
            try? datos.write(to: rapida.foto)
        }
        EmuCore.shared.guardarAlSalirEn(rapida.estado.path)
    }

    private func salir() { guardarYSalir(nil) }

    /// - Parameter imagen: la que se hizo antes de abrir el menú, porque ahora todavía se vería encima
    private func guardarYSalir(_ imagen: UIImage?) {
        guard !cerrando else { return }
        guard let juego else { alSalir(); return }
        cerrando = true
        error = nil
        traductor.parar()
        if empezado, !volviendo {
            apuntarJugado()
            if !enDSi { guardarRapida(juego, imagen) }
        }
        EmuCore.shared.cerrar {
            Momentos.apuntarCerrado()
            alSalir()
        }
    }
}

/// Un rato más para terminar algo después de salir de la app.
@MainActor
private final class TareaDeFondo {
    private var id = UIBackgroundTaskIdentifier.invalid

    func empezar(_ nombre: String) {
        // Si se acaba el tiempo hay que avisar, o iOS cierra la app
        id = UIApplication.shared.beginBackgroundTask(withName: nombre) { [weak self] in
            MainActor.assumeIsolated { self?.acabar() }
        }
    }

    func acabar() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Botón pequeño redondo (acelerar, cambiar pantallas, silenciar, menú).
struct BotonUtil: View {
    let icono: String
    let pieza: BotonesCarcasa.Pieza
    let lado: CGFloat
    var activo = false
    let accion: () -> Void
    @Environment(\.aspectoPieza) private var aspecto
    @Environment(\.botonesCarcasa) private var deCarcasa

    /// A juego con la carcasa, si no se le ha puesto color ni forma
    private var dibujado: UIImage? { aspecto == AspectoPieza() ? deCarcasa?.imagen(pieza) : nil }

    /// Oscuro y liso o, si se le ha puesto color o forma, como los demás botones
    private var arte: UIImage? {
        guard aspecto != AspectoPieza() else { return nil }
        return Arte.tenida((aspecto.estilo ?? AspectoMandos.estilo).pieza("button"),
                           color: activo ? 0xF6AB2F : aspecto.color ?? AspectoMandos.color.base)
    }

    var body: some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            if let dibujado {
                DibujoBotonCarcasa(imagen: dibujado, estado: !activo ? .normal : pieza == .MUTE ? .tachado : .encendido)
                    .frame(width: lado, height: lado)
                    .contentShape(Circle())
            } else {
                sencillo
            }
        }
        .buttonStyle(EstiloQueSeHunde())
    }

    private var sencillo: some View {
        Image(systemName: icono)
            .font(.system(size: lado * 0.42, weight: .heavy))
            .shadow(color: .black.opacity(arte == nil ? 0 : 0.45), radius: 1, x: 0, y: 1)
            .frame(width: lado, height: lado)
            .background {
                if let arte {
                    Image(uiImage: arte).resizable()
                } else {
                    Circle().fill(activo ? Tinta.amber : Color.black.opacity(0.45))
                        .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                }
            }
            .foregroundStyle(.white)
            .contentShape(Circle())
            .modifier(AtenuarAlPulsar())
    }
}

// MARK: - Carcasa encima del juego

/// El dibujo de la consola cubriendo la pantalla, con agujeros donde van las pantallas del juego.
struct DibujoEncima: View {
    let plan: PlanCarcasa
    let dibujo: DibujoCarcasa
    let tamano: CGSize
    /// Al colocar, los botones ocultos se ven difuminados
    var colocando = false
    /// Alrededor del marco de una pantalla, en píxeles del dibujo
    private static let sombraMarco: CGFloat = 22
    private var archivo: String { dibujo.clave }

    var body: some View {
        if let imagen = Arte.imagen(archivo, carpeta: "Carcasas") {
            let losa = plan.material.flatMap { Self.losa(imagen, archivo: archivo, $0, escala: plan.escalaMaterial) }
            let unidad = plan.imagen.width / dibujo.ancho
            // Si el dibujo no llega a los filos (se baja por la cámara, o sus botones no cabrían), su fondo se estira hasta ellos, sin repetirlo,
            // y las piezas van aparte
            let limpia = Arte.imagen(archivo, carpeta: "Carcasas/fondo")
            let sitioFondo = limpia == nil ? nil : plan.sitioFondo(tamano)
            // Si solo se han ajustado los marcos, los botones del dibujo siguen valiendo
            let sueltas = plan.movida && !plan.ajustada || sitioFondo != nil
            let anillo = Carcasas.conBorde.contains(dibujo.tema) ? Arte.imagen(archivo, carpeta: "Carcasas/borde") : nil
            let tapadas = anillo == nil ? [] : teclasTapadas(unidad)
            let hoja = sueltas || plan.movida || !tapadas.isEmpty ? Arte.imagen(archivo, carpeta: "Carcasas/piezas") : nil
            ZStack(alignment: .topLeading) {
                if plan.enMitades, let fondo = Self.borrosa(imagen, archivo: archivo) {
                    // El dibujo desenfocado y más oscuro, por detrás de las mitades
                    Image(uiImage: fondo).resizable().interpolation(.high)
                        .frame(width: tamano.width, height: tamano.height)
                        .overlay(Color.black.opacity(0.45))
                } else if let losa, sitioFondo == nil {
                    // El plástico, donde el dibujo no llega
                    Image(uiImage: losa).resizable(resizingMode: .tile)
                        .frame(width: tamano.width, height: tamano.height)
                }
                puesta(imagen, archivo, en: sitioFondo)
                if let limpia, sitioFondo != nil {
                    puesta(limpia, "fondo/\(archivo)", en: sitioFondo)
                } else if let limpia, plan.movida, !(plan.ajustada && DibujoCarcasa.conPanel.contains(dibujo.archivo)) {
                    // Lo que hay detrás de los botones y de los marcos. Los marcos del dibujo siguen valiendo si las pantallas están en su sitio
                    let marcos = plan.pantallasDelDibujo == nil ? dibujo.bordes.map { plan.enVista($0, dibujo) } : []
                    let cambiados = dibujo.bordes.map { plan.enVista($0, dibujo) }
                    ZStack(alignment: .topLeading) { puesta(limpia, "fondo/\(archivo)") }
                        .frame(width: tamano.width, height: tamano.height, alignment: .topLeading)
                        .mask {
                            if plan.ajustada {
                                // Solo cambian los marcos
                                ZStack {
                                    if dibujo.cambiada {
                                        // Con las pantallas cambiadas de sitio cambian mucho más, y se vería la sombra que tenían, sin tocar los botones
                                        let sombra = Self.sombraMarco * unidad
                                        Path { p in cambiados.forEach { p.addRect($0.insetBy(dx: -sombra, dy: -sombra)) } }.fill(Color.black)
                                        Path { p in dibujo.piezas.values.forEach { p.addRect(plan.enVista($0.sitio, dibujo)) } }
                                            .fill(Color.black).blendMode(.destinationOut)
                                    }
                                    Path { p in cambiados.forEach { p.addRect($0) } }.fill(Color.black)
                                }
                                .compositingGroup()
                            } else {
                                Recortada(agujeros: marcos).fill(style: FillStyle(eoFill: true))
                            }
                        }
                }
                if let anillo {
                    // Quita el borde que trae pintado, porque va en el filo del móvil. Los marcos de las pantallas no los toca
                    puesta(anillo, "borde/\(archivo)", en: sitioFondo)
                }
                if sitioFondo != nil, plan.pantallasDelDibujo == nil, let hoja { marcosDelDibujo(hoja) }
                if plan.pantallasDelDibujo != nil {
                    MarcosMovidos(plan: plan, dibujo: dibujo, hoja: hoja, nombre: "piezas/\(archivo)", encima: false)
                } else {
                    ForEach(Array(plan.vidrios.enumerated()), id: \.offset) { _, c in VidrioPantalla(sitio: c) }
                }
            }
            .frame(width: tamano.width, height: tamano.height, alignment: .topLeading)
            .mask(Recortada(agujeros: plan.cristales).fill(style: FillStyle(eoFill: true)))
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if plan.movida, plan.pantallasDelDibujo != nil {
                        MarcosMovidos(plan: plan, dibujo: dibujo, hoja: hoja, nombre: "piezas/\(archivo)", encima: true)
                    }
                    if let hoja { botones(hoja, sueltas ? TeclaCarcasa.allCases : tapadas) }
                }
            }
            .allowsHitTesting(false)
        }
    }

    /// Una imagen del tamaño del dibujo, colocada como él: entera, o en trozos si va partido (Game Boy) o no llega a los
    /// bordes (DS en horizontal con «Iguales»). `sitio`: si no va entera en el sitio del dibujo.
    @ViewBuilder
    private func puesta(_ imagen: UIImage, _ nombre: String, en sitio: CGRect? = nil) -> some View {
        if sitio != nil || plan.piezas.isEmpty {
            let r = sitio ?? plan.imagen
            Image(uiImage: imagen).resizable().interpolation(.high)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
        } else {
            ForEach(Array(plan.piezas.enumerated()), id: \.offset) { _, p in
                if let trozo = Self.recortar(imagen, archivo: nombre, p.origen) {
                    Image(uiImage: trozo).resizable().interpolation(.high)
                        .frame(width: p.destino.width, height: p.destino.height)
                        .clipShape(RoundedRectangle(cornerRadius: plan.enMitades ? 18 : 0))
                        .offset(x: p.destino.minX, y: p.destino.minY)
                }
            }
        }
    }

    /// Los marcos de las pantallas, recortados del dibujo y en su sitio.
    private func marcosDelDibujo(_ hoja: UIImage) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(dibujo.huecos.enumerated()), id: \.offset) { _, hueco in
                let r = plan.enVista(hueco, dibujo)
                Color(hex: 0x0E0C16).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
            }
            ForEach(dibujo.marcos.indices, id: \.self) { i in
                MarcoDibujado(partes: dibujo.partesMarco(i).map { PiezaDibujo(hoja: $0.hoja, sitio: plan.enVista($0.sitio, dibujo)) },
                              hoja: hoja, nombre: "piezas/\(archivo)")
            }
        }
    }

    /// Los botones que pisan el borde que traía pintado el dibujo: al quitarlo hay que ponerlos otra vez.
    private func teclasTapadas(_ unidad: CGFloat) -> [TeclaCarcasa] {
        let filo = plan.imagen.insetBy(dx: CGFloat(BordeCarcasa.anchoPintado) * unidad, dy: CGFloat(BordeCarcasa.anchoPintado) * unidad)
        return TeclaCarcasa.allCases.filter { t in
            guard let s = plan.teclas[t] else { return false }
            // Con su sombra
            return !filo.contains(s.rect.insetBy(dx: -s.rx * 0.12 - 4 * unidad, dy: -s.ry * 0.12 - 4 * unidad))
        }
    }

    /// Los botones con su borde y su sombra, donde están ahora.
    private func botones(_ hoja: UIImage, _ cuales: [TeclaCarcasa]) -> some View {
        ForEach(cuales, id: \.self) { t in
            if colocando || !plan.ocultas.contains(t), let s = plan.teclas[t], let s0 = dibujo.teclas[t], let pieza = dibujo.piezas[t],
               let trozo = Self.recortar(hoja, archivo: "piezas/\(archivo)", pieza.hoja) {
                let k = s.rx / s0.rx
                Image(uiImage: trozo).resizable().interpolation(.high)
                    .frame(width: pieza.sitio.width * k, height: pieza.sitio.height * k)
                    .opacity(plan.ocultas.contains(t) ? AjusteMando.difuminado : 1)
                    .offset(x: s.x + (pieza.sitio.minX - s0.x) * k, y: s.y + (pieza.sitio.minY - s0.y) * k)
            }
        }
    }
}

/// El borde de la carcasa, por encima de sus botones y del juego, que se esconden un poco debajo (también cuando se mueven).
struct BordeEncima: View {
    let plan: PlanCarcasa
    let dibujo: DibujoCarcasa
    /// Los colores de la consola básica, que son los que toma en ella
    let pintura: PinturaCarcasa
    let tamano: CGSize

    var body: some View {
        if plan.llenaLaVista,
           let borde = BordeCarcasa.imagen(tamano, unidad: plan.imagen.width / dibujo.ancho, sitio: plan.sitioFondo(tamano) ?? plan.imagen,
                                           nombre: dibujo.esBasica ? "\(dibujo.clave)|\(pintura.hashValue)" : dibujo.clave, capas: capas) {
            Image(uiImage: borde).resizable()
                .frame(width: tamano.width, height: tamano.height)
                .allowsHitTesting(false)
        }
    }

    /// De dónde toma sus colores: el fondo de la carcasa, sin sus piezas.
    private func capas() -> [UIImage] {
        if dibujo.esBasica { return [ConsolaBasica.fondo(dibujo, pintura)].compactMap { $0 } }
        var carpetas = ["Carcasas", "Carcasas/fondo"]
        if Carcasas.conBorde.contains(dibujo.tema) { carpetas.append("Carcasas/borde") }
        return carpetas.compactMap { Arte.imagen(dibujo.clave, carpeta: $0) }
    }
}

/// El marco oscuro que se pone alrededor del juego cuando el dibujo no trae uno.
struct VidrioPantalla: View {
    let sitio: CGRect
    /// En la consola básica, la pantalla que rodea: el marco va en el gris de los otros
    var pantalla: CGRect?

    var body: some View {
        RoundedRectangle(cornerRadius: 12).fill(Color(hex: pantalla == nil ? 0x0E0C16 : 0x434347))
            .overlay {
                if let pantalla {
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x0E0C16)).frame(width: pantalla.width + 3, height: pantalla.height + 3)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.19), lineWidth: 1.5))
            .frame(width: sitio.width, height: sitio.height)
            .offset(x: sitio.minX, y: sitio.minY)
    }
}

/// Las pantallas con su marco del dibujo, que va con ellas cuando se mueven (CasePainter.drawScreens en Android).
/// Si una está encima de la otra, el marco de la pequeña va aparte, por encima del juego de la grande.
struct MarcosMovidos: View {
    let plan: PlanCarcasa
    let dibujo: DibujoCarcasa
    /// La hoja de piezas, o la consola básica pintada, con cada marco en su sitio del dibujo
    let hoja: UIImage?
    /// Con el que se guardan sus recortes
    let nombre: String
    let encima: Bool

    var body: some View {
        let c = plan.cristales
        let sinMarco = partida && dibujo.esBasica || hoja == nil
        let marcos: [Int?] = sinMarco ? Array(repeating: nil, count: c.count) : plan.marcosDePantallas(dibujo)
        let orden = c.indices.sorted { c[$0].width > c[$1].width }
        let montadas = c.count > 1 && c[0].insetBy(dx: 1, dy: 1).intersects(c[1])
        let suyas = montadas ? (encima ? Array(orden.dropFirst()) : Array(orden.prefix(1))) : (encima ? [] : orden)
        ZStack(alignment: .topLeading) {
            if !encima, let comun = marcoComun {
                Image(uiImage: comun.0).resizable().interpolation(.high)
                    .frame(width: comun.1.width, height: comun.1.height)
                    .offset(x: comun.1.minX, y: comun.1.minY)
            } else {
                ForEach(suyas, id: \.self) { i in marco(i, marcos[i]) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mask(Recortada(agujeros: encima ? suyas.map { c[$0] } : []).fill(style: FillStyle(eoFill: true)))
    }

    private var partida: Bool { Carcasas.partidas[dibujo.familia] != nil }

    /// El marco que la consola básica tiene alrededor de las dos pantallas a la vez, si siguen juntas.
    private var marcoComun: (UIImage, CGRect)? {
        guard partida, dibujo.esBasica, let hoja, let borde = dibujo.bordes.first,
              case let antes = plan.pantallasDelDibujo ?? plan.cristales, antes.count == 2, plan.cristales.count == 2,
              let trozo = DibujoEncima.recortar(hoja, archivo: nombre, borde) else { return nil }
        let de = antes[0].union(antes[1])
        let a = plan.cristales[0].union(plan.cristales[1])
        guard de.width > 0, de.height > 0 else { return nil }
        func mover(_ r: CGRect) -> CGRect {
            CGRect(x: a.minX + (r.minX - de.minX) * a.width / de.width, y: a.minY + (r.minY - de.minY) * a.height / de.height,
                   width: r.width * a.width / de.width, height: r.height * a.height / de.height)
        }
        for (r, ahora) in zip(antes.map(mover), plan.cristales) {
            guard abs(r.minX - ahora.minX) < 2, abs(r.maxX - ahora.maxX) < 2, abs(r.minY - ahora.minY) < 2, abs(r.maxY - ahora.maxY) < 2 else { return nil }
        }
        return (trozo, mover(plan.enVista(borde, dibujo)))
    }

    @ViewBuilder
    private func marco(_ i: Int, _ indice: Int?) -> some View {
        if let indice, let hoja, dibujo.esBasica || dibujo.marcos.indices.contains(indice) {
            if !partida, dibujo.huecos.indices.contains(indice) {
                let h = plan.conPantalla(i, dibujo.huecos[indice], dibujo)
                Color(hex: 0x0E0C16).frame(width: h.width, height: h.height).offset(x: h.minX, y: h.minY)
            }
            MarcoDibujado(partes: partes(indice).map { PiezaDibujo(hoja: $0.hoja, sitio: plan.conPantalla(i, $0.sitio, dibujo)) }, hoja: hoja, nombre: nombre)
        } else {
            VidrioPantalla(sitio: plan.cristales[i].insetBy(dx: -5, dy: -5), pantalla: dibujo.esBasica ? plan.cristales[i] : nil)
        }
    }

    /// De dónde se recorta y qué parte del dibujo es.
    private func partes(_ indice: Int) -> [PiezaDibujo] {
        if dibujo.esBasica { return [PiezaDibujo(hoja: dibujo.bordes[indice], sitio: dibujo.bordes[indice])] }
        return dibujo.partesMarco(indice)
    }
}

/// Un marco puesto en la vista, por partes de arriba abajo. Se juntan en píxeles enteros, para que no se vea una raya entre ellas.
struct MarcoDibujado: View {
    let partes: [PiezaDibujo]
    let hoja: UIImage
    /// Con el que se guardan sus recortes
    let nombre: String

    var body: some View {
        ForEach(partes.indices, id: \.self) { i in
            if let trozo = DibujoEncima.recortar(hoja, archivo: nombre, partes[i].hoja) {
                let s = partes[i].sitio
                let arriba: CGFloat = i == 0 ? s.minY : Self.entero(s.minY)
                let abajo: CGFloat = i == partes.count - 1 ? s.maxY : Self.entero(s.maxY)
                Image(uiImage: trozo).resizable().interpolation(.high)
                    .frame(width: s.width, height: max(0, abajo - arriba))
                    .offset(x: s.minX, y: arriba)
            }
        }
    }

    private static func entero(_ y: CGFloat) -> CGFloat {
        let escala = UIScreen.main.scale
        return (y * escala).rounded() / escala
    }
}

/// La consola básica pintada, con agujeros donde van las pantallas del juego.
struct BasicaEncima: View {
    let plan: PlanCarcasa
    let dibujo: DibujoCarcasa
    let pintura: PinturaCarcasa
    let tamano: CGSize
    /// Al colocar, los botones ocultos se ven difuminados
    var colocando = false

    var body: some View {
        let todo = CGRect(origin: .zero, size: tamano)
        let sueltas = plan.movida ? ConsolaBasica.carcasa(dibujo, pintura, soloBotones: true) : nil
        let estirado = plan.estirada ? plan.sitioFondo(tamano) : nil
        ZStack(alignment: .topLeading) {
            // El plástico liso, donde el dibujo no llega
            if estirado == nil, !plan.imagen.insetBy(dx: -1, dy: -1).contains(todo),
               let placa = ConsolaBasica.placa(tumbado: tamano.width > tamano.height, pintura) {
                Image(uiImage: placa).resizable().interpolation(.high).scaledToFill()
                    .frame(width: tamano.width, height: tamano.height)
                    .clipped()
                    .mask(Recortada(agujeros: [plan.imagen.insetBy(dx: 1, dy: 1).intersection(todo)])
                        .fill(style: FillStyle(eoFill: true)))
            }
            // Si se ha movido algo, el mismo dibujo sin nada encima
            if let imagen = plan.movida ? ConsolaBasica.fondo(dibujo, pintura) : ConsolaBasica.carcasa(dibujo, pintura) {
                let sitio = estirado ?? plan.imagen
                Image(uiImage: imagen).resizable().interpolation(.high)
                    .frame(width: sitio.width, height: sitio.height)
                    .offset(x: sitio.minX, y: sitio.minY)
            }
            if plan.movida {
                MarcosMovidos(plan: plan, dibujo: dibujo, hoja: sueltas, nombre: "\(dibujo.clave)|\(pintura.hashValue)", encima: false)
            } else {
                ForEach(Array(plan.vidrios.enumerated()), id: \.offset) { _, c in VidrioPantalla(sitio: c) }
            }
        }
        .frame(width: tamano.width, height: tamano.height, alignment: .topLeading)
        .mask(Recortada(agujeros: plan.cristales).fill(style: FillStyle(eoFill: true)))
        .overlay(alignment: .topLeading) {
            if plan.movida, let sueltas {
                ZStack(alignment: .topLeading) {
                    MarcosMovidos(plan: plan, dibujo: dibujo, hoja: sueltas, nombre: "\(dibujo.clave)|\(pintura.hashValue)", encima: true)
                    botones
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Los botones pintados con su hueco en la carcasa, donde están ahora.
    private var botones: some View {
        ForEach(TeclaCarcasa.allCases, id: \.self) { t in
            if colocando || !plan.ocultas.contains(t), let s = plan.teclas[t], let suelta = BotonesBase.suelta(t, dibujo, pintura) {
                let aire: CGFloat = min(s.rx, s.ry) * (BotonesBase.sitio - 1)
                let r = s.rect.insetBy(dx: -aire, dy: -aire)
                Image(uiImage: suelta).resizable().interpolation(.high)
                    .frame(width: r.width, height: r.height)
                    .opacity(plan.ocultas.contains(t) ? AjusteMando.difuminado : 1)
                    .offset(x: r.minX, y: r.minY)
            }
        }
    }
}

extension DibujoEncima {
    private static let recortes = NSCache<NSString, UIImage>()

    /// Un trozo del dibujo (en píxeles), guardado para no recortarlo en cada vuelta.
    static func recortar(_ imagen: UIImage, archivo: String, _ r: CGRect) -> UIImage? {
        let clave = "\(archivo)|\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))" as NSString
        if let hecho = recortes.object(forKey: clave) { return hecho }
        guard let cg = imagen.cgImage else { return nil }
        let escala = CGFloat(cg.width) / imagen.size.width
        let px = CGRect(x: r.minX * escala, y: r.minY * escala, width: r.width * escala, height: r.height * escala).integral
        guard let trozo = cg.cropping(to: px) else { return nil }
        let hecho = UIImage(cgImage: trozo)
        recortes.setObject(hecho, forKey: clave)
        return hecho
    }

    /// El dibujo en muy pequeño: al estirarlo queda desenfocado.
    static func borrosa(_ imagen: UIImage, archivo: String) -> UIImage? {
        let clave = "borrosa|\(archivo)" as NSString
        if let hecha = recortes.object(forKey: clave) { return hecha }
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        // Las esquinas del dibujo son transparentes: solo se usa el centro
        let mini = UIGraphicsImageRenderer(size: CGSize(width: 14, height: 18), format: formato).image { _ in
            imagen.draw(in: CGRect(x: -4, y: -4, width: 22, height: 26))
        }
        recortes.setObject(mini, forKey: clave)
        return mini
    }

    /// El plástico de la carcasa con sus tres reflejos, para repetirlo sin que se noten las juntas.
    static func losa(_ imagen: UIImage, archivo: String, _ banda: CGRect, escala: CGFloat) -> UIImage? {
        let clave = "losa|\(archivo)|\(Int(banda.minX)),\(Int(banda.minY))|\(Int(escala * 1000))" as NSString
        if let hecha = recortes.object(forKey: clave) { return hecha }
        guard let trozo = recortar(imagen, archivo: archivo, banda)?.cgImage else { return nil }
        let w = max(8, (banda.width * escala).rounded())
        let h = max(4, (banda.height * escala).rounded())
        let losa = UIGraphicsImageRenderer(size: CGSize(width: w * 2, height: h * 2)).image { _ in
            let vueltas: [(UIImage.Orientation, CGFloat, CGFloat)] = [
                (.up, 0, 0), (.upMirrored, w, 0), (.downMirrored, 0, h), (.down, w, h),
            ]
            for (vuelta, x, y) in vueltas {
                UIImage(cgImage: trozo, scale: 1, orientation: vuelta).draw(in: CGRect(x: x, y: y, width: w, height: h))
            }
        }
        recortes.setObject(losa, forKey: clave)
        return losa
    }
}

/// Un rectángulo entero menos los agujeros.
struct Recortada: Shape {
    let agujeros: [CGRect]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect)
        // Uno a uno, porque pueden estar uno encima de otro
        for a in agujeros { p = p.subtracting(Path(a)) }
        return p
    }
}

// MARK: - Modo de imagen «Segura»

/// Un trozo de la imagen del núcleo colocado en su sitio.
/// La imagen que dibuja el procesador (DS, o 3DS en modo de emergencia). Cada pantalla es una capa
/// que enseña su trozo del marco: las imágenes llegan directas, sin rehacer la vista de SwiftUI.
final class PantallaSoftware: UIView {
    private var capas: [CALayer] = []
    var trozos: [Trozo] = [] { didSet { colocar() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    private func colocar() {
        while capas.count < trozos.count {
            let capa = CALayer()
            capa.magnificationFilter = .nearest
            capa.contentsGravity = .resize
            capa.actions = ["contents": NSNull(), "frame": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer.addSublayer(capa)
            capas.append(capa)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, capa) in capas.enumerated() {
            if i < trozos.count {
                capa.isHidden = false
                capa.frame = trozos[i].destino
                capa.contentsRect = trozos[i].origen
            } else {
                capa.isHidden = true
            }
        }
        CATransaction.commit()
    }

    func mostrar(_ imagen: CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Los filtros ya traen la imagen ampliada: el último paso a la pantalla va suave. La original no se mezcla nunca
        let ampliar: CALayerContentsFilter = EmuCore.shared.filtro == .original ? .nearest : .linear
        for capa in capas {
            if capa.magnificationFilter != ampliar { capa.magnificationFilter = ampliar }
            capa.contents = imagen
        }
        CATransaction.commit()
    }
}

struct VistaSoftware: UIViewRepresentable {
    let trozos: [Trozo]
    /// La que está en pantalla ahora (solo hay una partida a la vez)
    private static weak var actual: PantallaSoftware?

    static func mostrar(_ imagen: CGImage) { actual?.mostrar(imagen) }

    func makeUIView(context: Context) -> PantallaSoftware {
        let vista = PantallaSoftware(frame: .zero)
        Self.actual = vista
        return vista
    }

    func updateUIView(_ vista: PantallaSoftware, context: Context) {
        Self.actual = vista
        if vista.trozos != trozos { vista.trozos = trozos }
    }
}

// MARK: - Pantalla táctil

/// Solo se manda lo que toca la pantalla táctil; al soltar, se manda «soltar».
struct ZonaTactil: View {
    let destino: CGRect
    var forma: FormaPantallas = .tres

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: destino.width, height: destino.height)
            .seguirDedo { enviar($0, pulsado: true) } alSoltar: { punto, _ in enviar(punto, pulsado: false) }
            .offset(x: destino.minX, y: destino.minY)
    }

    private func enviar(_ punto: CGPoint, pulsado: Bool) {
        guard destino.width > 0, destino.height > 0 else { return }
        let local = CGRect(origin: .zero, size: destino.size)
        let p = forma.alMarco(punto, en: local)
        EmuCore.shared.tactilX(Float(p.x), y: Float(p.y), pulsado: pulsado)
    }
}
