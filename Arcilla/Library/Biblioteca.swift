import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation

/// Un juego de la carpeta de la app (Archivos → En mi iPhone → emusoto).
struct Juego: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var nombre: String { url.deletingPathExtension().lastPathComponent }
    var consola: Consola { Consola.de(url) ?? .tres }
    /// Lo que se escribe en su cartucho: la Game Boy y la Game Boy Color van aparte
    var etiqueta: String { PortadasGameBoy.modelo(de: url)?.etiqueta ?? consola.etiqueta }
}

enum Juegos {
    /// Formatos que se abren (los de 3DS, descifrados)
    static var extensiones: Set<String> { Consola.todasLasExtensiones }

    static var carpeta: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var registro: URL { carpeta.appendingPathComponent("registro.txt") }

    static func listar() -> [Juego] {
        let archivos = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        return archivos
            .filter { extensiones.contains($0.pathExtension.lowercased()) }
            .map(Juego.init)
            .sorted { $0.nombre.localizedCaseInsensitiveCompare($1.nombre) == .orderedAscending }
    }

    enum Fallo: LocalizedError {
        case sinJuego(String)
        var errorDescription: String? {
            switch self { case .sinJuego(let texto): texto }
        }
    }

    /// Copia un juego elegido en Archivos a la carpeta de la app. Si es un .zip o un .7z, saca el juego de dentro.
    /// Tarda con juegos grandes: llamar fuera del hilo principal. Devuelve los nombres añadidos.
    /// `alDescomprimir` recibe cuánto lleva, que cambia solo, y nada al acabar.
    /// - Parameter como: con qué nombre se queda, si no es el suyo
    static func importar(_ origen: URL, como: String? = nil, alDescomprimir: (Progress?) -> Void = { _ in }) throws -> [String] {
        let acceso = origen.startAccessingSecurityScopedResource()
        defer { if acceso { origen.stopAccessingSecurityScopedResource() } }

        // Pide el archivo a su app (iCloud, Drive…) y espera a que esté descargado del todo
        var resultado: Result<[String], Error> = .success([])
        var errorCoordinar: NSError?
        NSFileCoordinator().coordinate(readingItemAt: origen, options: [.withoutChanges], error: &errorCoordinar) { url in
            resultado = Result { try importarYa(url, nombre: como ?? origen.lastPathComponent, alDescomprimir) }
        }
        if let errorCoordinar { throw errorCoordinar }
        return try resultado.get()
    }

    private static func importarYa(_ url: URL, nombre: String, _ alDescomprimir: (Progress?) -> Void) throws -> [String] {
        let fm = FileManager.default
        let ext = (nombre as NSString).pathExtension.lowercased()
        if extensiones.contains(ext) {
            try mover(url, a: nombre, copiar: true)
            return [nombre]
        }
        guard ["zip", "7z"].contains(ext) else { throw rechazo(ext) }

        let temporal = fm.temporaryDirectory.appendingPathComponent("zip-\(UUID().uuidString)")
        try fm.createDirectory(at: temporal, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temporal) }
        let progreso = Progress(totalUnitCount: 0)
        alDescomprimir(progreso)
        defer { alDescomprimir(nil) }
        var encontrados: [URL] = []
        var otras: Set<String> = []
        // Por dentro, que algunos llevan la extensión cambiada
        if Emu7zEs(url.path) {
            otras = try Siete.sacar(url, a: temporal, progreso: progreso) { extensiones.contains($0) }
        } else {
            try fm.unzipItem(at: url, to: temporal, progress: progreso)
        }
        if let lista = fm.enumerator(at: temporal, includingPropertiesForKeys: nil) {
            for case let archivo as URL in lista {
                let e = archivo.pathExtension.lowercased()
                if archivo.lastPathComponent.hasPrefix(".") || archivo.path.contains("__MACOSX") { continue }
                if extensiones.contains(e) { encontrados.append(archivo) } else if !e.isEmpty { otras.insert(e) }
            }
        }
        if encontrados.isEmpty { throw rechazo(otras.contains("cia") ? "cia" : (otras.first ?? ext)) }
        return try encontrados.map { archivo in
            let suNombre = archivo.lastPathComponent
            // Los programas de PSP se llaman todos EBOOT.PBP: se les pone el nombre de su carpeta, o el del archivo comprimido, para que no se pisen
            var puesto = suNombre
            if suNombre.lowercased() == "eboot.pbp" {
                let madre = archivo.deletingLastPathComponent()
                let suelto = madre.lastPathComponent == temporal.lastPathComponent
                puesto = (suelto ? (nombre as NSString).deletingPathExtension : madre.lastPathComponent) + ".pbp"
            }
            try mover(archivo, a: puesto, copiar: false)
            return puesto
        }
    }

    private static func mover(_ url: URL, a nombre: String, copiar: Bool) throws {
        let fm = FileManager.default
        let destino = carpeta.appendingPathComponent(nombre)
        // Primero se copia entero aparte: si falla (por ejemplo, sin sitio), el que ya estaba se queda como estaba
        let parte = fm.temporaryDirectory.appendingPathComponent("juego-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: parte) }
        if copiar { try fm.copyItem(at: url, to: parte) } else { try fm.moveItem(at: url, to: parte) }
        if fm.fileExists(atPath: destino.path) {
            _ = try fm.replaceItemAt(destino, withItemAt: parte)
        } else {
            try fm.moveItem(at: parte, to: destino)
        }
        Portadas.olvidar(destino)
    }

    /// Los momentos y los trucos iban solo por el nombre del juego. Si hay dos que se llaman igual no se sabe de cuál son: cada uno
    /// se queda con una copia, y su motor no abre lo que no es suyo.
    static func traerAntiguo(_ viejo: URL, a nuevo: URL, de juego: Juego) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: viejo.path), !fm.fileExists(atPath: nuevo.path) else { return }
        // Un juego puede llamarse como una de las carpetas nuevas («gba»)
        guard !extensiones.contains(viejo.lastPathComponent.lowercased()) else { return }
        try? fm.createDirectory(at: nuevo.deletingLastPathComponent(), withIntermediateDirectories: true)
        if listar().contains(where: { $0.nombre == juego.nombre && $0.url != juego.url }) {
            try? fm.copyItem(at: viejo, to: nuevo)
        } else {
            try? fm.moveItem(at: viejo, to: nuevo)
        }
    }

    private static func rechazo(_ ext: String) -> Fallo {
        if ext == "cia" {
            return .sinJuego(T("Es un archivo .cia (un instalador). emusoto de momento abre juegos .3ds o .cci descifrados."))
        }
        return .sinJuego(String(format: T("Ahí no hay ningún juego que emusoto pueda abrir (.3ds, .cci, .nds, .gba, .gb, .gbc, .iso, .cso, .chd o .pbp). He encontrado: .%@"), ext))
    }
}

enum Pestana: String, CaseIterable {
    case juegos, aspecto, mandos, ayuda, ajustes

    var nombre: String {
        switch self {
        case .juegos: T("Juegos")
        case .aspecto: T("Aspecto")
        case .mandos: T("Mandos")
        case .ayuda: T("Ayuda")
        case .ajustes: T("Ajustes")
        }
    }

    /// En Assets, hecho con arte/scripts/mkbarra.py de Android. Con `_on`, el de la pestaña elegida
    var icono: String {
        switch self {
        case .juegos: "tab_games"
        case .aspecto: "tab_looks"
        case .mandos: "tab_gamepads"
        case .ayuda: "tab_help"
        case .ajustes: "tab_settings"
        }
    }
}

/// Colores de la interfaz según el modo claro u oscuro (LibraryColors en Android).
struct ColoresUI {
    let texto: Color
    let tenue: Color
    let tarjeta: Color
    let borde: Color
    let fondo: Color

    init(_ esquema: ColorScheme) {
        if esquema == .dark {
            texto = Tinta.cream
            tenue = Tinta.cream.opacity(0.65)
            tarjeta = Color(hex: 0x2E2747)
            borde = Color(hex: 0x1C1730)
            fondo = Color(hex: 0x1B1630)
        } else {
            texto = Tinta.ink
            tenue = Tinta.ink.opacity(0.6)
            tarjeta = Color.white.opacity(0.85)
            borde = Color(hex: 0xD9CBB0)
            fondo = Tinta.cream
        }
    }
}

/// Botón de arcilla: cara de color con un canto más oscuro debajo (ClayButton en Android).
struct BotonArcilla<Contenido: View>: View {
    let cara: Color
    let canto: Color
    var radio: CGFloat = 18
    var fondo: CGFloat = 5
    let accion: () -> Void
    @ViewBuilder let contenido: () -> Contenido
    @State private var pulsado = false

    var body: some View {
        contenido()
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: radio).fill(cara))
            .offset(y: pulsado ? fondo : 0)
            .background(RoundedRectangle(cornerRadius: radio).fill(canto).offset(y: fondo))
            .padding(.bottom, fondo)
            .contentShape(Rectangle())
            .onTapGesture {
                Vibracion.toque()
                accion()
            }
            .onLongPressGesture(minimumDuration: 10, pressing: { pulsado = $0 }, perform: {})
            .animation(.easeOut(duration: 0.08), value: pulsado)
    }
}

/// La pantalla de inicio: estantería, aspecto y ajustes, con la barra de pestañas abajo.
struct Biblioteca: View {
    @Binding var estilo: EstiloArte
    @Binding var carcasa: ColorCarcasa

    @Environment(\.colorScheme) private var esquema
    @State private var pestana = Pestana.juegos
    @Namespace private var isla

    var body: some View {
        let colores = ColoresUI(esquema)
        Group {
            switch pestana {
            case .juegos: Estanteria(estilo: estilo, carcasa: carcasa, colores: colores)
            case .aspecto: PaginaAspecto(estilo: $estilo, carcasa: $carcasa, colores: colores)
            case .mandos: PaginaMandos(estilo: estilo, colores: colores)
            case .ayuda: PaginaAyuda(colores: colores)
            case .ajustes: PaginaAjustes(estilo: estilo, colores: colores) { pestana = .aspecto }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // La barra flota sobre las páginas, que se ven pasar por debajo y al final dejan su hueco
        .safeAreaInset(edge: .bottom, spacing: 0) { barra(colores) }
        // El estante va de fondo: es más grande que la pantalla y no puede empujar lo demás
        .background {
            colores.fondo
                .overlay {
                    if let estante = Arte.imagen(estilo.pieza("shelf")) {
                        Image(uiImage: estante)
                            .resizable()
                            .scaledToFill()
                            .opacity(esquema == .dark ? 0.12 : 1)
                    }
                }
                .clipped()
                .ignoresSafeArea()
        }
        // El teclado del buscador no sube la barra
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// Las pestañas, en una isla translúcida (HomeBar en Android).
    private func barra(_ colores: ColoresUI) -> some View {
        let oscuro = esquema == .dark
        return HStack(spacing: 0) {
            ForEach(Pestana.allCases, id: \.self) { p in
                let activa = p == pestana
                Button {
                    Vibracion.toque()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { pestana = p }
                } label: {
                    VStack(spacing: 1) {
                        Image(activa ? p.icono + "_on" : p.icono)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 30, height: 30)
                        Text(p.nombre)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(activa ? colores.texto : colores.tenue)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if activa {
                            Capsule().fill(Color(hex: carcasa.base).opacity(oscuro ? 0.42 : 0.3))
                                .matchedGeometryEffect(id: "elegida", in: isla)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(activa ? [.isSelected] : [])
            }
        }
        .padding(6)
        .frame(height: 64)
        .frame(maxWidth: 460)
        .background(Capsule().fill((oscuro ? Color(hex: 0x352D52) : .white).opacity(0.55)))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(oscuro ? 0.26 : 0.9), .white.opacity(oscuro ? 0.05 : 0.4)],
                                                  startPoint: .top, endPoint: .bottom))
        }
        .shadow(color: .black.opacity(oscuro ? 0.45 : 0.16), radius: 12, y: 6)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
    }
}

/// Dónde está cada cartucho en la pantalla. No es un estado: cambiar no tiene que volver a pintar la estantería.
final class SitiosEstante {
    var cartuchos: [URL: CGRect] = [:]
}

/// Un juego que se va a abrir. Desde «Seguir» vuelve solo a donde se dejó.
private struct Entrada: Identifiable {
    let juego: Juego
    var continuar = false
    /// Antes hay que soplar el cartucho
    var soplido: SitioSoplido?
    var id: URL { juego.id }
}

/// Cómo se ordena la estantería (SortingMode en Android).
enum OrdenEstante: String {
    case consola, recientes, alfabetico

    static let clave = "ordenEstante"

    var texto: String {
        switch self {
        case .consola: "Por consola"
        case .recientes: "Jugados hace poco"
        case .alfabetico: "Alfabéticamente"
        }
    }

    /// Son pocos, así que con cada toque se pasa al siguiente
    var siguiente: OrdenEstante {
        switch self {
        case .consola: .recientes
        case .recientes: .alfabetico
        case .alfabetico: .consola
        }
    }
}

/// La estantería: tarjeta de «Seguir», los juegos en su marco y el botón de añadir.
struct Estanteria: View {
    let estilo: EstiloArte
    let carcasa: ColorCarcasa
    let colores: ColoresUI

    @AppStorage("graficos3ds") private var graficos = EmuGraficos.vulkan.rawValue
    @Environment(\.colorScheme) private var esquema
    @AppStorage("marcoJuegos") private var marco = Marcos.inicial
    @AppStorage(OrdenEstante.clave) private var orden = OrdenEstante.consola

    @Environment(\.scenePhase) private var fase
    @State private var juegos: [Juego] = []
    @State private var importando = false
    @State private var jugando: Entrada?
    @State private var sitios = SitiosEstante()
    @State private var elegido: Juego?
    @State private var aviso: String?
    @State private var copiando = false
    /// Cuánto lleva el .zip o el .7z que se está abriendo
    @State private var descomprimiendo: Progress?
    @State private var buscando = false
    @State private var busqueda = ""
    @FocusState private var escribiendo: Bool
    /// nil: todas
    @State private var consola: Consola?

    private var consolas: [Consola] { Consola.allCases.reversed().filter { c in juegos.contains { $0.consola == c } } }

    /// Los de la consola elegida (o los que casan con lo buscado), en su orden
    private var ordenados: [Juego] {
        var lista = juegos
        let texto = busqueda.trimmingCharacters(in: .whitespaces)
        if buscando, !texto.isEmpty {
            lista = lista.filter { $0.nombre.localizedStandardContains(texto) }
        } else if let consola, consolas.contains(consola) {
            lista = lista.filter { $0.consola == consola }
        }
        switch orden {
        // La lista ya viene por nombre
        case .alfabetico: return lista
        case .consola: return consolas.flatMap { c in lista.filter { $0.consola == c } }
        case .recientes: return lista.sorted { (Historial.ultimaVez($0) ?? .distantPast) > (Historial.ultimaVez($1) ?? .distantPast) }
        }
    }

    /// Con una sola consola a la vista no hace falta poner su nombre
    private var porConsolas: Bool {
        orden == .consola && !buscando && consolas.count > 1 && !(consola.map(consolas.contains) ?? false)
    }

    private var ultimo: Juego? {
        juegos.filter { Historial.ultimaVez($0) != nil }.max { Historial.ultimaVez($0)! < Historial.ultimaVez($1)! }
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    cabecera
                    if let ultimo, !buscando { TarjetaSeguir(juego: ultimo, marco: marco, carcasa: carcasa) { jugando = Entrada(juego: ultimo, continuar: true) } }
                    if !buscando {
                        tituloEstante
                        if consolas.count > 1 { filtros }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 16) {
                        if porConsolas {
                            let lista = ordenados
                            ForEach(consolas) { c in
                                Section {
                                    enEstante(lista.filter { $0.consola == c })
                                } header: {
                                    Text(c.nombreCompleto)
                                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                                        .foregroundStyle(colores.texto)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 4)
                                }
                            }
                        } else {
                            enEstante(ordenados)
                        }
                        if !buscando { anadir }
                    }
                    if buscando && ordenados.isEmpty { pista("No hay ningún juego con ese nombre.") }
                    if juegos.isEmpty {
                        VStack(spacing: 10) {
                            Mascota(postura: .point).frame(width: 170, height: 150)
                            pista("Copia tus juegos (.3ds o .cci descifrados, .nds, .gba, .gb, .gbc, o .iso, .cso, .chd o .pbp de PSP) en Archivos → En mi iPhone → emusoto, o pulsa «Añadir juego».")
                        }
                        .frame(maxWidth: .infinity)
                    } else if !buscando {
                        pista("Mantén pulsado un juego para ver sus ajustes.")
                    }
                    if !buscando { BotonTraer(colores: colores, alCerrar: recargar) }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            if copiando {
                MensajeArcilla(titulo: "Preparando tu juego…",
                               texto: T(descomprimiendo == nil ? "Lo estoy copiando a la app. Los de 3DS son grandes y pueden tardar un minuto."
                                                               : "Este juego está comprimido y lo estoy descomprimiendo. Solo hace falta esta vez."),
                               postura: .fix, colores: colores, principal: nil,
                               extra: AnyView(BarraProgreso(progreso: descomprimiendo, colores: colores)))
                .ventanaArcilla(estilo, esquema)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.6))
                .ignoresSafeArea()
            }
        }
        .onAppear(perform: recargar)
        .onChange(of: fase) { _, nueva in if nueva == .active { recargar() } }
        .fileImporter(isPresented: $importando, allowedContentTypes: [.data], allowsMultipleSelection: true) { resultado in
            switch resultado {
            case .success(let urls):
                copiando = true
                Task.detached(priority: .userInitiated) {
                    var fallo: String?
                    for url in urls {
                        do {
                            _ = try Juegos.importar(url) { progreso in
                                Task { @MainActor in descomprimiendo = progreso }
                            }
                        } catch { fallo = error.localizedDescription }
                    }
                    let mensaje = fallo
                    await MainActor.run {
                        copiando = false
                        if let mensaje { aviso = mensaje }
                        recargar()
                    }
                }
            case .failure(let error):
                aviso = error.localizedDescription
            }
        }
        .fullScreenCover(item: $jugando) { entrada in
            PartidaConSoplido(juego: entrada.juego, sitio: entrada.soplido, marco: marco) {
                Partida(juego: entrada.juego, graficos: EmuGraficos(rawValue: graficos) ?? .vulkan, continuar: entrada.continuar) {
                    jugando = nil
                    recargar()
                }
            } alCancelar: {
                sinAnimar { jugando = nil }
            }
        }
        .sheet(item: $elegido) { juego in
            FichaJuego(juego: juego, marco: marco, colores: colores) {
                elegido = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { abrir(juego) }
            } alBorrar: {
                elegido = nil
                try? FileManager.default.removeItem(at: juego.url)
                Portadas.olvidar(juego.url)
                recargar()
            }
            .presentationDetents([.medium, .large])
        }
        .alert("Aviso", isPresented: Binding(get: { aviso != nil }, set: { if !$0 { aviso = nil } })) {
            Button("Vale", role: .cancel) {}
        } message: {
            Text(aviso ?? "")
        }
    }

    private func enEstante(_ lista: [Juego]) -> some View {
        ForEach(lista) { juego in
            JuegoEnEstante(juego: juego, marco: marco, colores: colores, sitios: sitios)
                .onTapGesture { Vibracion.toque(); abrir(juego, desde: sitios.cartuchos[juego.url]) }
                .onLongPressGesture { Vibracion.toque(); elegido = juego }
        }
    }

    /// - Parameter desde: dónde está su cartucho, si se ha tocado en la estantería
    private func abrir(_ juego: Juego, desde: CGRect? = nil) {
        guard !Soplido.falla else { return jugando = Entrada(juego: juego) }
        // Sin la subida de siempre: el cartucho sale de su sitio de la estantería
        sinAnimar { jugando = Entrada(juego: juego, soplido: SitioSoplido(cartucho: desde)) }
    }

    private func sinAnimar(_ hacer: () -> Void) {
        var directo = Transaction()
        directo.disablesAnimations = true
        withTransaction(directo, hacer)
    }

    private func recargar() {
        juegos = Juegos.listar()
    }

    private func pista(_ texto: String) -> some View {
        Text(T(texto))
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
    }

    private var cabecera: some View {
        HStack(spacing: 8) {
            if buscando {
                TextField(T("Buscar un juego"), text: $busqueda)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(colores.texto)
                    .focused($escribiendo)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
                    .onAppear { escribiendo = true }
                botonRedondo("xmark") {
                    buscando = false
                    busqueda = ""
                }
            } else {
                Text("Tus juegos")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(colores.texto)
                Spacer()
                botonRedondo("arrow.clockwise") { recargar() }
                botonRedondo("magnifyingglass") { buscando = true }
            }
        }
    }

    private func botonRedondo(_ icono: String, accion: @escaping () -> Void) -> some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            Image(systemName: icono)
                .font(.system(size: 18, weight: .heavy))
                .foregroundStyle(colores.texto)
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
                .background(RoundedRectangle(cornerRadius: 16).fill(colores.borde).offset(y: 3))
        }
        .buttonStyle(.plain)
    }

    private var tituloEstante: some View {
        HStack {
            Text("Estantería")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(colores.texto)
            Spacer()
            Button {
                orden = orden.siguiente
            } label: {
                HStack(spacing: 2) {
                    Text(T(orden.texto))
                    Image(systemName: "arrow.up.arrow.down")
                }
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    /// Todos y una por cada consola que tenga juegos.
    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filtro(T("Todos"), nil)
                ForEach(consolas) { c in filtro(c.etiqueta, c) }
            }
            .padding(.bottom, 4)
        }
    }

    private func filtro(_ nombre: String, _ cual: Consola?) -> some View {
        let actual = consola.flatMap { consolas.contains($0) ? $0 : nil }
        let activo = actual == cual
        return Button {
            Vibracion.toque()
            consola = cual
        } label: {
            Text(nombre)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(activo ? Tinta.ink : colores.texto)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 14).fill(activo ? Tinta.amber : colores.tarjeta))
                .background(RoundedRectangle(cornerRadius: 14).fill(activo ? Color(hex: 0xB8741A) : colores.borde).offset(y: 3))
        }
        .buttonStyle(.plain)
    }

    private var anadir: some View {
        VStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(colores.tenue.opacity(0.8), style: StrokeStyle(lineWidth: 3, dash: [9, 7]))
                .aspectRatio(0.95, contentMode: .fit)
                .overlay(Image(systemName: "folder.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(colores.tenue))
            Text("Añadir juego")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(colores.texto)
        }
        .contentShape(Rectangle())
        .onTapGesture { importando = true }
    }
}

/// Un juego en la estantería: su portada dentro del marco y el nombre debajo.
struct JuegoEnEstante: View {
    let juego: Juego
    let marco: String
    let colores: ColoresUI
    let sitios: SitiosEstante

    var body: some View {
        VStack(spacing: 9) {
            JuegoEnMarco(juego: juego, marco: marco)
                .background(GeometryReader { g in
                    Color.clear.onChange(of: g.frame(in: .global), initial: true) { _, sitio in sitios.cartuchos[juego.url] = sitio }
                })
            Text(juego.nombre)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(colores.texto)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
    }
}

/// La portada del juego dentro de uno de los marcos de la consola.
struct JuegoEnMarco: View {
    let juego: Juego
    let marco: String
    /// Cambia cuando el jugador cambia una portada, para volver a leerla en todos los sitios donde sale
    @AppStorage(SelectorPortada.claveCambios) private var cambios = 0
    @State private var imagen: UIImage?

    var body: some View {
        enmarcado
        .task(id: "\(cambios) \(juego.url.path)") {
            let url = juego.url
            // Se ve lo que ya hay mientras llega la portada
            imagen = await Task.detached(priority: .utility) { Portadas.portada(de: url) }.value
            let llegada = await Task.detached(priority: .utility) { await Portadas.descarga(de: url) }.value
            guard let nueva = llegada, !Task.isCancelled else { return }
            imagen = nueva
        }
    }

    private var enmarcado: some View {
        GeometryReader { g in
            let lado = min(g.size.width, g.size.height)
            let z = Marcos.zona(marco, juego: juego)
            ZStack(alignment: .topLeading) {
                ZStack {
                    Color(hex: 0x14111E)
                    if let imagen {
                        Image(uiImage: imagen).resizable().interpolation(imagen.suavizado).scaledToFill()
                    } else {
                        Text(juego.etiqueta)
                            .font(.system(size: lado * 0.16, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(hex: juego.consola.colorEtiqueta).opacity(0.9))
                    }
                }
                .frame(width: lado * (z[2] - z[0]), height: lado * (z[3] - z[1]))
                .clipShape(RoundedRectangle(cornerRadius: lado * z[4]))
                .offset(x: lado * z[0], y: lado * z[1])
                if let dibujo = Arte.imagen(Marcos.archivo(marco, juego: juego), carpeta: "Marcos") {
                    Image(uiImage: dibujo).resizable().frame(width: lado, height: lado)
                }
            }
            .frame(width: lado, height: lado)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(0.95, contentMode: .fit)
    }
}

/// «Seguir»: el último juego, grande, con el color de la consola.
struct TarjetaSeguir: View {
    let juego: Juego
    let marco: String
    let carcasa: ColorCarcasa
    let accion: () -> Void
    @State private var foto: UIImage?

    var body: some View {
        HStack(spacing: 18) {
            Group {
                if let foto {
                    // Cómo se quedó la partida
                    Image(uiImage: foto).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: carcasa.oscuro), lineWidth: 3))
                        .frame(width: 130)
                } else {
                    JuegoEnMarco(juego: juego, marco: marco).frame(width: 100)
                }
            }
            .task(id: Historial.ultimaVez(juego)) {
                let url = Momentos.rapida(juego).foto
                foto = await Task.detached(priority: .utility) { UIImage(contentsOfFile: url.path) }.value
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(juego.nombre)
                    .font(.system(size: 21, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                if let tiempo = Historial.textoTiempo(juego) {
                    Text(tiempo).font(.system(size: 14, weight: .bold, design: .rounded))
                }
                BotonArcilla(cara: Tinta.cream, canto: Color(hex: 0xD9CBB0), radio: 16, fondo: 4, accion: accion) {
                    Text("Seguir")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(Tinta.ink)
                        .padding(.vertical, 12)
                }
                .frame(width: 130)
                .padding(.top, 8)
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(18)
        .padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: 26).fill(Color(hex: carcasa.base)))
        .background(RoundedRectangle(cornerRadius: 26).fill(Color(hex: carcasa.oscuro)).offset(y: 7))
        .padding(.bottom, 7)
        .contentShape(Rectangle())
        .onTapGesture(perform: accion)
    }
}

/// Lo que sale al mantener pulsado un juego.
struct FichaJuego: View {
    let juego: Juego
    let marco: String
    let colores: ColoresUI
    let alJugar: () -> Void
    let alBorrar: () -> Void
    @State private var confirmar = false
    @State private var logros = false
    @State private var opciones: OpcionesJuego

    init(juego: Juego, marco: String, colores: ColoresUI, alJugar: @escaping () -> Void, alBorrar: @escaping () -> Void) {
        self.juego = juego
        self.marco = marco
        self.colores = colores
        self.alJugar = alJugar
        self.alBorrar = alBorrar
        _opciones = State(initialValue: .de(juego))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                JuegoEnMarco(juego: juego, marco: marco).frame(width: 130)
                    .padding(.top, 24)
                Text(juego.nombre)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(juego.url.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                if let tiempo = Historial.textoTiempo(juego) {
                    Text(tiempo).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(colores.tenue)
                }
                SelectorPortada(juego: juego, colores: colores)
                // La calidad de este juego, como en su menú de pausa
                VStack(alignment: .leading, spacing: 10) {
                    if juego.consola.conGPU {
                        SelectorCalidad(calidad: $opciones.calidad, recomendada: PotenciaMovil.calidad(juego.consola), colores: colores)
                        if juego.consola == .tres { Toggle(isOn: $opciones.dibujos) { TextoDibujos(colores: colores) } }
                        Toggle(isOn: $opciones.rapido) { TextoRapido(colores: colores) }
                    } else if juego.consola == .ds {
                        SelectorImagenDS(opciones: $opciones, colores: colores)
                        SelectorDSi(juego: juego, colores: colores)
                    } else {
                        SelectorFiltro(filtro: $opciones.filtro, colores: colores)
                    }
                }
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .tint(Tinta.amber)
                .padding(.top, 8)
                .onChange(of: opciones) { _, nuevas in OpcionesJuego.guardar(nuevas, juego: juego) }
                if SelectorPartidas.sePuede(juego) { SelectorPartidas(juego: juego, colores: colores) }
                SelectorCarcasaJuego(juego: juego, colores: colores)
                if juego.consola == .ds {
                    BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { logros = true }) {
                        Label(T("Logros"), systemImage: "trophy.fill")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .padding(.vertical, 13)
                    }
                    .sheet(isPresented: $logros) { PaginaLogrosJuego(juego: juego) }
                }
                BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB8741A), accion: alJugar) {
                    Text("Jugar")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Tinta.ink)
                        .padding(.vertical, 14)
                }
                .padding(.top, 10)
                BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { confirmar = true }) {
                    Text("Quitar de la estantería")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(hex: 0xC4404F))
                        .padding(.vertical, 13)
                }
            }
            .foregroundStyle(colores.texto)
            .padding(.horizontal, 24)
        }
        .background(colores.fondo)
        .confirmationDialog("¿Quitar este juego?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Quitar el juego", role: .destructive, action: alBorrar)
        } message: {
            Text("Se borra el archivo del juego del iPhone. Tus partidas guardadas no se borran.")
        }
    }
}

/// Para volver a buscar la portada de un juego o poner en su lugar una imagen del jugador (GameCoverOptions en Android).
struct SelectorPortada: View {
    static let claveCambios = "cambiosPortadas"

    let juego: Juego
    let colores: ColoresUI
    @AppStorage(Self.claveCambios) private var cambios = 0
    @State private var foto: PhotosPickerItem?
    @State private var propia: Bool
    @State private var buscando = false
    @State private var mensaje: String?

    init(juego: Juego, colores: ColoresUI) {
        self.juego = juego
        self.colores = colores
        _propia = State(initialValue: Portadas.tienePropia(juego.url))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("Portada"))
                .font(.system(size: 16, weight: .heavy, design: .rounded))
            Button(action: descargar) {
                fila(T(buscando ? "Buscando la portada…" : "Descargar la portada"), icono: "arrow.down.circle.fill", ocupado: buscando)
            }
            .buttonStyle(.plain)
            .disabled(buscando)
            PhotosPicker(selection: $foto, matching: .images) {
                fila(T("Elegir de la galería"), icono: "photo.fill")
            }
            .buttonStyle(.plain)
            if propia {
                Button(action: quitar) { fila(T("Quitar mi imagen"), icono: "arrow.uturn.backward") }
                    .buttonStyle(.plain)
            }
            if let mensaje {
                Text(mensaje)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
        .onChange(of: foto) { _, elegida in
            guard let elegida else { return }
            mensaje = nil
            Task {
                let datos = try? await elegida.loadTransferable(type: Data.self)
                let puesta = datos.map { Portadas.ponerPropia($0, a: juego.url) } ?? false
                if !puesta { mensaje = T("Esa imagen no se puede abrir. Prueba con otra.") }
                foto = nil
                actualizar()
            }
        }
    }

    private func fila(_ texto: String, icono: String, ocupado: Bool = false) -> some View {
        HStack(spacing: 10) {
            if ocupado { ProgressView() } else { Image(systemName: icono) }
            Text(texto)
        }
        .font(.system(size: 15, weight: .heavy, design: .rounded))
        .foregroundStyle(colores.texto)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 16).fill(colores.borde.opacity(0.45)))
        .contentShape(Rectangle())
    }

    private func descargar() {
        Vibracion.toque()
        buscando = true
        mensaje = nil
        let url = juego.url
        Task {
            // Leer el juego entero para reconocerlo tarda: fuera del hilo principal
            let resultado = await Task.detached(priority: .userInitiated) { await Portadas.descargarOtraVez(url) }.value
            switch resultado {
            case .descargada: mensaje = T("¡Listo! Portada puesta.")
            case .noHay: mensaje = T("No hay portada de este juego en internet. Puedes elegir una imagen tuya.")
            case .sinConexion: mensaje = T("No se ha podido conectar. Comprueba tu conexión y vuelve a probar.")
            }
            buscando = false
            actualizar()
        }
    }

    private func quitar() {
        Vibracion.toque()
        mensaje = nil
        Portadas.quitarPropia(juego.url)
        actualizar()
    }

    private func actualizar() {
        propia = Portadas.tienePropia(juego.url)
        cambios += 1
    }
}

/// La carcasa que se pone sola en este juego. La galería es larga: solo sale al pedirla.
struct SelectorCarcasaJuego: View {
    let juego: Juego
    let colores: ColoresUI
    @State private var elegida: String?
    @State private var abierta = false
    @ObservedObject private var descargas = DescargasCarcasas.shared

    init(juego: Juego, colores: ColoresUI) {
        self.juego = juego
        self.colores = colores
        _elegida = State(initialValue: CarcasaJuego.de(juego))
    }

    private var consola: Consola { juego.consola }
    private var familia: String {
        let modo = UserDefaults.standard.string(forKey: consola.claveModoV).flatMap(ModoPantallas.init(rawValue:)) ?? consola.modoVertical
        return consola.familia(tumbado: false, modo: modo)
    }
    private var actual: String { elegida ?? UserDefaults.standard.string(forKey: consola.claveTema) ?? Consola.temaInicial }
    private var nombre: String {
        actual == Carcasas.basica ? T("Sin carcasa") : Carcasas.temas.first { $0.id == actual }?.nombre ?? T("Sin carcasa")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("Carcasa para este juego"))
                .font(.system(size: 16, weight: .heavy, design: .rounded))
            Button {
                Vibracion.toque()
                abierta.toggle()
            } label: {
                HStack(spacing: 12) {
                    if actual != Carcasas.basica, let mini = Arte.miniatura("\(familia)-\(actual)", carpeta: "Carcasas", ancho: 82) {
                        Image(uiImage: mini).resizable().scaledToFit().frame(width: 44, height: 56)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nombre).font(.system(size: 15, weight: .heavy, design: .rounded))
                        Text(T(descargas.bajando.contains(actual) ? "Descargando…"
                               : descargas.fallida == actual ? DescargasCarcasas.avisoFallo
                               : elegida == nil ? "La de la consola" : "Solo para este juego"))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(colores.tenue)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: abierta ? "chevron.up" : "chevron.down").font(.system(size: 14, weight: .heavy))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 16).fill(colores.borde.opacity(0.45)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if elegida != nil {
                Button { elegir(nil) } label: {
                    Text(T("Usar la de la consola"))
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 16).fill(colores.borde.opacity(0.45)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text(T("Se pone sola al entrar en este juego. Los demás siguen con la suya."))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .fixedSize(horizontal: false, vertical: true)
            if abierta { galeria }
        }
        .padding(.top, 8)
    }

    private var galeria: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 8)], spacing: 8) {
            ForEach(Carcasas.galeria(familia: familia)) { t in
                Button { elegir(t.id) } label: {
                    VStack(spacing: 4) {
                        Group {
                            if let mini = Arte.miniatura("\(familia)-\(t.id)", carpeta: "Carcasas", ancho: 82) {
                                Image(uiImage: mini).resizable().scaledToFit()
                                    .overlay { EstadoDescarga(tema: t.id) }
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        Text(T(t.nombre))
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 12).fill(colores.tarjeta))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(elegida == t.id ? colores.texto : .clear, lineWidth: 2.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func elegir(_ tema: String?) {
        Vibracion.toque()
        CarcasaJuego.guardar(tema, juego: juego)
        elegida = tema
        abierta = false
        // Si no da tiempo, se pide otra vez al jugar
        if let tema { Task { await descargas.traer(tema) } }
    }
}

extension UIImage {
    /// Las portadas descargadas son mucho más grandes que los iconos de los juegos y sin suavizar salen con dientes.
    var suavizado: Image.Interpolation { size.width > 128 ? .medium : .none }
}
