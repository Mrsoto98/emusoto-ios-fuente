import SwiftUI

/// Todo lo que se puede pulsar en un mando: sus botones y las cuatro direcciones de la cruceta y de cada palanca.
/// Lo que hay detrás de cada nombre está en `MandoFisico.entradas`.
enum EntradaMando: String, CaseIterable, Codable {
    // Por su sitio, no por la letra que lleven: `sur` es el de abajo
    case sur, este, oeste, norte
    case l1, r1, l2, r2, l3, r3
    case menu, opciones, home, compartir, panelTactil
    case pala1, pala2, pala3, pala4
    case cruzArriba, cruzAbajo, cruzIzquierda, cruzDerecha
    case palancaArriba, palancaAbajo, palancaIzquierda, palancaDerecha
    case derechaArriba, derechaAbajo, derechaIzquierda, derechaDerecha

    /// Con las letras de Xbox. Si hay un mando conectado se usa el nombre que le da iOS.
    var nombre: String {
        switch self {
        case .sur: "A"
        case .este: "B"
        case .oeste: "X"
        case .norte: "Y"
        case .l1: "L1"
        case .r1: "R1"
        case .l2: "L2"
        case .r2: "R2"
        case .l3: "L3"
        case .r3: "R3"
        case .menu: T("Botón de menú")
        case .opciones: T("Botón de opciones")
        case .home: "HOME"
        case .compartir: T("Botón de compartir")
        case .panelTactil: T("Panel táctil")
        case .pala1: String(format: T("Pala %d"), 1)
        case .pala2: String(format: T("Pala %d"), 2)
        case .pala3: String(format: T("Pala %d"), 3)
        case .pala4: String(format: T("Pala %d"), 4)
        case .cruzArriba: T("Cruceta") + " ↑"
        case .cruzAbajo: T("Cruceta") + " ↓"
        case .cruzIzquierda: T("Cruceta") + " ←"
        case .cruzDerecha: T("Cruceta") + " →"
        case .palancaArriba: T("Palanca izquierda") + " ↑"
        case .palancaAbajo: T("Palanca izquierda") + " ↓"
        case .palancaIzquierda: T("Palanca izquierda") + " ←"
        case .palancaDerecha: T("Palanca izquierda") + " →"
        case .derechaArriba: T("Palanca derecha") + " ↑"
        case .derechaAbajo: T("Palanca derecha") + " ↓"
        case .derechaIzquierda: T("Palanca derecha") + " ←"
        case .derechaDerecha: T("Palanca derecha") + " →"
        }
    }

    /// Las direcciones no tienen un nombre claro en iOS
    var esDireccion: Bool {
        switch self {
        case .cruzArriba, .cruzAbajo, .cruzIzquierda, .cruzDerecha, .palancaArriba, .palancaAbajo, .palancaIzquierda, .palancaDerecha,
             .derechaArriba, .derechaAbajo, .derechaIzquierda, .derechaDerecha: true
        default: false
        }
    }
}

/// Lo que puede hacer un botón del mando en la DS, en el orden de Android (InputSetupViewModel).
enum FuncionMando: String, CaseIterable, Identifiable, Codable {
    case a, b, x, y, izquierda, derecha, arriba, abajo, l, r, start, select
    case tapa, pausa, acelerar, micro, silenciar, reiniciar, pantallas, guardar, cargar, rebobinar

    var id: String { rawValue }

    /// El botón de la consola, o nil si es algo de la app
    var boton: EmuBoton? {
        switch self {
        case .a: .a
        case .b: .b
        case .x: .x
        case .y: .y
        case .izquierda: .izquierda
        case .derecha: .derecha
        case .arriba: .arriba
        case .abajo: .abajo
        case .l: .l
        case .r: .r
        case .start: .start
        case .select: .select
        default: nil
        }
    }

    var nombre: String {
        switch self {
        case .a: "A"
        case .b: "B"
        case .x: "X"
        case .y: "Y"
        case .izquierda: T("Izquierda")
        case .derecha: T("Derecha")
        case .arriba: T("Arriba")
        case .abajo: T("Abajo")
        case .l: "L"
        case .r: "R"
        case .start: "START"
        case .select: "SELECT"
        case .tapa: T("Cerrar o abrir la consola")
        case .pausa: T("Abrir el menú")
        case .acelerar: T("Acelerar")
        case .micro: T("Activar o quitar el micrófono")
        case .silenciar: T("Silenciar el juego o devolverle el sonido")
        case .reiniciar: T("Reiniciar")
        case .pantallas: T("Intercambiar pantallas")
        case .guardar: T("Guardado rápido")
        case .cargar: T("Carga rápida")
        case .rebobinar: T("Rebobinar")
        }
    }
}

/// Qué hace cada botón del mando en la DS. Cada función admite dos: el principal y otro.
struct BotonesMandoDS: Equatable {
    static let clave = "mandoDS"
    static let maximo = 2

    private var puestos: [FuncionMando: [EntradaMando]]

    subscript(_ f: FuncionMando) -> [EntradaMando] { puestos[f] ?? [] }

    /// Por posición, como están en la DS. `nintendo`: A y B, y X e Y, al revés.
    static func deSiempre(nintendo: Bool) -> BotonesMandoDS {
        BotonesMandoDS(puestos: [
            .a: [nintendo ? .sur : .este], .b: [nintendo ? .este : .sur],
            .x: [nintendo ? .oeste : .norte], .y: [nintendo ? .norte : .oeste],
            .izquierda: [.cruzIzquierda, .palancaIzquierda], .derecha: [.cruzDerecha, .palancaDerecha],
            .arriba: [.cruzArriba, .palancaArriba], .abajo: [.cruzAbajo, .palancaAbajo],
            .l: [.l1], .r: [.r1], .start: [.menu], .select: [.opciones], .pausa: [.home],
        ])
    }

    /// Los que ha elegido la persona o, si no ha tocado nada, los de siempre.
    static func leer() -> BotonesMandoDS {
        let ajustes = UserDefaults.standard
        if let datos = ajustes.data(forKey: clave), let leidos = try? JSONDecoder().decode([String: [String]].self, from: datos) {
            var puestos: [FuncionMando: [EntradaMando]] = [:]
            for (f, entradas) in leidos {
                if let f = FuncionMando(rawValue: f) { puestos[f] = Array(entradas.compactMap(EntradaMando.init).prefix(maximo)) }
            }
            return BotonesMandoDS(puestos: puestos)
        }
        return deSiempre(nintendo: ajustes.bool(forKey: Preferencias.mandoNintendo))
    }

    func guardar() {
        let datos = Dictionary(uniqueKeysWithValues: puestos.map { ($0.key.rawValue, $0.value.map(\.rawValue)) })
        if let json = try? JSONEncoder().encode(datos) { UserDefaults.standard.set(json, forKey: Self.clave) }
    }

    static func olvidar() { UserDefaults.standard.removeObject(forKey: clave) }

    /// El primero es el principal; el siguiente, el otro. Con los dos puestos cambia el segundo, como en Android.
    mutating func poner(_ e: EntradaMando, en f: FuncionMando) {
        var lista = self[f]
        guard !lista.contains(e) else { return }
        if lista.count == Self.maximo { lista.removeLast() }
        lista.append(e)
        puestos[f] = lista
    }

    mutating func quitar(_ f: FuncionMando) { puestos[f] = [] }

    /// Al revés: qué hace cada botón del mando.
    var porEntrada: [EntradaMando: [FuncionMando]] {
        var salida: [EntradaMando: [FuncionMando]] = [:]
        for f in FuncionMando.allCases {
            for e in self[f] { salida[e, default: []].append(f) }
        }
        return salida
    }
}

/// «Asignar los botones del mando», para la DS (InputSetupActivity en Android).
struct PaginaBotonesMando: View {
    @AppStorage(Preferencias.tema) private var tema = TemaApp.sistema.rawValue
    @Environment(\.colorScheme) private var esquema
    @Environment(\.dismiss) private var cerrar
    @ObservedObject private var mando = MandoFisico.shared
    @State private var botones = BotonesMandoDS.leer()
    /// La función que espera a que se pulse un botón
    @State private var esperando: FuncionMando?

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 0) {
            cabecera(colores)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(T("Elige qué hace cada botón de tu mando en la DS. Toca una línea y pulsa el botón. Caben dos en cada una."))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(colores.tenue)
                        .fixedSize(horizontal: false, vertical: true)
                    if !mando.conectado {
                        Text(T("Todavía no hay ningún mando conectado."))
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .padding(.vertical, 6)
                    }
                    ForEach(FuncionMando.allCases) { f in fila(f, colores) }
                    BotonAjuste("Volver a los de siempre", "arrow.counterclockwise") {
                        esperar(nil)
                        BotonesMandoDS.olvidar()
                        botones = .leer()
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
        }
        .foregroundStyle(colores.texto)
        .background(colores.fondo.ignoresSafeArea())
        .preferredColorScheme(TemaApp(rawValue: tema)?.esquema)
        .onDisappear { esperar(nil) }
        .onChange(of: mando.conectado) { _, si in if !si { esperar(nil) } }
    }

    private func cabecera(_ colores: ColoresUI) -> some View {
        HStack {
            Text(T("Asignar los botones del mando")).font(.system(size: 22, weight: .heavy, design: .rounded))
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
    }

    private func fila(_ f: FuncionMando, _ colores: ColoresUI) -> some View {
        let activa = esperando == f
        let puestos = botones[f]
        let texto = puestos.isEmpty ? T("Sin asignar") : puestos.map { mando.nombre($0) }.joined(separator: " · ")
        return HStack(spacing: 8) {
            Button {
                Vibracion.toque()
                esperar(activa ? nil : f)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.nombre).font(.system(size: 16, weight: .heavy, design: .rounded))
                    Text(activa ? T("Pulsa un botón…") : texto)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(activa ? Tinta.ink : colores.tenue)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!mando.conectado)
            if !puestos.isEmpty {
                Button {
                    Vibracion.toque()
                    esperar(nil)
                    botones.quitar(f)
                    botones.guardar()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .heavy))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(T("Quitar"))
            }
        }
        .foregroundStyle(activa ? Tinta.ink : colores.texto)
        .frame(minHeight: 44)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 18).fill(activa ? Tinta.amber : colores.tarjeta))
        .background(RoundedRectangle(cornerRadius: 18).fill(activa ? Color(hex: 0xB8741A) : colores.borde).offset(y: 3))
    }

    private func esperar(_ f: FuncionMando?) {
        esperando = f
        guard let f else {
            mando.alCapturar = nil
            return
        }
        mando.alCapturar = { entrada in
            botones.poner(entrada, en: f)
            botones.guardar()
            Vibracion.toque()
            esperar(nil)
        }
    }
}
