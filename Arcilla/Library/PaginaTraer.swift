import SwiftUI
import UniformTypeIdentifiers

/// El botón que abre «Traer de otro emulador» (GameImportButton en Android), o «Copia de tus partidas» (ProgressBackupButton).
struct BotonTraer: View {
    let colores: ColoresUI
    var paraCopias = false
    var alCerrar: () -> Void = {}
    @State private var abierta = false

    var body: some View {
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { abierta = true }) {
            HStack(spacing: 10) {
                Image(systemName: paraCopias ? "archivebox.fill" : "square.and.arrow.down.on.square").frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T(paraCopias ? "Copia de tus partidas" : "Traer de otro emulador")).font(.system(size: 15, weight: .heavy, design: .rounded))
                    Text(T(paraCopias ? "Todas en un archivo, para otro móvil o por si acaso" : "Tus juegos, con tu progreso o desde 0"))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(colores.texto)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .sheet(isPresented: $abierta, onDismiss: alCerrar) { PaginaTraer(paraCopias: paraCopias) }
    }
}

/// Busca los juegos y las partidas de otro emulador, y pregunta en cada uno si se conserva el progreso o se empieza de 0.
/// También hace y recupera las copias de emusoto (CopiaPartidas), donde se pregunta lo mismo.
struct PaginaTraer: View {
    private enum Paso {
        case elegir, copia, guardando, guardada, buscando, revisar, trayendo, hecho
    }

    private static let rojo = Color(hex: 0xE0504C)

    @Environment(\.dismiss) private var cerrar
    @Environment(\.colorScheme) private var esquema
    @State private var paso: Paso
    @State private var paraCopias: Bool
    /// La copia hecha, para darla. nil: aún no hay nada que copiar
    @State private var hecha: (url: URL, juegos: Int)?
    @State private var compartiendo = false
    @State private var conCopia = false
    @State private var conCarpeta = false
    @State private var conArchivos = false
    /// Hay que soltar el permiso de cada uno al acabar
    @State private var permisos: [URL] = []
    @State private var hallado = TraerJuegos.Resultado()
    @State private var actual = ""
    @State private var descomprimiendo: Progress?
    @State private var conservados = 0
    @State private var traidos = 0
    @State private var fallidos: [String] = []
    @State private var problema: String?

    init(paraCopias: Bool = false) {
        _paraCopias = State(initialValue: paraCopias)
        _paso = State(initialValue: paraCopias ? .copia : .elegir)
    }

    private var ocupada: Bool { paso == .trayendo || paso == .guardando }

    private var elegidos: [TraerJuegos.Hallado] {
        hallado.juegos.filter { $0.archivo == nil ? $0.eleccion == .conservar : $0.eleccion != .noTraer }
    }

    var body: some View {
        let colores = ColoresUI(esquema)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                cabecera(colores)
                switch paso {
                case .elegir: inicio(colores)
                case .copia: copias(colores)
                case .guardando: espera(actual, colores)
                case .guardada: guardada(colores)
                case .buscando: espera(T("Buscando juegos y partidas…"), colores)
                case .revisar: revision(colores)
                case .trayendo: espera(actual, colores)
                case .hecho: final(colores)
                }
            }
            .foregroundStyle(colores.texto)
            .padding(22)
        }
        .background(colores.fondo)
        // A medias no se puede cerrar: quedarían juegos sin su partida
        .interactiveDismissDisabled(ocupada)
        .fileImporter(isPresented: $conCarpeta, allowedContentTypes: [.folder]) { resultado in
            if case .success(let url) = resultado { buscar([url]) }
        }
        // iOS solo atiende a uno de los dos si están en la misma vista
        .background {
            Color.clear.fileImporter(isPresented: $conArchivos, allowedContentTypes: [.data], allowsMultipleSelection: true) { resultado in
                if case .success(let urls) = resultado, !urls.isEmpty { buscar(urls) }
            }
        }
        .background {
            Color.clear.fileImporter(isPresented: $conCopia, allowedContentTypes: [.data]) { resultado in
                if case .success(let url) = resultado { buscar([url]) }
            }
        }
        .sheet(isPresented: $compartiendo) {
            if let hecha {
                HojaCompartir(url: hecha.url) { guardado in
                    compartiendo = false
                    if guardado { paso = .guardada }
                }
            }
        }
        .onDisappear {
            soltar()
            CopiaPartidas.limpiar()
        }
    }

    private func cabecera(_ colores: ColoresUI) -> some View {
        HStack {
            Text(T(paraCopias ? "Copia de tus partidas" : "Traer de otro emulador")).font(.system(size: 22, weight: .heavy, design: .rounded))
            Spacer(minLength: 8)
            if !ocupada {
                Button {
                    Vibracion.toque()
                    cerrar()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .heavy))
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 14).fill(colores.tarjeta))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(T("Cerrar"))
            }
        }
    }

    // MARK: Elegir

    @ViewBuilder
    private func inicio(_ colores: ColoresUI) -> some View {
        texto(T("Elige la carpeta donde el otro emulador guarda tus juegos y tus partidas. Los busco y tú decides si conservas el progreso o empiezas de 0."), colores.texto)
        texto(T("Todo se copia: en el otro emulador no se cambia ni se borra nada."), colores.tenue)
        if let problema { texto(problema, Self.rojo) }
        BotonAmbar(texto: "Elegir carpeta", icono: "folder.fill") { conCarpeta = true }
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { conArchivos = true }) {
            Label(T("Elegir archivos sueltos"), systemImage: "doc.on.doc")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .padding(.vertical, 13)
        }
        texto(T("iOS no deja mirar dentro de otras apps. Si tu emulador no sale en Archivos, exporta desde él tus partidas (.sav, .srm o .dsv) y elígelas en «Elegir archivos sueltos»."), colores.tenue)
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { paraCopias = true; volver() }) {
            Label(T("Abrir una copia de emusoto"), systemImage: "archivebox.fill")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .padding(.vertical, 13)
        }
    }

    // MARK: Copias de emusoto

    @ViewBuilder
    private func copias(_ colores: ColoresUI) -> some View {
        texto(T("Guarda en un solo archivo el progreso de todos tus juegos. Vale para otro iPhone, para un Android con emusoto y para recuperarlo si borras la app."), colores.texto)
        if let problema { texto(problema, Self.rojo) }
        BotonAmbar(texto: "Guardar una copia", icono: "square.and.arrow.up") { guardar() }
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { conCopia = true }) {
            Label(T("Recuperar una copia"), systemImage: "arrow.counterclockwise")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .padding(.vertical, 13)
        }
        texto(T("Lleva lo que guardas dentro de cada juego, los momentos guardados y el tiempo jugado. Los juegos no van dentro: añádelos antes de recuperar la copia."), colores.tenue)
        texto(T("Entre Android e iPhone pasa lo que guardas dentro del juego, pero no los momentos guardados. Antes de cambiar, guarda dentro de cada juego."), colores.tenue)
    }

    @ViewBuilder
    private func guardada(_ colores: ColoresUI) -> some View {
        Mascota(postura: hecha == nil ? .sad : .play).frame(width: 150, height: 130).frame(maxWidth: .infinity)
        if let hecha {
            Text(T("¡Listo! Copia guardada.")).font(.system(size: 18, weight: .heavy, design: .rounded))
            texto(String(format: T("Juegos con progreso: %d. Guarda el archivo también fuera de este móvil, por ejemplo en la nube."), hecha.juegos), colores.texto)
        } else {
            texto(T("Aún no hay nada que copiar. Juega un poco, guarda y vuelve."), colores.texto)
        }
        BotonAmbar(texto: "Vale") { cerrar() }
    }

    private func espera(_ que: String, _ colores: ColoresUI) -> some View {
        VStack(spacing: 14) {
            BarraProgreso(progreso: descomprimiendo, colores: colores)
            Text(verbatim: que).font(.system(size: 15, weight: .bold, design: .rounded)).multilineTextAlignment(.center)
            if paso == .guardando {
                texto(T("No cierres la app todavía."), colores.tenue)
            } else if paso == .trayendo {
                texto(T("No cierres la app todavía. Los juegos grandes pueden tardar un minuto."), colores.tenue)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    // MARK: Revisar

    @ViewBuilder
    private func revision(_ colores: ColoresUI) -> some View {
        if !hallado.juegos.contains(where: \.seVe) && hallado.sueltas.isEmpty {
            texto(T(hallado.copia == nil ? "Aquí no hay juegos ni partidas nuevos que emusoto pueda traer."
                    : "Esta copia no tiene progreso de los juegos que tienes."), colores.texto)
        }
        ForEach($hallado.juegos) { $juego in
            if juego.seVe { fila($juego, colores) }
        }
        if !hallado.sueltas.isEmpty {
            Text(T("¿De qué juego son?")).font(.system(size: 17, weight: .heavy, design: .rounded)).padding(.top, 6)
            texto(T("Estas partidas no se llaman como ninguno de tus juegos."), colores.tenue)
            ForEach(hallado.sueltas, id: \.nombre) { partida in suelta(partida, colores) }
        }
        if !hallado.soloMomentos.isEmpty {
            texto(String(format: T("De estos juegos la copia solo tiene momentos de Android, que aquí no valen: %@. Guarda allí dentro del juego y haz otra copia."),
                         hallado.soloMomentos.joined(separator: ", ")), Self.rojo)
        }
        if !hallado.sinJuego.isEmpty {
            texto(String(format: T(hallado.copia == nil ? "Hay partidas cuyo juego no está: %@. Añade el juego a emusoto y vuelve a elegir la carpeta."
                                   : "Faltan estos juegos en emusoto: %@. Añádelos y vuelve a abrir la copia."), hallado.sinJuego.joined(separator: ", ")), colores.tenue)
        }
        if hallado.momentos > 0 {
            texto(T("Los guardados rápidos del otro emulador no se pueden pasar. Guarda allí dentro del juego y vuelve a elegir la carpeta."), colores.tenue)
        }
        if !elegidos.isEmpty {
            BotonAmbar(texto: hallado.copia == nil ? "Traer a emusoto" : "Recuperar el progreso", icono: "square.and.arrow.down") { traer() }
        }
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { volver() }) {
            Text(T("Elegir otra vez")).font(.system(size: 16, weight: .heavy, design: .rounded)).padding(.vertical, 13)
        }
    }

    private func fila(_ juego: Binding<TraerJuegos.Hallado>, _ colores: ColoresUI) -> some View {
        let este: TraerJuegos.Hallado = juego.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: este.nombre).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(2)
            Text(verbatim: detalle(este)).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(colores.tenue)
            HStack(spacing: 8) {
                if este.traeProgreso { opcion(T("Conservar progreso"), .conservar, juego, colores) }
                opcion(textoCero(este), .deCero, juego, colores)
                if este.archivo != nil { opcion(T("No traer"), .noTraer, juego, colores) }
            }
            if este.conProgreso, este.eleccion == .conservar {
                texto(T("Sustituye la partida que ya tienes en emusoto. La de ahora se queda en Partidas → Copias."), Self.rojo)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(colores.tarjeta))
    }

    private func textoCero(_ juego: TraerJuegos.Hallado) -> String {
        if juego.conProgreso { return T("Seguir con la de emusoto") }
        return !juego.traeProgreso ? T("Traer") : T("Empezar de 0")
    }

    private func detalle(_ juego: TraerJuegos.Hallado) -> String {
        var partes: [String] = []
        if let consola = juego.consola { partes.append(consola.etiqueta) }
        if juego.archivo != nil { partes.append(ByteCountFormatter.string(fromByteCount: Int64(juego.tamano), countStyle: .file)) }
        if let fecha = juego.fechaProgreso {
            partes.append(String(format: T("Partida del %@"), Self.escrita(fecha)))
        } else {
            partes.append(T("Sin partida"))
        }
        return partes.joined(separator: " · ")
    }

    private func opcion(_ nombre: String, _ cual: TraerJuegos.Eleccion, _ juego: Binding<TraerJuegos.Hallado>, _ colores: ColoresUI) -> some View {
        let activa: Bool = juego.wrappedValue.eleccion == cual
        return Button {
            Vibracion.toque()
            juego.wrappedValue.eleccion = cual
        } label: {
            Text(nombre)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .foregroundStyle(activa ? Tinta.ink : colores.texto)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 13).fill(activa ? Tinta.amber : colores.borde.opacity(0.5)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activa ? [.isSelected] : [])
    }

    private func suelta(_ partida: TraerJuegos.Partida, _ colores: ColoresUI) -> some View {
        let posibles = hallado.juegos.filter { $0.partida == nil && TraerJuegos.puede(partida, $0) }
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: partida.nombre).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(2)
            Text(String(format: T("Partida del %@"), Self.escrita(partida.fecha)))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
            if posibles.isEmpty {
                texto(T("Añade su juego a emusoto y vuelve a elegirla."), colores.tenue)
            } else {
                Menu {
                    ForEach(posibles) { juego in
                        Button(juego.nombre) { asignar(partida, a: juego.id) }
                    }
                } label: {
                    Label(T("Elegir su juego"), systemImage: "chevron.up.chevron.down")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 13).fill(colores.borde.opacity(0.5)))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(colores.tarjeta))
    }

    private func asignar(_ partida: TraerJuegos.Partida, a id: String) {
        guard let i = hallado.juegos.firstIndex(where: { $0.id == id }) else { return }
        hallado.juegos[i].poner(partida)
        hallado.sueltas.removeAll { $0.nombre == partida.nombre }
    }

    // MARK: Final

    @ViewBuilder
    private func final(_ colores: ColoresUI) -> some View {
        Mascota(postura: fallidos.isEmpty ? .play : .sad).frame(width: 150, height: 130).frame(maxWidth: .infinity)
        if traidos > 0 {
            Text(T("¡Listo! Ya están en emusoto.")).font(.system(size: 18, weight: .heavy, design: .rounded))
            texto(String(format: T("Juegos: %d. Con tu progreso: %d."), traidos, conservados), colores.texto)
        }
        if conservados > 0 {
            texto(T(hallado.copia == nil ? "Al abrir el juego, carga la partida en su propio menú. Compruébala antes de borrar el otro emulador."
                    : "Si un juego no empieza donde lo dejaste, carga la partida en su propio menú."), colores.tenue)
        }
        if !fallidos.isEmpty {
            texto(String(format: T("No se han podido traer: %@"), fallidos.joined(separator: ", ")), Self.rojo)
        }
        BotonAmbar(texto: "Vale") { cerrar() }
    }

    private func texto(_ que: String, _ color: Color) -> some View {
        Text(verbatim: que)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func escrita(_ fecha: Date) -> String { DateFormatter.localizedString(from: fecha, dateStyle: .short, timeStyle: .short) }

    // MARK: Lo que se hace

    private func soltar() {
        permisos.forEach { $0.stopAccessingSecurityScopedResource() }
        permisos = []
    }

    private func volver() {
        soltar()
        hallado = .init()
        problema = nil
        CopiaPartidas.limpiar()
        paso = paraCopias ? .copia : .elegir
    }

    private func guardar() {
        problema = nil
        actual = ""
        paso = .guardando
        UIApplication.shared.isIdleTimerDisabled = true
        Task { @MainActor in
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            // El último juego puede estar escribiendo aún su partida
            for _ in 0..<20 where EmuCore.shared.enMarcha { try? await Task.sleep(nanoseconds: 300_000_000) }
            guard !EmuCore.shared.enMarcha else {
                problema = T("El juego aún se está cerrando. Espera unos segundos y vuelve a probar.")
                paso = .copia
                return
            }
            do {
                hecha = try await Task.detached(priority: .userInitiated) {
                    try CopiaPartidas.hacer(biblioteca: Juegos.listar()) { nombre in Task { @MainActor in actual = nombre } }
                }.value
                if hecha == nil {
                    paso = .guardada
                } else {
                    paso = .copia
                    compartiendo = true
                }
            } catch {
                CopiaPartidas.limpiar()
                problema = T("No se ha podido hacer la copia. Mira si queda espacio y vuelve a probar.")
                paso = .copia
            }
        }
    }

    private func buscar(_ urls: [URL]) {
        soltar()
        problema = nil
        permisos = urls.filter { $0.startAccessingSecurityScopedResource() }
        paso = .buscando
        let deCopia = paraCopias
        Task { @MainActor in
            let resultado: Result<TraerJuegos.Resultado, Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    // Entre los archivos sueltos también se puede elegir una copia de emusoto
                    if deCopia || (urls.count == 1 && CopiaPartidas.esCopia(urls[0])) { return try TraerJuegos.buscarCopia(urls[0], biblioteca: Juegos.listar()) }
                    return try TraerJuegos.buscar(en: urls, biblioteca: Juegos.listar())
                }
            }.value
            switch resultado {
            case .success(let nuevo):
                hallado = nuevo
                paso = .revisar
            case .failure(let error):
                volver()
                problema = Self.mensaje(error)
            }
        }
    }

    private static func mensaje(_ error: Error) -> String {
        if case TraerJuegos.Problema.carpetaPropia = error { return T("Esa es la carpeta de emusoto. Elige la del otro emulador.") }
        if case CopiaPartidas.Problema.masNueva = error { return T("Esa copia es de una versión más nueva de emusoto. Actualiza la app y vuelve a probar.") }
        return T("Ese archivo no es una copia de tus partidas, o está dañado.")
    }

    /// De uno en uno: si alguno falla, los demás llegan igual.
    private func traer() {
        let lista = elegidos
        let copia = hallado.copia
        paso = .trayendo
        actual = lista.first?.nombre ?? ""
        UIApplication.shared.isIdleTimerDisabled = true
        Task { @MainActor in
            // El último juego puede estar escribiendo aún su partida
            for _ in 0..<20 where EmuCore.shared.enMarcha { try? await Task.sleep(nanoseconds: 300_000_000) }
            for juego in lista {
                actual = juego.nombre
                let bien: Bool = await Task.detached(priority: .userInitiated) {
                    do {
                        try TraerJuegos.traer(juego) { progreso in Task { @MainActor in descomprimiendo = progreso } }
                        return true
                    } catch {
                        return false
                    }
                }.value
                descomprimiendo = nil
                if bien {
                    traidos += 1
                    if juego.eleccion == .conservar {
                        conservados += 1
                        let suyo = Juego(url: Juegos.carpeta.appendingPathComponent(juego.destino))
                        if let copia { Historial.recuperar(suyo, segundos: copia.segundos(suyo)) }
                    }
                } else {
                    fallidos.append(juego.nombre)
                }
            }
            UIApplication.shared.isIdleTimerDisabled = false
            soltar()
            paso = .hecho
        }
    }
}
