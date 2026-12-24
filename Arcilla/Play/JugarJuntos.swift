import Combine
import Foundation
import Network
import SwiftUI

/// Lo que puede fallar en una sala (RoomError en Android). Los números son los que devuelve EmuCore.
enum FalloSala: Int {
    case sinListo = -1, crear = -2, conectar = -3, nombre = -4, llena = -5, version = -6, mismaConsola = -7
    case cortada = -100, sinWifi = -101, sinPermiso = -102

    var texto: String {
        switch self {
        case .sinListo: "El juego todavía no está listo. Prueba otra vez."
        case .crear: "No se ha podido crear la sala. Prueba otra vez."
        case .conectar, .nombre: "No se ha podido entrar. Mirad que los dos estéis en el mismo Wi-Fi y con el mismo juego abierto."
        case .llena: "La sala está llena."
        case .version: "Las dos apps tienen que ser de la misma versión. Actualizadlas."
        case .mismaConsola: "En la sala ya hay una consola igual que esta. Los datos de la consola están copiados de un móvil a otro."
        case .cortada: "Se ha cortado la conexión con la sala."
        case .sinWifi: "Este móvil no está en ningún Wi-Fi. Conéctalo a uno o comparte el tuyo."
        case .sinPermiso: "emusoto no tiene permiso para usar la red local. Actívalo en Ajustes → emusoto → Red local."
        }
    }
}

/// Una sala que hay en la misma wifi
struct SalaCerca: Identifiable, Equatable {
    let anfitrion: String
    /// Un móvil que comparte su wifi mientras está en otra tiene dos, y a cada persona solo le vale una
    let direcciones: [String]
    var id: String { direcciones.joined(separator: ",") }
}

/// «Jugar juntos» (PlayRoom.kt en Android): la sala en la que está este móvil y las que se pueden elegir.
///
/// Las salas se anuncian en la wifi con el nombre y la dirección juntos, para no tener que preguntarla.
@MainActor
final class SalaJuego: ObservableObject {
    /// Cómo ven los demás a esta persona
    @Published private(set) var nombre: String
    /// Quién está en la sala, o nil si no se está en ninguna
    @Published private(set) var miembros: [String]?
    /// El número de la sala, si la ha creado este móvil. Puede haber varios, uno por cada wifi
    @Published private(set) var direccion: String?
    @Published private(set) var ocupada = false
    @Published private(set) var fallo: FalloSala?
    @Published private(set) var cerca: [SalaCerca] = []

    var dentro: Bool { miembros != nil }

    private let tipo: String
    private let puerto: Int32
    private var buscador: NWBrowser?
    private var anuncio: NetService?
    private var vigilante: Task<Void, Never>?
    private var cerrada = false

    private static let claveNombre = "nombreSala"
    private nonisolated static let maximoNombre = 20
    /// El nombre de un anuncio no puede pasar de 63 bytes, y el sistema puede añadirle un número detrás
    private static let maximoAnuncio = 58
    private nonisolated static let maximoDirecciones = 3
    private nonisolated static let sinRespuesta = -3
    private nonisolated static let nombreRepetido = -4

    init(consola: Consola) {
        let es3DS = consola == .tres
        tipo = es3DS ? "_emusoto-3ds._udp" : "_emusoto-ds._udp"
        puerto = es3DS ? 24872 : 24873
        let guardado = UserDefaults.standard.string(forKey: Self.claveNombre) ?? UIDevice.current.name
        let limpio = Self.limpiar(guardado)
        nombre = limpio.isEmpty ? "iPhone" : limpio
    }

    func cambiarNombre(_ nuevo: String) {
        let limpio = Self.limpiar(nuevo)
        guard !limpio.isEmpty else { return }
        nombre = limpio
        UserDefaults.standard.set(limpio, forKey: Self.claveNombre)
    }

    func crear() {
        let propias = Self.redesPropias().map(\.direccion)
        guard !propias.isEmpty else {
            fallo = .sinWifi
            return
        }
        entrar(anfitrion: propias) { EmuCore.shared.crearSala(nombre: $0) }
    }

    func entrar(en otra: String) {
        entrar(en: [otra.trimmingCharacters(in: .whitespaces)])
    }

    func entrar(en sala: SalaCerca) {
        entrar(en: sala.direcciones)
    }

    private func entrar(en direcciones: [String]) {
        entrar(anfitrion: nil) { Self.probar(direcciones, nombre: $0) }
    }

    /// Los primeros paquetes se pueden perder si la wifi va mal o el otro móvil estaba dormido: se prueba dos veces
    private nonisolated static func probar(_ direcciones: [String], nombre: String) -> Int {
        let redes = redesPropias()
        let cercanas = direcciones.filter { otra in redes.contains { $0.contiene(otra) } }
        var resultado = sinRespuesta
        for _ in 0..<2 {
            for direccion in cercanas.isEmpty ? direcciones : cercanas {
                resultado = EmuCore.shared.entrarEnSala(direccion, nombre: nombre)
                if resultado != sinRespuesta { return resultado }
            }
        }
        return resultado
    }

    private func entrar(anfitrion: [String]?, _ accion: @escaping @Sendable (String) -> Int) {
        guard !ocupada, !dentro else { return }
        ocupada = true
        fallo = nil
        let mio = nombre
        Task {
            let resultado: Int = await Self.fuera {
                // Dos iPhone se llaman igual si nadie cambia el nombre
                var r = accion(mio)
                var numero = 2
                while r == Self.nombreRepetido, numero <= 5 {
                    r = accion("\(mio) \(numero)")
                    numero += 1
                }
                return r
            }
            ocupada = false
            guard !cerrada else { return }
            guard resultado == 0 else {
                fallo = FalloSala(rawValue: resultado) ?? .conectar
                return
            }
            let quienes: [String]? = await Self.fuera { EmuCore.shared.miembrosDeSala() }
            guard !cerrada else { return }
            miembros = quienes ?? [mio]
            direccion = anfitrion?.joined(separator: " / ")
            dejarDeBuscar()
            if let anfitrion { anunciar(anfitrion) }
            vigilar()
        }
    }

    private func vigilar() {
        vigilante?.cancel()
        vigilante = Task { [weak self] in
            while true {
                guard (try? await Task.sleep(nanoseconds: 1_000_000_000)) != nil else { return }
                let quienes: [String]? = await Self.fuera { EmuCore.shared.miembrosDeSala() }
                guard let self, !Task.isCancelled else { return }
                if let quienes {
                    if self.miembros != quienes { self.miembros = quienes }
                } else {
                    self.fueraDeSala()
                    self.fallo = .cortada
                    await Self.fuera { EmuCore.shared.salirDeSala() }
                    return
                }
            }
        }
    }

    func salir() {
        guard dentro else { return }
        vigilante?.cancel()
        fueraDeSala()
        fallo = nil
        ocupada = true
        Task {
            await Self.fuera { EmuCore.shared.salirDeSala() }
            ocupada = false
        }
    }

    private func fueraDeSala() {
        miembros = nil
        direccion = nil
        anuncio?.stop()
        anuncio = nil
    }

    /// Al cerrar el juego. De la sala sale el propio motor (EmuCore.cerrarSala).
    func cerrar() {
        cerrada = true
        vigilante?.cancel()
        dejarDeBuscar()
        fueraDeSala()
    }

    /// Lo que espera a la red no puede ir en el hilo principal
    private nonisolated static func fuera<R: Sendable>(_ trabajo: @escaping @Sendable () -> R) async -> R {
        await withCheckedContinuation { (seguir: CheckedContinuation<R, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { seguir.resume(returning: trabajo()) }
        }
    }

    // MARK: Las salas de la wifi

    func buscar() {
        guard buscador == nil, !dentro, !cerrada else { return }
        let nuevo = NWBrowser(for: .bonjour(type: tipo, domain: nil), using: .udp)
        nuevo.browseResultsChangedHandler = { [weak self] resultados, _ in
            var nombres: [String] = []
            for resultado in resultados {
                if case .service(let anunciado, _, _, _) = resultado.endpoint { nombres.append(anunciado) }
            }
            Task { @MainActor in self?.encontradas(nombres) }
        }
        nuevo.stateUpdateHandler = { [weak self] estado in
            guard case .waiting(let error) = estado, case .dns(let codigo) = error, codigo == -65570 else { return }
            // kDNSServiceErr_PolicyDenied: dijo que no a la red local
            Task { @MainActor in self?.fallo = .sinPermiso }
        }
        nuevo.start(queue: .main)
        buscador = nuevo
    }

    func dejarDeBuscar() {
        buscador?.cancel()
        buscador = nil
        cerca = []
    }

    private func encontradas(_ nombres: [String]) {
        guard buscador != nil else { return }
        let propias = Set(Self.redesPropias().map(\.direccion))
        var salas: [SalaCerca] = []
        for sala in nombres.compactMap(Self.leer) where propias.isDisjoint(with: sala.direcciones) && !salas.contains(where: { $0.id == sala.id }) {
            salas.append(sala)
        }
        cerca = salas.sorted { $0.anfitrion < $1.anfitrion }
    }

    /// Android lee lo mismo: el nombre, y las direcciones con comas
    private func anunciar(_ propias: [String]) {
        let numeros = propias.joined(separator: ",")
        var corto = nombre
        while corto.utf8.count + 1 + numeros.utf8.count > Self.maximoAnuncio { corto.removeLast() }
        let nuevo = NetService(domain: "", type: tipo + ".", name: "\(corto)|\(numeros)", port: puerto)
        nuevo.publish()
        anuncio = nuevo
    }

    /// iOS o Android añaden un número detrás si ya hay otro anuncio igual
    private nonisolated static func leer(_ anunciado: String) -> SalaCerca? {
        guard let barra = anunciado.lastIndex(of: "|") else { return nil }
        let resto = anunciado[anunciado.index(after: barra)...]
        let numeros = String(resto.prefix { $0 == "." || $0 == "," || ("0"..."9").contains($0) })
        let direcciones = numeros.split(separator: ",").map(String.init).filter(esDireccion)
        guard !direcciones.isEmpty else { return nil }
        return SalaCerca(anfitrion: String(anunciado[..<barra]), direcciones: direcciones)
    }

    nonisolated static func esDireccion(_ texto: String) -> Bool {
        let partes = texto.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
        guard partes.count == 4 else { return false }
        return partes.allSatisfy { parte in
            guard let n = Int(parte), parte.count <= 3 else { return false }
            return (0...255).contains(n)
        }
    }

    private nonisolated static func limpiar(_ nombre: String) -> String {
        let sinRaros = nombre.unicodeScalars.map { (letra: Unicode.Scalar) -> Character in
            letra == "|" || CharacterSet.controlCharacters.contains(letra) ? " " : Character(letra)
        }
        let limpio = String(sinRaros).trimmingCharacters(in: .whitespaces)
        return String(limpio.prefix(maximoNombre)).trimmingCharacters(in: .whitespaces)
    }

    /// Una wifi en la que está este móvil, o la que comparte
    private struct Red {
        let nombre: String
        let direccion: String
        let numero: UInt32
        let mascara: UInt32

        /// Si esa dirección es de esta misma red
        func contiene(_ otra: String) -> Bool {
            var suya = in_addr()
            guard inet_pton(AF_INET, otra, &suya) == 1 else { return false }
            return suya.s_addr & mascara == numero & mascara
        }
    }

    /// Primero la wifi en la que está el móvil y luego la que comparte
    private nonisolated static func redesPropias() -> [Red] {
        var lista: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&lista) == 0 else { return [] }
        defer { freeifaddrs(lista) }
        var redes: [Red] = []
        var actual = lista
        while let interfaz = actual {
            defer { actual = interfaz.pointee.ifa_next }
            guard let sitio = interfaz.pointee.ifa_addr, sitio.pointee.sa_family == sa_family_t(AF_INET),
                  let mascara = interfaz.pointee.ifa_netmask else { continue }
            let nombre = String(cString: interfaz.pointee.ifa_name)
            guard nombre.hasPrefix("bridge") || nombre.hasPrefix("en") else { continue }
            var numero = Self.numero(sitio)
            var texto = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &numero, &texto, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let direccion = String(cString: texto)
            // 169.254: conectado a algo que no es una wifi (un cable, por ejemplo)
            if direccion.hasPrefix("169.254.") { continue }
            redes.append(Red(nombre: nombre, direccion: direccion, numero: numero.s_addr, mascara: Self.numero(mascara).s_addr))
        }
        let wifi = redes.filter { !$0.nombre.hasPrefix("bridge") }.sorted { $0.nombre < $1.nombre }
        let compartida = redes.filter { $0.nombre.hasPrefix("bridge") }
        return Array((wifi + compartida).prefix(maximoDirecciones))
    }

    private nonisolated static func numero(_ sitio: UnsafeMutablePointer<sockaddr>) -> in_addr {
        // Solo la dirección: la máscara puede venir más corta que un sockaddr_in
        UnsafeRawPointer(sitio).loadUnaligned(fromByteOffset: 4, as: in_addr.self)
    }
}

/// El panel «Jugar juntos» del menú de pausa (PlayRoomPanel.kt en Android).
struct PanelJugarJuntos: View {
    @ObservedObject var sala: SalaJuego
    let alJugar: () -> Void
    let alVolver: () -> Void
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema
    @State private var cambiandoNombre = false
    @State private var escribiendoNumero = false
    @State private var texto = ""

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 10) {
            HStack {
                Text(T("Jugar juntos")).font(.system(size: 20, weight: .heavy, design: .rounded))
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
                    if let miembros = sala.miembros { dentro(miembros, colores) } else { fuera(colores) }
                }
                .padding(.bottom, 4)
            }
        }
        .foregroundStyle(colores.texto)
        .frame(maxWidth: 400, maxHeight: 560)
        .ventanaArcilla(vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay, esquema)
        .alert(T("Tu nombre"), isPresented: $cambiandoNombre) {
            TextField(T("Tu nombre"), text: $texto)
            Button(T("Cancelar"), role: .cancel) {}
            Button(T("Aceptar")) { sala.cambiarNombre(texto) }
        }
        .alert(T("Número de la sala"), isPresented: $escribiendoNumero) {
            TextField(T("Número de la sala"), text: $texto).keyboardType(.decimalPad)
            Button(T("Cancelar"), role: .cancel) {}
            Button(T("Entrar")) { escrito() }
        }
        .onAppear { sala.buscar() }
        .onDisappear { sala.dejarDeBuscar() }
        .onChange(of: sala.dentro) { _, si in if !si { sala.buscar() } }
    }

    /// En algunos idiomas el teclado de números trae coma en vez de punto
    private func escrito() {
        let numero = texto.replacingOccurrences(of: ",", with: ".")
        if SalaJuego.esDireccion(numero) { sala.entrar(en: numero) }
    }

    @ViewBuilder
    private func fuera(_ colores: ColoresUI) -> some View {
        pista("Para jugar con otra persona, los dos móviles tienen que estar en el mismo Wi-Fi, o uno conectado al Wi-Fi que comparte el otro. Abrid los dos el juego. Uno crea la sala y el otro entra.", colores)
        if let fallo = sala.fallo {
            Text(T(fallo.texto))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(hex: 0xE0504C))
                .fixedSize(horizontal: false, vertical: true)
        }
        BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { texto = sala.nombre; cambiandoNombre = true }) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Tu nombre")).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(colores.tenue)
                    Text(sala.nombre).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "pencil").font(.system(size: 18, weight: .heavy)).foregroundStyle(colores.tenue)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        if sala.ocupada {
            HStack(spacing: 12) {
                ProgressView().tint(Tinta.amber)
                Text(T("Conectando…")).font(.system(size: 16, weight: .heavy, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        } else {
            boton("Crear sala", Tinta.amber, Color(hex: 0xB8741A), Tinta.ink, 17) { sala.crear() }
            Text(T("Salas cerca")).font(.system(size: 16, weight: .heavy, design: .rounded)).padding(.top, 4)
            if sala.cerca.isEmpty { pista("Buscando… Aquí saldrá la sala cuando la otra persona la cree.", colores) }
            ForEach(sala.cerca) { otra in
                BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { sala.entrar(en: otra) }) {
                    HStack {
                        Text(otra.anfitrion).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(T("Entrar")).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(colores.tenue)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                }
            }
            boton("¿No sale? Escribe el número de la sala", colores.tarjeta, colores.borde, colores.texto, 15) {
                texto = ""
                escribiendoNumero = true
            }
        }
    }

    @ViewBuilder
    private func dentro(_ miembros: [String], _ colores: ColoresUI) -> some View {
        Text(String(format: T("En la sala: %d"), miembros.count)).font(.system(size: 17, weight: .heavy, design: .rounded))
        ForEach(Array(miembros.enumerated()), id: \.offset) { _, quien in
            HStack(spacing: 8) {
                Image(systemName: "person.fill").foregroundStyle(colores.tenue).frame(width: 22)
                Text(quien).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(1)
            }
        }
        if let numero = sala.direccion {
            Text(String(format: T("Número de la sala: %@"), numero)).font(.system(size: 16, weight: .heavy, design: .rounded))
            pista("Solo hace falta si a la otra persona no le sale la sala en la lista.", colores)
        }
        pista(miembros.count < 2 ? "Esperando a la otra persona…" : Self.listos, colores)
        boton("Volver al juego", Tinta.amber, Color(hex: 0xB8741A), Tinta.ink, 17, alJugar)
        boton("Salir de la sala", colores.tarjeta, colores.borde, colores.texto, 15) { sala.salir() }
    }

    private static let listos = "¡Ya estáis juntos! Volved los dos al juego y entrad en su modo multijugador, como con dos consolas de verdad. Mientras jugáis no abráis este menú: para el juego y se puede cortar."

    private func boton(_ nombre: String, _ cara: Color, _ canto: Color, _ tinta: Color, _ letra: CGFloat, _ accion: @escaping () -> Void) -> some View {
        BotonArcilla(cara: cara, canto: canto, accion: accion) {
            Text(T(nombre))
                .font(.system(size: letra, weight: .heavy, design: .rounded))
                .foregroundStyle(tinta)
                .multilineTextAlignment(.center)
                .padding(.vertical, 13)
                .padding(.horizontal, 12)
        }
    }

    private func pista(_ frase: String, _ colores: ColoresUI) -> some View {
        Text(T(frase))
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .fixedSize(horizontal: false, vertical: true)
    }
}
