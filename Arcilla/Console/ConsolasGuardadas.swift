import SwiftUI

/// Una consola personalizada y guardada con su nombre: los colores, los materiales, la carcasa, los modos de pantallas y todo lo movido a mano
/// (SavedConsole en Android). Cada consola tiene las suyas, porque sus pantallas y sus botones no son los mismos.
struct ConsolaGuardada: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var nombre: String
    var aspecto: Aspecto

    struct Aspecto: Codable, Equatable {
        var tema: String
        var modoV: String
        var modoH: String
        var cambiadas: Bool
        /// Con los nombres de `ClavesAspecto`
        var textos: [String: String]
        var numeros: [String: Double]
        var lado: Bool
        /// Lo movido, agrandado o quitado de esta consola, con las claves de `ClaveAjuste`
        var mandosV: [String: AjusteMando]
        var mandosH: [String: AjusteMando]
        /// El estilo de los botones de la app en su carcasa. nil si la carcasa no trae los suyos
        var botonesCarcasa: Int?
        /// Si lleva el marco con brillo. nil en las que se guardaron antes de poder quitarlo
        var marco: Bool?
    }
}

@MainActor
enum ConsolasGuardadas {
    static let largoNombre = 24

    /// Sin puntos: @AppStorage no se entera de los cambios en las claves que los llevan
    nonisolated static func clave(_ consola: Consola) -> String { "consolasGuardadas_\(consola.rawValue)" }

    private static let textos = [ClavesAspecto.color, ClavesAspecto.estilo, ClavesAspecto.dibujo, MaterialCarcasa.clave, PaletaBotones.clave,
                                 TipoBotones.clave]
    private static let numeros = [ClavesAspecto.opacidad, ClavesAspecto.tamano, FotoFondo.clave]

    static func leer(_ datos: Data) -> [ConsolaGuardada] {
        (try? JSONDecoder().decode([ConsolaGuardada].self, from: datos)) ?? []
    }

    static func datos(_ consolas: [ConsolaGuardada]) -> Data { (try? JSONEncoder().encode(consolas)) ?? Data() }

    static func limpio(_ nombre: String) -> String {
        String(nombre.trimmingCharacters(in: .whitespacesAndNewlines).prefix(largoNombre))
    }

    /// Cómo está ahora mismo esa consola.
    /// - tema: el que se está viendo, que puede ser solo de un juego
    static func actual(_ consola: Consola, tema: String) -> ConsolaGuardada.Aspecto {
        let ajustes = UserDefaults.standard
        let hoja = BotonesCarcasa.hoja(tema, consola)
        return ConsolaGuardada.Aspecto(
            tema: tema,
            modoV: ajustes.string(forKey: consola.claveModoV) ?? consola.modoVertical.rawValue,
            modoH: ajustes.string(forKey: consola.claveModoH) ?? consola.modoHorizontal.rawValue,
            cambiadas: ajustes.bool(forKey: consola.claveCambiadas),
            textos: textos.reduce(into: [:]) { $0[$1] = ClavesAspecto.valor($1, consola) },
            numeros: numeros.reduce(into: [:]) { $0[$1] = ClavesAspecto.valor($1, consola) },
            lado: ClavesAspecto.valor(ClavesAspecto.lado, consola),
            mandosV: suyos(consola, tumbado: false),
            mandosH: suyos(consola, tumbado: true),
            botonesCarcasa: BotonesCarcasa.opciones(hoja).isEmpty ? nil : BotonesCarcasa.elegido(hoja),
            marco: BordeCarcasa.puesto(tema))
    }

    /// Lo deja todo como estaba al guardarla, menos la carcasa: esa la pone el editor, que antes la descarga si hace falta.
    static func poner(_ a: ConsolaGuardada.Aspecto, en consola: Consola) {
        let ajustes = UserDefaults.standard
        for (clave, valor) in a.textos where textos.contains(clave) { ajustes.set(valor, forKey: ClavesAspecto.de(clave, consola)) }
        for (clave, valor) in a.numeros where numeros.contains(clave) { ajustes.set(valor, forKey: ClavesAspecto.de(clave, consola)) }
        ajustes.set(a.lado, forKey: ClavesAspecto.de(ClavesAspecto.lado, consola))
        ajustes.set(a.modoV, forKey: consola.claveModoV)
        ajustes.set(a.modoH, forKey: consola.claveModoH)
        ajustes.set(a.cambiadas, forKey: consola.claveCambiadas)
        for (tumbado, nuevos) in [(false, a.mandosV), (true, a.mandosH)] {
            // Lo de las otras consolas está en el mismo sitio, y no se toca
            let otros = todos(tumbado: tumbado).filter { !ClaveAjuste.esDe(consola, $0.key) }
            ajustes.set(AjustesMandos.datos(otros.merging(nuevos) { _, nuevo in nuevo }), forKey: AjustesMandos.clave(tumbado))
        }
        if let estilo = a.botonesCarcasa { BotonesCarcasa.elegir(estilo, BotonesCarcasa.hoja(a.tema, consola)) }
        if let marco = a.marco { BordeCarcasa.poner(marco, tema(a, consola)) }
    }

    /// Si es la que se está viendo.
    static func esIgual(_ a: ConsolaGuardada.Aspecto, _ puesta: ConsolaGuardada.Aspecto) -> Bool {
        var otra = a
        if otra.marco == nil { otra.marco = puesta.marco }
        return otra == puesta
    }

    /// Si quien la guardó tenía una carcasa que ya no está en la app, se pone la Clásica.
    static func tema(_ a: ConsolaGuardada.Aspecto, _ consola: Consola) -> String {
        if a.tema.isEmpty { return Carcasas.basica }
        return a.tema == Carcasas.basica || Carcasas.hay(a.tema, consola: consola) ? a.tema : "clasica"
    }

    static func pintura(_ a: ConsolaGuardada.Aspecto) -> PinturaCarcasa {
        PinturaCarcasa(color: .de(a.textos[ClavesAspecto.color] ?? ColorCarcasa.lila.id),
                       paleta: PaletaBotones(rawValue: a.textos[PaletaBotones.clave] ?? "") ?? .candy,
                       material: MaterialCarcasa(rawValue: a.textos[MaterialCarcasa.clave] ?? "") ?? .plastic,
                       dibujo: DibujoFondo(rawValue: a.textos[ClavesAspecto.dibujo] ?? "") ?? .lisa,
                       estilo: EstiloArte(rawValue: a.textos[ClavesAspecto.estilo] ?? "") ?? .clay,
                       foto: a.numeros[FotoFondo.clave] ?? 0,
                       botones: TipoBotones(rawValue: a.textos[TipoBotones.clave] ?? "") ?? .rubber)
    }

    private static func todos(tumbado: Bool) -> [String: AjusteMando] {
        AjustesMandos.leer(UserDefaults.standard.data(forKey: AjustesMandos.clave(tumbado)) ?? Data())
    }

    private static func suyos(_ consola: Consola, tumbado: Bool) -> [String: AjusteMando] {
        todos(tumbado: tumbado).filter { ClaveAjuste.esDe(consola, $0.key) && $0.value != AjusteMando() }
    }
}

/// «Mis consolas»: las guardadas, para volver a ponerlas, y el botón de guardar la que se está viendo (MyConsoles en Android).
struct MisConsolas: View {
    let consola: Consola
    let tumbado: Bool
    /// La carcasa que se está viendo
    let tema: String
    /// Sin la lista, solo el botón de guardar
    var conLista = true
    /// La que espera a que se descargue su carcasa
    let esperando: String?
    let alPoner: (ConsolaGuardada) -> Void

    @AppStorage private var datos: Data
    @AppStorage(BotonesCarcasa.claveCambios) private var cambiosBotones = 0
    @AppStorage(BordeCarcasa.claveCambios) private var cambiosMarco = 0
    @State private var nombre = ""
    @State private var nombrandoNueva = false
    @State private var renombrada: ConsolaGuardada?
    @State private var borrada: ConsolaGuardada?
    @State private var guardada = false

    private let tarjeta = Color(hex: 0x2E2747)
    private let tenue = Tinta.cream.opacity(0.65)

    init(consola: Consola, tumbado: Bool, tema: String, conLista: Bool = true, esperando: String? = nil, alPoner: @escaping (ConsolaGuardada) -> Void) {
        self.consola = consola
        self.tumbado = tumbado
        self.tema = tema
        self.conLista = conLista
        self.esperando = esperando
        self.alPoner = alPoner
        _datos = AppStorage(wrappedValue: Data(), ConsolasGuardadas.clave(consola))
    }

    private var consolas: [ConsolaGuardada] { ConsolasGuardadas.leer(datos) }

    var body: some View {
        let todas = consolas
        // Sin leerlos, cambiar los botones o el marco no volvería a marcar la que se lleva puesta
        let _ = cambiosBotones + cambiosMarco
        VStack(alignment: .leading, spacing: 10) {
            if conLista {
                Text(T("Mis consolas")).font(.system(size: 15, weight: .heavy, design: .rounded))
                if todas.isEmpty {
                    Text(T("Guarda tu consola con sus colores, sus botones y todo en su sitio, y vuelve a ponerla cuando quieras."))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(tenue)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    let puesta = ConsolasGuardadas.actual(consola, tema: tema)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: tumbado ? 120 : 82), spacing: 8)], spacing: 8) {
                        ForEach(todas) { c in ficha(c, elegida: ConsolasGuardadas.esIgual(c.aspecto, puesta)) }
                    }
                }
            }
            botonGuardar(cuantas: todas.count)
        }
        .alert(T("Nombre de la consola"), isPresented: $nombrandoNueva) {
            TextField(T("Nombre de la consola"), text: $nombre)
            Button(T("Cancelar"), role: .cancel) {}
            Button(T("Guardar")) { guardarNueva() }
        }
        .alert(T("Nombre de la consola"), isPresented: abierta($renombrada), presenting: renombrada) { c in
            TextField(T("Nombre de la consola"), text: $nombre)
            Button(T("Cancelar"), role: .cancel) {}
            Button(T("Guardar")) { renombrar(c) }
        }
        .alert(String(format: T("¿Borrar «%@»?"), borrada?.nombre ?? ""), isPresented: abierta($borrada), presenting: borrada) { c in
            Button(T("Cancelar"), role: .cancel) {}
            Button(T("Borrar"), role: .destructive) { escribir(consolas.filter { $0.id != c.id }) }
        } message: { _ in
            Text(T("La consola que llevas puesta no cambia."))
        }
    }

    private func ficha(_ c: ConsolaGuardada, elegida: Bool) -> some View {
        let modo = ModoPantallas(rawValue: tumbado ? c.aspecto.modoH : c.aspecto.modoV) ?? .iguales
        return VStack(spacing: 4) {
            MiniConsola(consola: consola, tema: ConsolasGuardadas.tema(c.aspecto, consola), modo: modo, tumbado: tumbado,
                        cambiadas: c.aspecto.cambiadas, pintura: ConsolasGuardadas.pintura(c.aspecto))
                .overlay { if esperando == c.id { ProgressView().tint(.white) } }
            Text(c.nombre)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .lineLimit(1)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(tarjeta))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(elegida ? Color.white : .clear, lineWidth: 2.5))
        .contentShape(Rectangle())
        .onTapGesture {
            Vibracion.toque()
            alPoner(c)
        }
        .overlay(alignment: .topTrailing) { opciones(c) }
    }

    private func opciones(_ c: ConsolaGuardada) -> some View {
        Menu {
            Button {
                nombre = c.nombre
                renombrada = c
            } label: { Label(T("Cambiar el nombre"), systemImage: "pencil") }
            Button { cambiar(c) } label: { Label(T("Guardar aquí la de ahora"), systemImage: "square.and.arrow.down") }
            Button(role: .destructive) { borrada = c } label: { Label(T("Borrar"), systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color(hex: 0x1F1933).opacity(0.8)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(String(format: T("Opciones de %@"), c.nombre))
    }

    private func botonGuardar(cuantas: Int) -> some View {
        Button {
            Vibracion.toque()
            nombre = String(format: T("Mi consola %d"), cuantas + 1)
            nombrandoNueva = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: guardada ? "checkmark" : "square.and.arrow.down.fill")
                Text(T(guardada ? "Guardada en «Mis consolas»" : "Guardar esta consola"))
                Spacer()
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(Tinta.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Tinta.amber))
        }
        .buttonStyle(.plain)
        .task(id: guardada) {
            guard guardada else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guardada = false
        }
    }

    private func abierta(_ cual: Binding<ConsolaGuardada?>) -> Binding<Bool> {
        Binding(get: { cual.wrappedValue != nil }, set: { if !$0 { cual.wrappedValue = nil } })
    }

    // MARK: Guardar

    private func escribir(_ nuevas: [ConsolaGuardada]) { datos = ConsolasGuardadas.datos(nuevas) }

    /// Las más nuevas van delante
    private func guardarNueva() {
        let limpio = ConsolasGuardadas.limpio(nombre)
        let suyo = limpio.isEmpty ? String(format: T("Mi consola %d"), consolas.count + 1) : limpio
        escribir([ConsolaGuardada(nombre: suyo, aspecto: ConsolasGuardadas.actual(consola, tema: tema))] + consolas)
        guardada = true
    }

    private func renombrar(_ c: ConsolaGuardada) {
        let limpio = ConsolasGuardadas.limpio(nombre)
        guard !limpio.isEmpty else { return }
        escribir(consolas.map { otra in
            guard otra.id == c.id else { return otra }
            var nueva = otra
            nueva.nombre = limpio
            return nueva
        })
    }

    private func cambiar(_ c: ConsolaGuardada) {
        let ahora = ConsolasGuardadas.actual(consola, tema: tema)
        escribir(consolas.map { otra in
            guard otra.id == c.id else { return otra }
            var nueva = otra
            nueva.aspecto = ahora
            return nueva
        })
        guardada = true
    }
}
