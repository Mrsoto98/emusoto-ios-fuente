import PhotosUI
import SwiftUI
import UIKit

/// Aspecto de los botones dibujados por la app (sin carcasa), leído de los ajustes.
enum AspectoMandos {
    static var estilo: EstiloArte {
        EstiloArte(rawValue: UserDefaults.standard.string(forKey: "estilo") ?? "") ?? .clay
    }

    static var color: ColorCarcasa {
        let id = UserDefaults.standard.string(forKey: "color") ?? ColorCarcasa.lila.id
        return ColorCarcasa.de(id)
    }

    static var opacidad: Double {
        UserDefaults.standard.object(forKey: "opacidadBotones") as? Double ?? 0.75
    }
}

extension Arte {
    private static let miniaturas = NSCache<NSString, UIImage>()

    /// Una versión pequeña del dibujo (las carcasas son grandes y en una galería ocuparían mucha memoria).
    static func miniatura(_ nombre: String, carpeta: String, ancho: CGFloat) -> UIImage? {
        // La miniatura hecha va siempre en la app, para elegir una carcasa antes de descargarla
        let suyo = DibujoCarcasa.archivo(nombre)
        let entero = url(suyo, carpeta: carpeta)
        let clave = "\(carpeta)/\(nombre)/\(Int(ancho))/\(entero != nil)" as NSString
        if let hecha = miniaturas.object(forKey: clave) { return hecha }
        guard let archivo = entero ?? Bundle.main.url(forResource: suyo, withExtension: "webp", subdirectory: "\(carpeta)/mini"),
              let entera = UIImage(contentsOfFile: archivo.path) else { return nil }
        let original = Carcasas.estirar(entera, nombre, carpeta: carpeta)
        let escala = UIScreen.main.scale
        let tamano = CGSize(width: ancho * escala, height: ancho * escala * original.size.height / original.size.width)
        guard var pequena = original.preparingThumbnail(of: tamano) else { return nil }
        if carpeta == "Carcasas", let dibujo = Carcasas.deClave(nombre) { pequena = NombreCarcasa.poner(en: pequena, dibujo) }
        miniaturas.setObject(pequena, forKey: clave)
        return pequena
    }
}

/// El editor «Tu consola», encima de las pantallas del juego, como en Android: carcasas, sin carcasa, pantallas y botones.
struct EditorConsola: View {
    let tumbado: Bool
    let consola: Consola
    let alAcabar: () -> Void
    /// Mover los botones y las pantallas a mano, con o sin carcasa
    let alColocar: () -> Void
    /// Devolver a su sitio lo movido en el modo que se está viendo
    let alRestablecer: () -> Void

    /// - Parameter juego: al que se está jugando, que puede tener su propia carcasa
    init(tumbado: Bool, consola: Consola = .tres, juego: Juego? = nil, pestana: Binding<Pestana>, alAcabar: @escaping () -> Void,
         alColocar: @escaping () -> Void, alRestablecer: @escaping () -> Void) {
        _pestana = pestana
        self.tumbado = tumbado
        self.consola = consola
        self.alAcabar = alAcabar
        self.alColocar = alColocar
        self.alRestablecer = alRestablecer
        _tema = AppStorage(wrappedValue: Consola.temaInicial, CarcasaJuego.claveTema(juego, consola: consola))
        _ultimoTema = AppStorage(wrappedValue: "clasica", consola.claveTemaGuardado)
        _cambiadas = AppStorage(wrappedValue: false, consola.claveCambiadas)
        _modoV = AppStorage(wrappedValue: consola.modoVertical.rawValue, consola.claveModoV)
        _modoH = AppStorage(wrappedValue: consola.modoHorizontal.rawValue, consola.claveModoH)
        _colorId = AppStorage(ClavesAspecto.color, de: consola)
        _estiloId = AppStorage(ClavesAspecto.estilo, de: consola)
        _dibujoId = AppStorage(ClavesAspecto.dibujo, de: consola)
        _fotoFondo = AppStorage(FotoFondo.clave, de: consola)
        _materialId = AppStorage(MaterialCarcasa.clave, de: consola)
        _paletaId = AppStorage(PaletaBotones.clave, de: consola)
        _tipoBotones = AppStorage(TipoBotones.clave, de: consola)
    }

    enum Pestana: String, CaseIterable {
        case carcasas = "Carcasas", sinCarcasa = "Sin carcasa", pantallas = "Pantallas", botones = "Botones"

        /// La que se abre primero: sin una carcasa puesta, la de elegir los colores
        static func primera(tema: String) -> Pestana {
            tema.isEmpty || tema == Carcasas.basica ? .sinCarcasa : .carcasas
        }
    }

    @AppStorage private var tema: String
    @AppStorage private var ultimoTema: String
    @AppStorage private var cambiadas: Bool
    @AppStorage private var modoV: String
    @AppStorage private var modoH: String
    @AppStorage private var colorId: String
    @AppStorage private var estiloId: String
    @AppStorage(Vibracion.clave) private var vibracion = true
    @AppStorage private var dibujoId: String
    @AppStorage private var fotoFondo: Double
    @AppStorage private var materialId: String
    @AppStorage private var paletaId: String
    @AppStorage private var tipoBotones: String
    @State private var eligiendoFoto: PhotosPickerItem?
    @State private var preguntando = false
    @ObservedObject private var descargas = DescargasCarcasas.shared
    /// La última carcasa que se ha tocado
    @State private var pedida: String?
    /// La de «Mis consolas» que espera a que se descargue su carcasa
    @State private var guardadaPedida: String?
    /// El color que se está eligiendo, hasta que se aplica
    @State private var colorLibre: Color?
    @AppStorage(GiroPantalla.clave) private var giro = GiroPantalla.automatica.rawValue
    @AppStorage(BotonesCarcasa.claveCambios) private var cambiosBotones = 0
    @AppStorage(BordeCarcasa.claveCambios) private var cambiosMarco = 0
    @Binding private var pestana: Pestana

    private var color: ColorCarcasa { ColorCarcasa.de(colorId) }
    /// Lleva una de las carcasas de la galería, que tienen sus propios colores
    private var conCarcasa: Bool { !tema.isEmpty && tema != Carcasas.basica }
    private var pintura: PinturaCarcasa {
        PinturaCarcasa(color: color, paleta: PaletaBotones(rawValue: paletaId) ?? .candy, material: MaterialCarcasa(rawValue: materialId) ?? .plastic,
                       dibujo: DibujoFondo(rawValue: dibujoId) ?? .lisa, estilo: EstiloArte(rawValue: estiloId) ?? .clay, foto: fotoFondo,
                       botones: TipoBotones(rawValue: tipoBotones) ?? .rubber)
    }
    private let fondo = Color(hex: 0x1F1933)
    private let tarjeta = Color(hex: 0x2E2747)
    private let tenue = Tinta.cream.opacity(0.65)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(consola.nombre)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                Spacer()
                icono("rotate.right") { girar() }
                Button(action: alAcabar) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(Tinta.ink)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Tinta.amber))
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0xB8741A)).offset(y: 3))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
            .padding(.bottom, 8)

            HStack(spacing: 4) {
                ForEach(Pestana.allCases, id: \.self) { p in
                    Text(T(p.rawValue))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(p == pestana ? .white : tenue)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(p == pestana ? Color(hex: 0x7B3FE4) : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture { pestana = p }
                }
            }
            .padding(4)
            .background(Capsule().fill(tarjeta))

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch pestana {
                    case .carcasas: opcionesCarcasas
                    case .sinCarcasa: opcionesSinCarcasa
                    case .pantallas: opcionesPantallas
                    case .botones: opcionesBotones
                    }
                    // Lo que se acaba de cambiar se puede guardar desde cualquier pestaña
                    if pestana != .carcasas { misConsolas(conLista: false).padding(.top, 10) }
                }
                .padding(.top, 10)
                .padding(.bottom, 14)
            }
        }
        .foregroundStyle(Tinta.cream)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(fondo))
        .preguntaRestablecer($preguntando, tumbado: tumbado, alRestablecer)
        .onChange(of: pintura) { _, _ in ClavesAspecto.fijar(consola) }
    }

    private func icono(_ nombre: String, accion: @escaping () -> Void) -> some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            Image(systemName: nombre)
                .font(.system(size: 17, weight: .heavy))
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 14).fill(tarjeta))
        }
        .buttonStyle(.plain)
    }

    private func pista(_ texto: String) -> some View {
        Text(T(texto))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(tenue)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func titulo(_ texto: String) -> some View {
        Text(T(texto))
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .padding(.top, 6)
    }

    // MARK: Pestañas

    private var opcionesCarcasas: some View {
        let modo = ModoPantallas(rawValue: tumbado ? modoH : modoV) ?? .iguales
        let familia = consola.familia(tumbado: tumbado, modo: modo)
        let ancho: CGFloat = tumbado ? 120 : 82
        return VStack(alignment: .leading, spacing: 10) {
            misConsolas(conLista: true)
            titulo("Carcasas")
            pista("Consolas de verdad para jugar. Cada una tiene su versión en vertical y en horizontal, para cada modo de pantallas.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: ancho), spacing: 8)], spacing: 8) {
                ForEach(Carcasas.galeria(familia: familia)) { t in
                    casilla(t.nombre, elegida: tema == t.id) {
                        if let mini = Arte.miniatura("\(familia)-\(t.id)", carpeta: "Carcasas", ancho: ancho) {
                            Image(uiImage: mini).resizable().scaledToFit()
                                .overlay { EstadoDescarga(tema: t.id) }
                        }
                    } accion: { elegir(t.id) }
                }
            }
            if descargas.fallida != nil { pista(DescargasCarcasas.avisoFallo) }
            if conCarcasa { interruptorMarco(tema) }
        }
    }

    /// Las que el usuario ha guardado con un nombre
    private func misConsolas(conLista: Bool) -> some View {
        MisConsolas(consola: consola, tumbado: tumbado, tema: tema, conLista: conLista, esperando: guardadaPedida, alPoner: poner)
    }

    /// Todo lo que solo se ve cuando se juega sin carcasa.
    private var opcionesSinCarcasa: some View {
        VStack(alignment: .leading, spacing: 10) {
            elegirSinCarcasa
            titulo("Material")
            materialesBasica
            titulo("Color")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 8)], spacing: 8) {
                ForEach(ColorCarcasa.todos) { c in
                    Circle()
                        .fill(Color(hex: c.base))
                        .overlay(Circle().stroke(Color.white, lineWidth: c.id == colorId ? 3 : 0).padding(-3))
                        .frame(width: 40, height: 40)
                        .padding(3)
                        .contentShape(Circle())
                        .onTapGesture {
                            Vibracion.toque()
                            colorId = c.id
                            quitarCarcasa()
                        }
                }
            }
            titulo("Colores mezclados")
            ColoresMezclados(elegido: color, texto: .white) { c in
                colorId = c.id
                quitarCarcasa()
            }
            ColorPicker(selection: Binding(get: { colorLibre ?? Color(hex: color.base) }, set: { colorLibre = $0 }), supportsOpacity: false) {
                Text(T("Cualquier otro color")).font(.system(size: 15, weight: .bold, design: .rounded))
            }
            // Al arrastrar cambia muchas veces por segundo, y pintar la consola entera cuesta: se espera a que pare
            .task(id: colorLibre) {
                guard let elegido = colorLibre else { return }
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                colorId = ColorCarcasa.propio(elegido.hex).id
                quitarCarcasa()
                colorLibre = nil
            }
            titulo("Tipo de botones")
            tiposBotones
            // La madera y el latón solo tienen un color
            if pintura.botones.colorPropio == nil {
                titulo("Botones")
                paletas
            }
            titulo("Dibujo")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
                ForEach(DibujoFondo.allCases) { d in
                    casilla(d.nombre, elegida: pintura.dibujo == d && fotoFondo == 0) {
                        if let muestra = ConsolaBasica.muestra(PinturaCarcasa(color: color, dibujo: d)) {
                            Image(uiImage: muestra).resizable()
                                .frame(height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    } accion: {
                        dibujoId = d.rawValue
                        fotoFondo = 0
                        quitarCarcasa()
                    }
                }
            }
            titulo("Tu foto")
            HStack(spacing: 8) {
                PhotosPicker(selection: $eligiendoFoto, matching: .images) {
                    HStack(spacing: 8) {
                        Image(systemName: "photo.fill")
                        Text(T(fotoFondo > 0 ? "Cambiar la foto" : "Elegir una foto"))
                        Spacer()
                    }
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tinta.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Tinta.amber))
                }
                if fotoFondo > 0 {
                    Button {
                        Vibracion.toque()
                        fotoFondo = 0
                    } label: {
                        Image(systemName: "trash.fill")
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 14).fill(tarjeta))
                    }
                    .buttonStyle(.plain)
                }
            }
            pista("Tu foto tapa el color y el dibujo.")
            .onChange(of: eligiendoFoto) { _, item in
                guard let item else { return }
                Task {
                    if let datos = try? await item.loadTransferable(type: Data.self), let nueva = FotoFondo.guardar(datos) {
                        fotoFondo = nueva
                        quitarCarcasa()
                    }
                    eligiendoFoto = nil
                }
            }
            interruptorMarco(Carcasas.basica)
        }
    }

    /// El marco con brillo que la app pone alrededor de la carcasa, con sus colores.
    private func interruptorMarco(_ de: String) -> some View {
        // Se lee para que el interruptor cambie al tocarlo
        let puesto = cambiosMarco >= 0 && BordeCarcasa.puesto(de)
        return Toggle(isOn: Binding(get: { puesto }, set: { BordeCarcasa.poner($0, de) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Marco de la consola")).font(.system(size: 15, weight: .bold, design: .rounded))
                pista("Un borde brillante alrededor, con los colores que lleve la consola.")
            }
        }
        .tint(Color(hex: color.base))
        .padding(.top, 6)
    }

    /// Jugar con carcasa o sin ella.
    @ViewBuilder
    private var elegirSinCarcasa: some View {
        Toggle(isOn: Binding(get: { !conCarcasa }, set: { if $0 { quitarCarcasa(Carcasas.basica) } else { elegir(ultimoTema) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Jugar sin carcasa").font(.system(size: 15, weight: .bold, design: .rounded))
                pista(conCarcasa ? "Ahora llevas una carcasa. Si cambias algo de aquí, se quita."
                      : "Tu consola básica, con el color y el material que elijas.")
            }
        }
        .tint(Color(hex: color.base))
    }

    /// Los colores no se notan en las carcasas de la galería: al cambiarlos se pasa a la consola básica.
    private func quitarCarcasa() {
        if conCarcasa || pedida != nil { quitarCarcasa(Carcasas.basica) }
    }

    private var materialesBasica: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
            ForEach(MaterialCarcasa.allCases) { m in
                casilla(m.nombre, elegida: pintura.material == m && !conCarcasa) {
                    if let muestra = ConsolaBasica.muestra(PinturaCarcasa(color: color, material: m)) {
                        Image(uiImage: muestra).resizable()
                            .frame(height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                } accion: {
                    materialId = m.rawValue
                    quitarCarcasa()
                }
            }
        }
    }

    /// De qué están hechos los botones, con los colores elegidos
    private var tiposBotones: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
            ForEach(TipoBotones.allCases) { b in
                casilla(b.nombre, elegida: tipoBotones == b.rawValue && !conCarcasa) {
                    if let muestra = ConsolaBasica.muestraBotones(PinturaCarcasa(color: color, paleta: pintura.paleta, botones: b)) {
                        Image(uiImage: muestra).resizable().scaledToFit().frame(height: 46)
                    }
                } accion: {
                    tipoBotones = b.rawValue
                    quitarCarcasa()
                }
            }
        }
    }

    /// Colores de X, Y, A y B en la consola básica
    private var paletas: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
            ForEach(PaletaBotones.allCases) { p in
                casilla(p.nombre, elegida: paletaId == p.rawValue && !conCarcasa) {
                    ZStack {
                        ForEach(Array(p.caras(color).enumerated()), id: \.offset) { i, cara in
                            Circle().fill(Color(hex: cara))
                                .frame(width: 18, height: 18)
                                .offset(x: [0, -15, 15, 0][i], y: [-15, 0, 0, 15][i])
                        }
                    }
                    .frame(width: 50, height: 50)
                } accion: {
                    paletaId = p.rawValue
                    quitarCarcasa()
                }
            }
        }
    }

    private var opcionesPantallas: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !consola.unica {
                titulo("Con el móvil en vertical")
                modos(tumbado: false, elegido: $modoV)
                titulo("Con el móvil en horizontal")
                modos(tumbado: true, elegido: $modoH)
                Toggle(isOn: $cambiadas) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cambiar el orden").font(.system(size: 15, weight: .bold, design: .rounded))
                        pista("La pantalla táctil va en el sitio de la de arriba, y al revés.")
                    }
                }
                .tint(Color(hex: color.base))
                .padding(.top, 4)
            }
            botonColocar
            titulo("Giro de la pantalla")
            HStack(spacing: 4) {
                ForEach(GiroPantalla.allCases) { g in
                    Text(g.nombre)
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(giro == g.rawValue ? .white : tenue)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(giro == g.rawValue ? Color(hex: 0x7B3FE4) : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Vibracion.toque()
                            giro = g.rawValue
                        }
                }
            }
            .padding(4)
            .background(Capsule().fill(tarjeta))
            botonRestablecer
        }
    }

    private var opcionesBotones: some View {
        VStack(alignment: .leading, spacing: 10) {
            botonColocar
            Toggle(isOn: $vibracion) {
                Text("Vibrar al tocar").font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .tint(Color(hex: color.base))
            if conCarcasa { estilosBotones }
            botonRestablecer
        }
    }

    private var hojaBotones: String { BotonesCarcasa.hoja(tema, consola) }

    /// Los botones que la app añade a la carcasa. No sale nada si no trae los suyos.
    @ViewBuilder private var estilosBotones: some View {
        let opciones: [Int] = BotonesCarcasa.opciones(hojaBotones)
        if !opciones.isEmpty {
            // Cambia al elegir otros, para marcarlos
            let elegido: Int = cambiosBotones >= 0 ? BotonesCarcasa.elegido(hojaBotones) : 1
            titulo("Estilo de los botones de la app")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(opciones, id: \.self) { o in
                    casilla(BotonesCarcasa.nombre(o), elegida: o == elegido) {
                        HStack(spacing: 6) {
                            muestraBoton(.SPEED, "forward.fill", o)
                            muestraBoton(.MENU, "line.3.horizontal", o)
                        }
                    } accion: { BotonesCarcasa.elegir(o, hojaBotones) }
                }
            }
        }
    }

    private func muestraBoton(_ pieza: BotonesCarcasa.Pieza, _ icono: String, _ opcion: Int) -> some View {
        BotonUtil(icono: icono, pieza: pieza, lado: 40) {}
            .environment(\.botonesCarcasa, BotonesCarcasa.de(hojaBotones, opcion: opcion))
            .allowsHitTesting(false)
    }

    /// Abajo del todo y con su nombre, para no tocarlo sin querer. Pregunta antes.
    private var botonRestablecer: some View {
        Button {
            Vibracion.toque()
            preguntando = true
        } label: {
            Text("Restablecer posiciones y tamaños")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(tarjeta))
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    private var botonColocar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Vibracion.toque()
                alColocar()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "hand.draw.fill")
                    Text("Mover botones y pantallas")
                    Spacer()
                }
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(Tinta.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Tinta.amber))
            }
            .buttonStyle(.plain)
            pista("Muévelos con el dedo y cambia su tamaño, también con carcasa. Se guarda aparte en vertical, en horizontal y en cada modo de pantallas.")
        }
        .padding(.top, 4)
    }

    private func modos(tumbado: Bool, elegido: Binding<String>) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: tumbado ? 2 : 4), spacing: 8) {
            ForEach(ModoPantallas.allCases) { m in
                casilla(m.nombre, elegida: elegido.wrappedValue == m.rawValue) {
                    MiniConsola(consola: consola, tema: tema, modo: m, tumbado: tumbado, cambiadas: cambiadas, pintura: pintura)
                } accion: { elegido.wrappedValue = m.rawValue }
            }
        }
    }

    private func casilla<D: View>(_ nombre: String, elegida: Bool, @ViewBuilder dibujo: () -> D, accion: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            dibujo()
                .frame(maxWidth: .infinity, minHeight: 60)
            Text(T(nombre))
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(elegida ? Color.white : .clear, lineWidth: 2.5))
        .contentShape(Rectangle())
        .onTapGesture {
            Vibracion.toque()
            accion()
        }
    }

    // MARK: Acciones

    /// Si se estaba descargando una carcasa, ya no se pone.
    private func quitarCarcasa(_ otra: String) {
        pedida = nil
        guardadaPedida = nil
        tema = otra
    }

    /// Una de «Mis consolas», tal como se guardó. Si su carcasa ya no está en el móvil, se descarga antes.
    private func poner(_ guardada: ConsolaGuardada) {
        let suyo = ConsolasGuardadas.tema(guardada.aspecto, consola)
        guard !suyo.isEmpty, suyo != Carcasas.basica else {
            ConsolasGuardadas.poner(guardada.aspecto, en: consola)
            return quitarCarcasa(suyo)
        }
        pedida = suyo
        guardadaPedida = guardada.id
        Task {
            let lista = await descargas.traer(suyo)
            guard guardadaPedida == guardada.id else { return }
            guardadaPedida = nil
            guard lista else { return }
            pedida = nil
            ConsolasGuardadas.poner(guardada.aspecto, en: consola)
            tema = suyo
            ultimoTema = suyo
        }
    }

    /// Se pone cuando está descargada. Si mientras tanto se toca otra, vale la última.
    private func elegir(_ id: String) {
        pedida = id
        guardadaPedida = nil
        Task {
            guard await descargas.traer(id), pedida == id else { return }
            pedida = nil
            tema = id
            ultimoTema = id
        }
    }

    /// Gira la pantalla para ver y cambiar la otra orientación.
    private func girar() {
        guard let escena = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        // Si estaba fijada en un sentido, se suelta para poder girar
        if giro != GiroPantalla.automatica.rawValue { giro = GiroPantalla.automatica.rawValue }
        DelegadoApp.permitir(.allButUpsideDown)
        let nueva: UIInterfaceOrientationMask = tumbado ? .portrait : .landscapeRight
        escena.requestGeometryUpdate(.iOS(interfaceOrientations: nueva)) { _ in }
    }
}
