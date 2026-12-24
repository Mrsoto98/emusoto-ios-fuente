import Security
import SwiftUI
import UIKit

/// La cuenta de RetroAchievements y cómo se juega con ella. Los logros son solo para DS, como en Android.
enum CuentaLogros {
    static let claveUsuario = "logrosUsuario"
    static let claveDuro = "logrosDuro"
    static let clavePresencia = "logrosPresencia"
    static let claveRetos = "logrosRetos"
    static let claveProgreso = "logrosProgreso"
    static let claveMarcas = "logrosMarcas"

    static var usuario: String? { UserDefaults.standard.string(forKey: claveUsuario).flatMap { $0.isEmpty ? nil : $0 } }

    /// Se puede haber salido de la cuenta, o puede venir el usuario de una copia de otro iPhone, que no trae la llave
    static var abierta: Bool { usuario != nil && llave != nil }

    /// Modo Hardcore: sin cargar momentos, sin rebobinar y sin trucos
    static var duro: Bool { abierta && UserDefaults.standard.bool(forKey: claveDuro) }

    static func activo(_ clave: String) -> Bool { UserDefaults.standard.object(forKey: clave) as? Bool ?? true }

    static func entrar(usuario: String, llave: String) {
        guardarLlave(llave)
        UserDefaults.standard.set(usuario, forKey: claveUsuario)
    }

    static func salir() {
        guardarLlave(nil)
        UserDefaults.standard.removeObject(forKey: claveUsuario)
    }

    /// Antes de abrir un juego de DS. Lo que se cambie después en Ajustes vale para el siguiente.
    static func preparar() {
        EmuLogros.preparar(usuario: usuario, llave: llave, duro: duro, presencia: activo(clavePresencia))
    }

    // La llave de la cuenta va en el llavero del iPhone. La contraseña no se guarda
    private static let sitio: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "retroachievements",
        kSecAttrAccount as String: "llave",
    ]

    static var llave: String? {
        var busqueda = sitio
        busqueda[kSecReturnData as String] = true
        var salida: CFTypeRef?
        guard SecItemCopyMatching(busqueda as CFDictionary, &salida) == errSecSuccess, let datos = salida as? Data else { return nil }
        return String(data: datos, encoding: .utf8)
    }

    private static func guardarLlave(_ llave: String?) {
        SecItemDelete(sitio as CFDictionary)
        guard let llave else { return }
        var nueva = sitio
        nueva[kSecValueData as String] = Data(llave.utf8)
        nueva[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(nueva as CFDictionary, nil)
    }
}

/// Lo que se enseña de los logros mientras se juega: tarjetas arriba y avisos pequeños en la esquina.
@MainActor
final class AvisosLogros: ObservableObject {
    struct Tarjeta: Identifiable, Equatable {
        let id = UUID()
        let titulo: String
        let texto: String
        var dibujo: URL?
    }

    struct Pequeno: Identifiable, Equatable {
        let id: String
        var icono: String
        var dibujo: URL?
        var texto: String
    }

    @Published private(set) var tarjeta: Tarjeta?
    @Published private(set) var pequenos: [Pequeno] = []
    /// El juego tiene logros y ya se pueden ver
    @Published private(set) var hayLogros = false
    /// Hay logros que el servidor todavía no sabe que se han conseguido
    @Published private(set) var sinConexion = false

    private var cola: [Tarjeta] = []

    func escuchar() {
        EmuLogros.alAvisar = { [weak self] noticia in
            MainActor.assumeIsolated { self?.llega(noticia) }
        }
    }

    func parar() {
        EmuLogros.alAvisar = nil
        cola = []
        tarjeta = nil
        pequenos = []
        hayLogros = false
        sinConexion = false
    }

    private func llega(_ n: EmuNoticiaLogros) {
        let conRetos = CuentaLogros.activo(CuentaLogros.claveRetos)
        let conProgreso = CuentaLogros.activo(CuentaLogros.claveProgreso)
        let conMarcas = CuentaLogros.activo(CuentaLogros.claveMarcas)
        switch n.tipo {
        case .listos:
            hayLogros = true
            guard let lista = EmuLogros.lista() else { return }
            ensenar(T("Logros cargados"), String(format: T("Desbloqueados: %d/%d"), lista.conseguidos, lista.total))
        case .ninguno: ensenar("RetroAchievements", T("Este juego no tiene logros"))
        case .fallo: ensenar(T("¡Error al cargar los logros!"), T("Mira si tienes internet."))
        case .caducada: ensenar(T("¡Error al cargar los logros!"), T("Vuelve a iniciar sesión en Ajustes, Logros."))
        case .conseguido:
            guard let logro = n.logro else { return }
            Vibracion.toque()
            ensenar(T("¡Logro desbloqueado!"), logro.titulo + " · " + String(format: T("%d puntos"), logro.puntos), logro.dibujo)
        case .completo: ensenar(String(format: T(CuentaLogros.duro ? "%@ dominado" : "%@ completado"), n.titulo), T("Has conseguido todos los logros."))
        case .retoEmpieza:
            guard conRetos, let logro = n.logro else { return }
            poner(Pequeno(id: "reto\(logro.numero)", icono: "flag.fill", dibujo: logro.dibujo, texto: T("Reto empezado")), quitaTexto: true)
        case .retoAcaba: if let logro = n.logro { quitar("reto\(logro.numero)") }
        case .progreso:
            guard conProgreso, let logro = n.logro else { return }
            poner(Pequeno(id: "progreso", icono: "chart.bar.fill", dibujo: logro.dibujo, texto: logro.progreso))
        case .progresoFin: quitar("progreso")
        case .marcaEmpieza: if conMarcas { ensenar(n.titulo, T("¡Empieza el intento de clasificación!")) }
        case .marcador: if conMarcas { poner(Pequeno(id: "marcador\(n.numero)", icono: "stopwatch.fill", texto: n.texto)) }
        case .marcadorFin: quitar("marcador\(n.numero)")
        case .marcaFalla: if conMarcas { ensenar(n.titulo, T("Intento fallido")) }
        case .marcaEnviada: if conMarcas { ensenar(n.titulo, String(format: T("Marca enviada: %@"), n.texto)) }
        case .puesto:
            if conMarcas { ensenar(n.titulo, String(format: T("%1$@ • Puesto %2$d de %3$d"), n.texto, n.puesto, n.participantes)) }
        case .sinConexion:
            sinConexion = true
            poner(Pequeno(id: "conexion", icono: "wifi.exclamationmark", texto: T("Sin conexión")), quitaTexto: true)
        case .conectado:
            sinConexion = false
            quitar("conexion")
        @unknown default: break
        }
    }

    private func poner(_ p: Pequeno, quitaTexto: Bool = false) {
        withAnimation {
            if let i = pequenos.firstIndex(where: { $0.id == p.id }) { pequenos[i] = p } else { pequenos.append(p) }
        }
        guard quitaTexto else { return }
        // El nombre se lee un momento y luego queda solo el dibujo, para no estorbar
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated { self?.quitarTexto(p.id) }
        }
    }

    private func quitarTexto(_ id: String) {
        guard let i = pequenos.firstIndex(where: { $0.id == id }) else { return }
        withAnimation { pequenos[i].texto = "" }
    }

    private func quitar(_ id: String) {
        withAnimation { pequenos.removeAll { $0.id == id } }
    }

    private func ensenar(_ titulo: String, _ texto: String, _ dibujo: URL? = nil) {
        cola.append(Tarjeta(titulo: titulo, texto: texto, dibujo: dibujo))
        if tarjeta == nil { siguiente() }
    }

    /// De una en una, 5 segundos y medio cada una, como en Android.
    private func siguiente() {
        guard !cola.isEmpty else {
            withAnimation { tarjeta = nil }
            return
        }
        let nueva = cola.removeFirst()
        withAnimation { tarjeta = nueva }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.tarjeta?.id == nueva.id { self.siguiente() }
            }
        }
    }
}

/// El dibujo de un logro, que se descarga de la web.
struct DibujoLogro: View {
    let url: URL?
    let lado: CGFloat

    var body: some View {
        AsyncImage(url: url) { imagen in
            imagen.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "trophy.fill")
                .font(.system(size: lado * 0.5, weight: .bold))
                .foregroundStyle(Tinta.amber)
                .frame(width: lado, height: lado)
                .background(Color.black.opacity(0.25))
        }
        .frame(width: lado, height: lado)
        .clipShape(RoundedRectangle(cornerRadius: lado * 0.18))
    }
}

/// Las tarjetas y los avisos pequeños, encima del juego. No recogen toques.
struct CapaLogros: View {
    @ObservedObject var avisos: AvisosLogros
    let vista: CGSize
    let margenes: EdgeInsets

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(avisos.pequenos) { p in pequeno(p) }
            }
            .padding(.leading, margenes.leading + 8)
            .padding(.top, margenes.top + 8)
            if let t = avisos.tarjeta {
                tarjeta(t)
                    .padding(.top, margenes.top + 8)
                    .padding(.horizontal, 16)
                    .frame(width: vista.width)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(width: vista.width, height: vista.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func tarjeta(_ t: AvisosLogros.Tarjeta) -> some View {
        HStack(spacing: 12) {
            DibujoLogro(url: t.dibujo, lado: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.titulo).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(2)
                Text(t.texto).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(2).opacity(0.8)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Tinta.cream)
        .padding(10)
        .frame(maxWidth: 360)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0x1F1933)))
        .accessibilityElement(children: .combine)
    }

    private func pequeno(_ p: AvisosLogros.Pequeno) -> some View {
        HStack(spacing: 6) {
            if p.dibujo != nil {
                DibujoLogro(url: p.dibujo, lado: 26)
            } else {
                Image(systemName: p.icono).font(.system(size: 14, weight: .heavy)).frame(width: 26, height: 26)
            }
            if !p.texto.isEmpty {
                Text(p.texto).font(.system(size: 12, weight: .heavy, design: .rounded).monospacedDigit()).padding(.trailing, 4)
            }
        }
        .foregroundStyle(.white)
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.55)))
        .opacity(p.texto.isEmpty ? 0.5 : 1)
    }
}

// MARK: - La lista

extension EmuTipoLogros {
    var nombre: String {
        switch self {
        case .pendientes: T("Pendientes")
        case .recientes: T("Conseguidos hace poco")
        case .retos: T("Retos activos")
        case .casi: T("Casi conseguidos")
        case .bloqueados: T("Bloqueados")
        case .conseguidos: T("Conseguidos")
        case .sinSoporte: T("No funcionan en esta app")
        @unknown default: ""
        }
    }
}

/// Los logros de un juego por apartados, con lo que se lleva conseguido (RomRetroAchievementsUi en Android).
struct ListaLogros: View {
    let lista: EmuListaLogros
    let duro: Bool
    let colores: ColoresUI
    @State private var abierto: UInt32?

    var body: some View {
        if lista.total == 0 {
            Text(T("Este juego no tiene logros"))
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else {
            LazyVStack(alignment: .leading, spacing: 8) {
                resumen
                ForEach(Array(lista.grupos.enumerated()), id: \.offset) { _, g in
                    Text(titulo(g))
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(colores.tenue)
                        .padding(.top, 8)
                    ForEach(g.logros, id: \.numero) { logro in fila(logro) }
                }
            }
        }
    }

    private func titulo(_ g: EmuGrupoLogros) -> String {
        guard let coleccion = g.coleccion, !coleccion.isEmpty else { return g.tipo.nombre }
        return g.tipo.nombre + " · " + coleccion
    }

    private var resumen: some View {
        let parte = Double(lista.conseguidos) / Double(lista.total)
        let cuenta = String(format: T("%d de %d logros"), lista.conseguidos, lista.total)
        let puntos = String(format: T("%d de %d puntos"), lista.puntos, lista.puntosTotales)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(duro ? "Hardcore" : "Softcore")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tinta.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(duro ? Color(hex: 0xF2746A) : Tinta.amber))
                Spacer()
                Text(verbatim: "\(Int(parte * 100)) %").font(.system(size: 15, weight: .heavy, design: .rounded))
            }
            BarraLogro(parte: parte, colores: colores)
            Text(cuenta + " · " + puntos)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
    }

    private func fila(_ l: EmuLogro) -> some View {
        let entero = abierto == l.numero
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                DibujoLogro(url: l.dibujo, lado: 48)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(l.titulo).font(.system(size: 15, weight: .heavy, design: .rounded)).lineLimit(entero ? nil : 1)
                        if l.sePierde {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .bold))
                                .accessibilityLabel(T("Logro perdible"))
                        }
                    }
                    Text(l.descripcion)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                        .lineLimit(entero ? nil : 2)
                    if !l.progreso.isEmpty {
                        HStack(spacing: 8) {
                            Text(l.progreso).font(.system(size: 12, weight: .heavy, design: .rounded).monospacedDigit())
                            BarraLogro(parte: l.parte, colores: colores)
                        }
                    }
                }
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    Text(verbatim: "\(l.puntos)").font(.system(size: 15, weight: .heavy, design: .rounded))
                    Text(T("PTS")).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(colores.tenue)
                }
            }
            if entero {
                if l.sePierde {
                    Text(T("Este logro se puede perder durante una partida"))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                }
                Button {
                    if let url = URL(string: "https://retroachievements.org/achievement/\(l.numero)") { UIApplication.shared.open(url) }
                } label: {
                    Label(T("Ver logro"), systemImage: "link").font(.system(size: 14, weight: .heavy, design: .rounded))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Tinta.amber)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { abierto = entero ? nil : l.numero } }
    }
}

private struct BarraLogro: View {
    let parte: Double
    let colores: ColoresUI

    var body: some View {
        GeometryReader { g in
            let ancho: CGFloat = g.size.width * CGFloat(min(max(parte, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(colores.borde.opacity(0.6))
                Capsule().fill(Tinta.amber).frame(width: ancho)
            }
        }
        .frame(height: 6)
    }
}

/// «Logros» del menú de pausa.
struct PanelLogros: View {
    let duro: Bool
    let alVolver: () -> Void
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema
    @State private var lista: EmuListaLogros?

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 10) {
            HStack {
                Text(T("Logros")).font(.system(size: 20, weight: .heavy, design: .rounded))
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
                if let lista { ListaLogros(lista: lista, duro: duro, colores: colores) }
            }
        }
        .foregroundStyle(colores.texto)
        .frame(maxWidth: 420, maxHeight: 600)
        .ventanaArcilla(vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay, esquema)
        .onAppear { lista = EmuLogros.lista() }
    }
}

/// Los logros de un juego que no está abierto, desde su ficha en la estantería.
struct PaginaLogrosJuego: View {
    let juego: Juego
    @AppStorage(Preferencias.tema) private var tema = TemaApp.sistema.rawValue
    @AppStorage(CuentaLogros.claveUsuario) private var usuario = ""
    @Environment(\.colorScheme) private var esquema
    @Environment(\.dismiss) private var cerrar
    @State private var lista: EmuListaLogros?
    @State private var cargando = false
    @State private var fallo = false

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 0) {
            HStack {
                Text(T("Logros")).font(.system(size: 24, weight: .heavy, design: .rounded))
                Spacer()
                Button {
                    Vibracion.toque()
                    cerrar()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .heavy))
                        .frame(width: 46, height: 46)
                        .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(T("Cerrar"))
            }
            .padding(18)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(juego.nombre).font(.system(size: 17, weight: .heavy, design: .rounded))
                    contenido(colores)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
        }
        .foregroundStyle(colores.texto)
        .tint(Tinta.amber)
        .background(colores.fondo.ignoresSafeArea())
        .preferredColorScheme(TemaApp(rawValue: tema)?.esquema)
        .onAppear(perform: cargar)
        .onChange(of: usuario) { _, _ in cargar() }
    }

    @ViewBuilder
    private func contenido(_ colores: ColoresUI) -> some View {
        if !CuentaLogros.abierta {
            Text(T("¡Inicia sesión con RetroAchievements para ver los logros que puedes desbloquear mientras juegas este juego!"))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
            EntrarLogros(colores: colores)
        } else if let lista {
            ListaLogros(lista: lista, duro: CuentaLogros.duro, colores: colores)
        } else if fallo {
            Text(T("No se han podido cargar los logros. Mira si tienes internet y prueba otra vez."))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
            BotonAjuste("Probar otra vez", "arrow.clockwise", accion: cargar)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
        }
    }

    private func cargar() {
        guard !cargando, lista == nil, let usuario = CuentaLogros.usuario, let llave = CuentaLogros.llave else { return }
        cargando = true
        fallo = false
        EmuLogros.consultar(juego: juego.url.path, usuario: usuario, llave: llave, duro: CuentaLogros.duro) { nueva in
            cargando = false
            lista = nueva
            fallo = nueva == nil
        }
    }
}
