import SwiftUI
import UniformTypeIdentifiers

/// «Partidas guardadas» en la ficha de un juego de 3DS (GameSavesOptions en Android).
struct SelectorPartidas: View {
    let juego: Juego
    let colores: ColoresUI
    @State private var abierta = false

    /// Los programas hechos para la consola no tienen número propio, y lo que guardan no se puede distinguir.
    static func sePuede(_ juego: Juego) -> Bool { juego.consola == .tres && juego.url.pathExtension.lowercased() != "3dsx" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T("Partidas guardadas")).font(.system(size: 16, weight: .heavy, design: .rounded))
            BotonFila(texto: T("Exportar, importar o restaurar"), icono: "externaldrive.fill", colores: colores) { abierta = true }
        }
        .padding(.top, 8)
        .sheet(isPresented: $abierta) { PaginaPartidas(juego: juego) }
    }
}

/// Una acción en una fila, con su icono.
private struct BotonFila: View {
    let texto: String
    let icono: String
    let colores: ColoresUI
    /// Si se ve lo que esconde. nil: es un botón normal
    var abierto: Bool?
    let accion: () -> Void

    var body: some View {
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: accion) {
            HStack(spacing: 10) {
                Image(systemName: icono).frame(width: 24)
                Text(texto).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let abierto { Image(systemName: abierto ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .heavy)) }
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(colores.texto)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
    }
}

struct PaginaPartidas: View {
    /// Lo que puede abrir el editor de Animal Crossing: New Leaf. Cada versión del juego lo llama de una forma
    private static let editables = ["garden_plus.dat", "garden.dat"]
    private static let editor = "https://www.marcrobledo.com/acnl-editor/"
    private static let rojo = Color(hex: 0xE0504C)

    private struct Contenido {
        let archivos: [PartidaTres.Archivo]
        let copias: [PartidaTres.Copia]
    }

    private struct Exportado: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    private struct Aviso {
        let texto: String
        let malo: Bool
    }

    private struct AunAbierto: Error {}

    let juego: Juego
    @Environment(\.dismiss) private var cerrar
    @Environment(\.colorScheme) private var esquema
    @State private var partida: PartidaTres?
    @State private var contenido: Contenido?
    @State private var ocupada = true
    @State private var aviso: Aviso?
    @State private var cambio: PartidaTres.Cambio?
    @State private var borrando: PartidaTres.Copia?
    @State private var exportado: Exportado?
    @State private var eligiendo = false
    /// El archivo del juego que se va a sustituir. nil: el que sea
    @State private var sustituido: String?
    @State private var viendoArchivos = false
    @State private var viendoCopias = false

    var body: some View {
        let colores = ColoresUI(esquema)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(T("Partidas guardadas")).font(.system(size: 22, weight: .heavy, design: .rounded))
                    Spacer(minLength: 8)
                    BotonCuadrado(icono: "xmark", nombre: "Cerrar", colores: colores) { cerrar() }
                }
                if let cambio {
                    preguntaCambio(cambio, colores)
                } else if let borrando {
                    preguntaBorrar(borrando, colores)
                } else {
                    pista(T("Es lo que guarda el propio juego, no los momentos de emusoto."), colores.tenue)
                    if let aviso { pista(aviso.texto, aviso.malo ? Self.rojo : colores.texto) }
                    if ocupada { ProgressView().tint(Tinta.amber).frame(maxWidth: .infinity).padding(8) }
                    if let contenido { opciones(contenido, colores) }
                }
            }
            .foregroundStyle(colores.texto)
            .padding(22)
        }
        .background(colores.fondo)
        .task { await abrir() }
        .fileImporter(isPresented: $eligiendo, allowedContentTypes: [.data]) { resultado in
            guard case .success(let url) = resultado else { return }
            let destino = sustituido
            preparar { partida in
                let permiso = url.startAccessingSecurityScopedResource()
                defer { if permiso { url.stopAccessingSecurityScopedResource() } }
                return try partida.preparar(url, destino: destino)
            }
        }
        .sheet(item: $exportado) { hecho in
            HojaCompartir(url: hecho.url) { guardado in
                exportado = nil
                if guardado { aviso = Aviso(texto: T("¡Listo! Partida exportada."), malo: false) }
            }
        }
        .onDisappear { partida?.limpiar() }
    }

    @ViewBuilder
    private func opciones(_ hay: Contenido, _ colores: ColoresUI) -> some View {
        let archivos = hay.archivos
        let editable: PartidaTres.Archivo? = Self.editables.compactMap { nombre in archivos.first { $0.ruta == nombre } }.first
        if archivos.isEmpty {
            pista(T("Este juego aún no ha guardado nada. Ábrelo, guarda dentro del juego y sal."), colores.tenue)
        } else {
            // Lo que casi todos buscan: el archivo que se puede cambiar, o el único que hay
            let principal: PartidaTres.Archivo? = editable ?? (archivos.count == 1 ? archivos[0] : nil)
            let fecha: Date = principal?.fecha ?? archivos.map(\.fecha).max() ?? Date()
            BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB8741A), accion: { exportar(principal?.ruta) }) {
                VStack(spacing: 2) {
                    Text(T("Exportar partida")).font(.system(size: 17, weight: .heavy, design: .rounded))
                    Text(verbatim: principal.map { "\($0.ruta) · \(Self.escrita(fecha))" } ?? Self.escrita(fecha))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(Tinta.ink)
                .padding(.vertical, 11)
                .padding(.horizontal, 12)
            }
        }
        BotonFila(texto: T("Importar partida"), icono: "square.and.arrow.down", colores: colores) { importar(nil) }
        if editable != nil {
            BotonFila(texto: T("Abrir el editor de Animal Crossing"), icono: "pencil", colores: colores) {
                if let url = URL(string: Self.editor) { UIApplication.shared.open(url) }
            }
            pista(T("Es una web de otra persona. Exporta la partida, cámbiala allí y vuelve para importarla."), colores.tenue)
        }
        if !archivos.isEmpty {
            BotonFila(texto: T("Crear copia de seguridad"), icono: "externaldrive.badge.plus", colores: colores) {
                hacer("¡Listo! Copia guardada.") { try $0.copiar(automatica: false) }
            }
        }
        BotonFila(texto: T("Restaurar una copia"), icono: "clock.arrow.circlepath", colores: colores, abierto: viendoCopias) { viendoCopias.toggle() }
        if viendoCopias {
            if hay.copias.isEmpty { pista(T("Aún no hay copias. También se crea una sola antes de cada importación."), colores.tenue) }
            ForEach(hay.copias) { copia in filaCopia(copia, colores) }
        }
        if !archivos.isEmpty {
            BotonFila(texto: T("Explorar los archivos"), icono: "folder.fill", colores: colores, abierto: viendoArchivos) { viendoArchivos.toggle() }
            if viendoArchivos {
                BotonFila(texto: T("Exportar todo en un .zip"), icono: "doc.zipper", colores: colores) { exportar(nil) }
                ForEach(archivos) { archivo in filaArchivo(archivo, colores) }
            }
        }
    }

    private func filaCopia(_ copia: PartidaTres.Copia, _ colores: ColoresUI) -> some View {
        let clase: String = copia.esAutomatica ? " · " + T("Automática") : ""
        return HStack(spacing: 8) {
            datos(Self.escrita(copia.fecha), Self.medida(copia.tamano) + clase, colores)
            BotonCuadrado(icono: "clock.arrow.circlepath", nombre: "Restaurar", colores: colores) {
                preparar { try $0.preparar(copia.url) }
            }
            BotonCuadrado(icono: "trash.fill", nombre: "Borrar la copia", colores: colores) { if !ocupada { borrando = copia } }
        }
    }

    private func filaArchivo(_ archivo: PartidaTres.Archivo, _ colores: ColoresUI) -> some View {
        HStack(spacing: 8) {
            datos(archivo.ruta, "\(Self.medida(archivo.tamano)) · \(Self.escrita(archivo.fecha))", colores)
            BotonCuadrado(icono: "square.and.arrow.up", nombre: String(format: T("Exportar %@"), archivo.ruta), colores: colores) { exportar(archivo.ruta) }
            BotonCuadrado(icono: "square.and.arrow.down", nombre: String(format: T("Sustituir %@"), archivo.ruta), colores: colores) { importar(archivo.ruta) }
        }
    }

    private func datos(_ nombre: String, _ detalle: String, _ colores: ColoresUI) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: nombre).font(.system(size: 14, weight: .heavy, design: .rounded)).lineLimit(2)
            Text(verbatim: detalle).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(colores.tenue)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Preguntas

    @ViewBuilder
    private func preguntaCambio(_ nuevo: PartidaTres.Cambio, _ colores: ColoresUI) -> some View {
        let nombres: String = nuevo.rutas.prefix(4).joined(separator: ", ") + (nuevo.rutas.count > 4 ? "…" : "")
        Text(T("¿Cambiar la partida?")).font(.system(size: 18, weight: .heavy, design: .rounded))
        pista(nuevo.esEntera ? T("Se va a sustituir toda la partida.") : String(format: T("Se va a sustituir: %@"), nombres), colores.texto)
        if nuevo.mideDistinto { pista(T("Ojo: el archivo no mide lo mismo que el del juego, así que puede que no sirva."), Self.rojo) }
        pista(T("Antes se guarda una copia de la de ahora. Al abrir el juego, empieza desde el principio y carga la partida dentro del juego. Los momentos de emusoto de antes siguen teniendo la partida antigua."), colores.tenue)
        decidir("Cambiar", colores, alCancelar: { cambio = nil }) {
            cambio = nil
            let suyo = juego
            hacer("¡Listo! La próxima vez que abras el juego, tendrá esta partida.") { partida in
                try partida.aplicar(nuevo)
                // Volver a donde se dejó traería la partida de antes, que el juego tenía en su memoria
                Momentos.guardarAnterior(suyo)
                Momentos.borrar(Momentos.rapida(suyo))
            }
        }
    }

    @ViewBuilder
    private func preguntaBorrar(_ copia: PartidaTres.Copia, _ colores: ColoresUI) -> some View {
        Text(String(format: T("¿Borrar la copia del %@?"), Self.escrita(copia.fecha))).font(.system(size: 18, weight: .heavy, design: .rounded))
        decidir("Borrar la copia", colores, alCancelar: { borrando = nil }) {
            borrando = nil
            hacer(nil) { _ in try FileManager.default.removeItem(at: copia.url) }
        }
    }

    private func decidir(_ si: String, _ colores: ColoresUI, alCancelar: @escaping () -> Void, alAceptar: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: alCancelar) {
                Text(T("Cancelar")).font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(colores.texto).padding(.vertical, 13)
            }
            BotonAmbar(texto: si, accion: alAceptar)
        }
    }

    private func pista(_ texto: String, _ color: Color) -> some View {
        Text(texto)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Lo que se hace

    private func abrir() async {
        guard partida == nil else { return }
        let url = juego.url
        let titulo: UInt64? = await Task.detached(priority: .userInitiated) { PortadasDiscos.titulo3DS(url) }.value
        guard let titulo else {
            aviso = Aviso(texto: T("No se ha podido leer el juego para encontrar su partida. Ábrelo una vez y vuelve a probar."), malo: true)
            ocupada = false
            return
        }
        let nueva = PartidaTres(titulo: titulo)
        partida = nueva
        contenido = await Self.leer(nueva)
        ocupada = false
    }

    private static func leer(_ partida: PartidaTres) async -> Contenido {
        await Task.detached(priority: .userInitiated) { Contenido(archivos: partida.archivos(), copias: partida.copias()) }.value
    }

    private func exportar(_ ruta: String?) {
        let nombre = juego.nombre
        trabajar({ partida in
            if let ruta { return try partida.sacar(ruta) }
            return try partida.sacarTodo(nombre: nombre)
        }, alAcabar: { exportado = Exportado(url: $0) })
    }

    private func importar(_ ruta: String?) {
        guard !ocupada else { return }
        sustituido = ruta
        eligiendo = true
    }

    private func preparar(_ tarea: @escaping (PartidaTres) throws -> PartidaTres.Cambio) {
        trabajar(tarea, alAcabar: { cambio = $0 })
    }

    private func hacer(_ hecho: String?, _ tarea: @escaping (PartidaTres) throws -> Void) {
        trabajar(tarea, alAcabar: { _ in aviso = hecho.map { Aviso(texto: T($0), malo: false) } })
    }

    /// Fuera del hilo principal, y nunca con un juego abierto: puede estar escribiendo su partida.
    private func trabajar<R>(_ tarea: @escaping (PartidaTres) throws -> R, alAcabar: @escaping (R) -> Void) {
        guard let partida, !ocupada else { return }
        ocupada = true
        aviso = nil
        Task { @MainActor in
            do {
                for _ in 0..<20 where EmuCore.shared.enMarcha { try await Task.sleep(nanoseconds: 300_000_000) }
                if EmuCore.shared.enMarcha { throw AunAbierto() }
                let resultado: R = try await Task.detached(priority: .userInitiated) { try tarea(partida) }.value
                alAcabar(resultado)
            } catch {
                aviso = Aviso(texto: Self.mensaje(error), malo: true)
            }
            contenido = await Self.leer(partida)
            ocupada = false
        }
    }

    private static func mensaje(_ error: Error) -> String {
        if error is AunAbierto { return T("El juego aún se está cerrando. Espera unos segundos y vuelve a probar.") }
        guard let problema = error as? PartidaTres.Problema else { return T("No se ha podido hacer. La partida sigue como estaba.") }
        switch problema {
        case .otroJuego: return T("Esa copia es de otro juego o de otra región. No se ha cambiado nada.")
        case .nadaGuardado: return T("Primero abre el juego, guarda una vez dentro y sal. Después podrás importar la partida.")
        case .desconocido, .demasiadoGrande:
            return T("Ese archivo no se parece a los de este juego. Si sabes cuál sustituye, ve a «Explorar los archivos» y toca sustituir en el suyo.")
        }
    }

    private static func escrita(_ fecha: Date) -> String { DateFormatter.localizedString(from: fecha, dateStyle: .short, timeStyle: .short) }
    private static func medida(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

/// La hoja de compartir de iOS, con «Guardar en Archivos».
struct HojaCompartir: UIViewControllerRepresentable {
    let url: URL
    let alAcabar: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let hoja = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        hoja.completionWithItemsHandler = { _, hecho, _, _ in alAcabar(hecho) }
        return hoja
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
