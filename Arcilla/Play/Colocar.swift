import SwiftUI
import UIKit

// MARK: - Lo que se mueve a mano

/// Botones que la carcasa no trae dibujados y pone la app.
enum ExtraCarcasa: String, CaseIterable {
    case ZL, ZR, CSTICK
    /// L y R de la GBA en vertical (la carcasa es la de Game Boy, que no los tiene)
    case gatilloL, gatilloR

    var nombre: String {
        switch self {
        case .ZL, .ZR: rawValue
        case .CSTICK: "C-Stick"
        case .gatilloL: "L"
        case .gatilloR: "R"
        }
    }
}

/// Los botones pequeños que pone siempre la app. Cada uno se mueve y se agranda por su cuenta (SPEED, SWAP y MENU en Android).
enum BotonPequeno: String, CaseIterable {
    case velocidad, cambiar, sonido, menu

    var nombre: String {
        switch self {
        case .velocidad: T("Acelerar")
        case .cambiar: T("Cambiar pantallas")
        case .sonido: T("Silenciar")
        case .menu: T("Menú")
        }
    }

    /// Con una sola pantalla no hay nada que cambiar
    static func de(_ consola: Consola) -> [BotonPequeno] { consola.unica ? [.velocidad, .sonido, .menu] : allCases }

    /// Dónde va cada uno sin moverlo: en una fila o, si no caben bien, en dos, en el centro de `zona`.
    static func sitios(_ consola: Consola, en zona: CGRect) -> [BotonPequeno: CGRect] {
        let todos = de(consola)
        let (columnas, lado) = repartir(todos.count, en: zona.size)
        let paso = lado + 8
        let filas = (todos.count + columnas - 1) / columnas
        var sitios: [BotonPequeno: CGRect] = [:]
        for (i, b) in todos.enumerated() {
            let fila = i / columnas
            let enFila = min(columnas, todos.count - fila * columnas)
            sitios[b] = CGRect(x: zona.midX - (paso * CGFloat(enFila) - 8) / 2 + paso * CGFloat(i % columnas),
                               y: zona.midY - (paso * CGFloat(filas) - 8) / 2 + paso * CGFloat(fila), width: lado, height: lado)
        }
        return sitios
    }

    /// Cuántos van en cada fila y su tamaño (SmallButtons en Android). Otra fila solo compensa si quedan bastante más grandes.
    private static func repartir(_ cuantos: Int, en sitio: CGSize) -> (columnas: Int, lado: CGFloat) {
        func lado(_ columnas: Int) -> CGFloat {
            let filas = CGFloat((cuantos + columnas - 1) / columnas)
            let c = CGFloat(columnas)
            return min(36, (sitio.width - 8 * (c - 1)) / c, (sitio.height - 8 * (filas - 1)) / filas)
        }
        var mejor = cuantos
        for columnas in (1..<cuantos).reversed() where lado(columnas) > lado(mejor) * 1.12 { mejor = columnas }
        return (mejor, max(24, lado(mejor)))
    }
}

/// Las claves con las que se guarda lo movido y agrandado, dentro de «mandosV» y «mandosH».
/// Con y sin carcasa se guarda aparte, y en las consolas de dos pantallas además por cada modo.
enum ClaveAjuste {
    static func pieza(_ p: PiezaMando, _ consola: Consola, _ modo: ModoPantallas) -> String {
        conModo(consola == .tres ? p.rawValue : "\(consola.rawValue).\(p.rawValue)", consola, modo)
    }

    static func tecla(_ t: TeclaCarcasa, _ consola: Consola, _ modo: ModoPantallas) -> String {
        conModo("\(consola.rawValue).c.\(t.rawValue)", consola, modo)
    }

    static func extra(_ e: ExtraCarcasa, _ consola: Consola, _ modo: ModoPantallas) -> String {
        conModo("\(consola.rawValue).c.\(e.rawValue)", consola, modo)
    }

    static func pantalla(_ indice: Int, _ consola: Consola, _ modo: ModoPantallas, conCarcasa: Bool) -> String {
        "\(consola.rawValue).p.\(conCarcasa ? "c" : "s").\(consola.unica ? "una" : modo.rawValue).\(indice)"
    }

    static func pequeno(_ b: BotonPequeno, _ consola: Consola, _ modo: ModoPantallas, conCarcasa: Bool) -> String {
        conModo("\(consola.rawValue).u.\(conCarcasa ? "c" : "s").\(b.rawValue)", consola, modo)
    }

    /// Antes los botones pequeños se movían todos juntos con una sola clave.
    static func pequenosJuntos(_ consola: Consola, _ modo: ModoPantallas, conCarcasa: Bool) -> String {
        conModo("\(consola.rawValue).u.\(conCarcasa ? "c" : "s")", consola, modo)
    }

    /// Lo que se movió con todos juntos pasa a cada uno, para que sigan donde se dejaron. `zona` es la suya sin mover.
    static func separarPequenos(_ ajustes: [String: AjusteMando], consola: Consola, modo: ModoPantallas, conCarcasa: Bool,
                                zona: CGRect, vista: CGSize) -> [String: AjusteMando] {
        let junta = pequenosJuntos(consola, modo, conCarcasa: conCarcasa)
        guard let grupo = ajustes[junta] else { return ajustes }
        var nuevos = ajustes
        nuevos[junta] = nil
        let movida = grupo.aplicar(zona, unidad: vista, limites: CGRect(origin: .zero, size: vista))
        let ahora = BotonPequeno.sitios(consola, en: movida)
        for (b, r0) in BotonPequeno.sitios(consola, en: zona) {
            let clave = pequeno(b, consola, modo, conCarcasa: conCarcasa)
            guard nuevos[clave] == nil, let r = ahora[b] else { continue }
            nuevos[clave] = AjusteMando(dx: Double((r.midX - r0.midX) / vista.width), dy: Double((r.midY - r0.midY) / vista.height),
                                        escala: Double(r.width / r0.width))
        }
        return nuevos
    }

    static func esDe(_ consola: Consola, _ clave: String) -> Bool {
        // Las piezas de la 3DS no llevan delante el nombre de la consola
        let pieza = clave.split(separator: separador).first.map(String.init) ?? clave
        return clave.hasPrefix("\(consola.rawValue).") || (consola == .tres && PiezaMando(rawValue: pieza) != nil)
    }

    private static let separador: Character = "@"

    private static func conModo(_ clave: String, _ consola: Consola, _ modo: ModoPantallas) -> String {
        consola.unica ? clave : "\(clave)\(separador)\(modo.rawValue)"
    }

    /// Antes los botones se guardaban sin el modo y valían para todos. Lo que había pasa a ser el punto de partida de cada modo.
    static func porModos(_ ajustes: [String: AjusteMando]) -> [String: AjusteMando] {
        var nuevos = ajustes
        for (clave, ajuste) in ajustes where !clave.contains(separador) {
            // Las pantallas ya iban por modos
            guard let consola = Consola.allCases.first(where: { !$0.unica && esDe($0, clave) }),
                  !clave.hasPrefix("\(consola.rawValue).p.") else { continue }
            nuevos[clave] = nil
            for modo in ModoPantallas.allCases {
                let suya = conModo(clave, consola, modo)
                if ajustes[suya] == nil { nuevos[suya] = ajuste }
            }
        }
        return nuevos
    }
}

extension AjusteMando {
    static let escalas: ClosedRange<Double> = 0.4...2.5

    /// El rectángulo movido (en fracción de `unidad`) y agrandado. El centro no se sale de `limites`.
    func aplicar(_ r: CGRect, unidad: CGSize, limites: CGRect) -> CGRect {
        let x = min(max(r.midX + dx * unidad.width, limites.minX), limites.maxX)
        let y = min(max(r.midY + dy * unidad.height, limites.minY), limites.maxY)
        let w = r.width * escala
        let h = r.height * escala
        return CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
    }
}

extension Escena {
    /// Pone encima de lo de siempre lo que la persona ha movido y agrandado.
    mutating func ajustar(_ ajustes: [String: AjusteMando], consola: Consola, modo: ModoPantallas, vista: CGSize) {
        let con = carcasa != nil
        let todo = CGRect(origin: .zero, size: vista)
        func movido(_ clave: String, _ r: CGRect) -> CGRect? {
            guard let a = ajustes[clave], a != AjusteMando() else { return nil }
            return a.aplicar(r, unidad: vista, limites: todo)
        }
        if let plan = carcasa { extras = MandosCarcasa.extras(plan.teclas, consola: consola) }

        let antes = colocacion.trozos.map(\.destino)
        let tactil = colocacion.tactil
        for i in colocacion.trozos.indices {
            guard let r = movido(ClaveAjuste.pantalla(i, consola, modo, conCarcasa: con), antes[i]) else { continue }
            colocacion.trozos[i].destino = r
            if tactil == antes[i] { colocacion.tactil = r }
        }
        pequenos = BotonPequeno.sitios(consola, en: utiles)
        for (b, r0) in pequenos {
            if let r = movido(ClaveAjuste.pequeno(b, consola, modo, conCarcasa: con), r0) { pequenos[b] = r }
        }

        guard var plan = carcasa else { return }
        for (t, s) in plan.teclas {
            guard let r = movido(ClaveAjuste.tecla(t, consola, modo), s.rect) else { continue }
            let k = r.width / s.rect.width
            let lienzo = plan.lienzos[t] ?? plan.imagen
            // El dibujo entero, llevado a donde el botón queda en su sitio nuevo
            plan.lienzos[t] = CGRect(x: r.midX + (lienzo.minX - s.x) * k, y: r.midY + (lienzo.minY - s.y) * k,
                                     width: lienzo.width * k, height: lienzo.height * k)
            plan.teclas[t] = SitioTecla(x: r.midX, y: r.midY, rx: s.rx * k, ry: s.ry * k)
            plan.movida = true
        }
        for (e, r0) in extras {
            if let r = movido(ClaveAjuste.extra(e, consola, modo), r0) { extras[e] = r }
        }
        if colocacion.trozos.map(\.destino) != antes {
            plan.movida = true
            plan.pantallasDelDibujo = antes
            plan.cristales = colocacion.trozos.map(\.destino)
            plan.vidrios = plan.cristales.map { $0.insetBy(dx: -5, dy: -5) }
        }
        plan.colocacion = colocacion
        carcasa = plan
    }
}

/// Algo que se puede arrastrar y agrandar en la pantalla de colocar.
struct PiezaMovible: Identifiable {
    let id: String
    let nombre: String
    /// Donde va sin tocar nada
    let base: CGRect
    /// Donde está ahora
    let marco: CGRect
    /// El movimiento se guarda en fracción de este tamaño
    let unidad: CGSize
    /// Si son varias que van juntas (X, Y, A y B): lo que se guarda es lo de cada una. En `id` no se guarda nada
    var miembros: [PiezaMovible] = []
    /// Las pantallas del juego llevan un dibujo de muestra: 0 la de arriba, 1 la táctil
    var pantalla: Int?
    /// La pinta la app (no viene en el dibujo): se puede cambiar su color y su forma, y quitarla
    var conAspecto = false
    /// Sin el menú no se podría salir del juego
    var seOculta = false
}

// MARK: - La pantalla de colocar

/// Encima de la consola en pausa: un marco en cada botón y en cada pantalla para moverlos y cambiarles el tamaño.
struct Colocador: View {
    let piezas: [PiezaMovible]
    let vista: CGSize
    let margenes: EdgeInsets
    let ajustes: [String: AjusteMando]
    /// Mientras se arrastra: se ve pero todavía no se guarda
    let alMover: ([String: AjusteMando]) -> Void
    let alGuardar: ([String: AjusteMando]) -> Void
    let alAcabar: () -> Void

    @Environment(\.aspectoConsola) private var vestido
    @State private var elegida: String?
    /// Cómo estaba todo al poner el dedo
    @State private var inicio: [String: AjusteMando]?
    @State private var traslado = CGSize.zero
    @State private var pellizco: CGFloat = 1
    @State private var barraAbajo = false
    @State private var preguntando = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Lo de detrás no se toca mientras se coloca
            Color.black.opacity(0.12)
                .frame(width: vista.width, height: vista.height)
                .contentShape(Rectangle())
                .onTapGesture { elegida = nil }
            ForEach(piezas) { p in asa(p) }
            barra
        }
        .frame(width: vista.width, height: vista.height, alignment: .topLeading)
        .preguntaRestablecer($preguntando, tumbado: vista.width > vista.height) { volverAlSitio() }
    }

    private func asa(_ p: PiezaMovible) -> some View {
        let activa = elegida == p.id
        return RoundedRectangle(cornerRadius: p.pantalla == nil ? 12 : 4)
            .fill(Tinta.amber.opacity(activa ? 0.25 : 0.08))
            .background { if let i = p.pantalla { MuestraPantalla(tactil: i == 1) } }
            .overlay(RoundedRectangle(cornerRadius: p.pantalla == nil ? 12 : 4)
                .stroke(Tinta.amber, style: StrokeStyle(lineWidth: activa ? 3 : 1.5, dash: [6, 4])))
            .frame(width: p.marco.width, height: p.marco.height)
            .contentShape(Rectangle())
            // En coordenadas de la ventana: la pieza se mueve con el dedo y las suyas cambian
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { v in
                        empezar(p)
                        traslado = v.translation
                        alMover(conCambio(p))
                    }
                    .onEnded { _ in soltar(p) }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { v in
                        empezar(p)
                        pellizco = v.magnification
                        alMover(conCambio(p))
                    }
                    .onEnded { _ in
                        inicio = cambiar(p, desde: inicio ?? ajustes, mover: .zero, por: Double(pellizco))
                        pellizco = 1
                    }
            )
            .offset(x: p.marco.minX, y: p.marco.minY)
    }

    private func escalaDentro(_ e: Double) -> Double {
        min(max(e, AjusteMando.escalas.lowerBound), AjusteMando.escalas.upperBound)
    }

    private func empezar(_ p: PiezaMovible) {
        guard inicio == nil || elegida != p.id else { return }
        Vibracion.toque()
        elegida = p.id
        inicio = ajustes
        traslado = .zero
        pellizco = 1
    }

    private func conCambio(_ p: PiezaMovible) -> [String: AjusteMando] {
        cambiar(p, desde: inicio ?? ajustes, mover: traslado, por: Double(pellizco))
    }

    /// Mueve y agranda una pieza. Las que van juntas se mueven lo mismo y crecen desde el centro de todas, para que no pierdan su forma.
    private func cambiar(_ p: PiezaMovible, desde antes: [String: AjusteMando], mover: CGSize, por cuanto: Double) -> [String: AjusteMando] {
        let piezas = p.miembros.isEmpty ? [p] : p.miembros
        let suyos = piezas.map { antes[$0.id] ?? AjusteMando() }
        guard let primero = suyos.first else { return antes }
        let k = escalaDentro(primero.escala * cuanto) / primero.escala
        let todo = CGRect(origin: .zero, size: vista)
        let sitios = zip(piezas, suyos).map { $1.aplicar($0.base, unidad: $0.unidad, limites: todo) }
        let union = sitios.dropFirst().reduce(sitios[0]) { $0.union($1) }
        let centros = sitios.map { CGPoint(x: union.midX + ($0.midX - union.midX) * k, y: union.midY + ($0.midY - union.midY) * k) }
        // Los centros se quedan siempre dentro de la pantalla
        func dentro(_ v: CGFloat, _ c: [CGFloat], _ tope: CGFloat) -> CGFloat {
            let minimo = -(c.min() ?? 0)
            let maximo = tope - (c.max() ?? 0)
            return minimo <= maximo ? min(max(v, minimo), maximo) : (minimo + maximo) / 2
        }
        let dx = dentro(mover.width, centros.map(\.x), vista.width)
        let dy = dentro(mover.height, centros.map(\.y), vista.height)
        var todos = antes
        for (i, pieza) in piezas.enumerated() {
            var a = suyos[i]
            a.dx = Double((centros[i].x + dx - pieza.base.midX) / max(pieza.unidad.width, 1))
            a.dy = Double((centros[i].y + dy - pieza.base.midY) / max(pieza.unidad.height, 1))
            a.escala = suyos[i].escala * k
            todos[pieza.id] = a
        }
        return todos
    }

    private func soltar(_ p: PiezaMovible) {
        // Un toque sin mover solo elige la pieza
        if traslado != .zero || pellizco != 1 || inicio != ajustes { alGuardar(conCambio(p)) }
        inicio = nil
        traslado = .zero
        pellizco = 1
    }

    private func agrandar(_ cuanto: Double) {
        guard let pieza = piezas.first(where: { $0.id == elegida }) else { return }
        let escala = (ajustes[pieza.miembros.first?.id ?? pieza.id] ?? AjusteMando()).escala
        alGuardar(cambiar(pieza, desde: ajustes, mover: .zero, por: (escala + cuanto) / escala))
    }

    private func volverAlSitio() {
        var todos = ajustes
        for p in piezas where elegida == nil || p.id == elegida {
            // Con una elegida vuelve a estar como al principio; con todas, los colores y las formas se quedan
            for id in [p.id] + p.miembros.map(\.id) { todos[id] = elegida == nil ? todos[id]?.enSuSitio : nil }
        }
        alGuardar(todos)
    }

    private func cambiarAspecto(_ p: PiezaMovible, _ cambio: (inout AjusteMando) -> Void) {
        var todos = ajustes
        var a = todos[p.id] ?? AjusteMando()
        cambio(&a)
        todos[p.id] = a
        alGuardar(todos)
    }

    /// El color, la forma y si se ve el botón elegido (KeyOptions en Android).
    private func aspecto(_ p: PiezaMovible) -> some View {
        let a = ajustes[p.id] ?? AjusteMando()
        return HStack(spacing: 10) {
            ColorPicker(T("Color"), selection: Binding(get: { Color(hex: a.color ?? (vestido?.color ?? AspectoMandos.color).base) },
                                                      set: { nuevo in cambiarAspecto(p) { $0.color = nuevo.hex } }), supportsOpacity: false)
                .labelsHidden()
                .accessibilityLabel(T("Color"))
            Menu {
                ForEach(EstiloArte.allCases) { e in
                    Button(e.nombre) { cambiarAspecto(p) { $0.estilo = e.rawValue } }
                }
            } label: {
                HStack(spacing: 6) {
                    Text((a.aspecto.estilo ?? vestido?.estilo ?? AspectoMandos.estilo).nombre).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.up.chevron.down")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x2E2747)))
            }
            .accessibilityLabel(T("Forma"))
            if p.seOculta {
                Button {
                    Vibracion.toque()
                    cambiarAspecto(p) { $0.oculto = a.estaOculto ? nil : true }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: a.estaOculto ? "eye" : "eye.slash")
                        Text(T(a.estaOculto ? "Mostrar" : "Ocultar")).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x2E2747)))
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 14, weight: .heavy, design: .rounded))
    }

    /// Qué hacer, − y +, volver al sitio y listo. Se puede pasar abajo si tapa algo.
    private var barra: some View {
        VStack(spacing: 8) {
            Text(piezas.first { $0.id == elegida }?.nombre ?? T("Arrastra un botón o una pantalla. Pellizca o usa − + para el tamaño."))
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                boton("minus") { agrandar(-0.1) }.opacity(elegida == nil ? 0.4 : 1)
                boton("plus") { agrandar(0.1) }.opacity(elegida == nil ? 0.4 : 1)
                boton("arrow.counterclockwise") {
                    // Una sola pieza se vuelve a mover enseguida; para todas se pregunta
                    if elegida == nil { preguntando = true } else { volverAlSitio() }
                }
                boton(barraAbajo ? "chevron.up" : "chevron.down") { barraAbajo.toggle() }
                Button {
                    Vibracion.toque()
                    alAcabar()
                } label: {
                    Text("Listo")
                        .foregroundStyle(Tinta.ink)
                        .padding(.horizontal, 16)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Tinta.amber))
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            if let p = piezas.first(where: { $0.id == elegida }), p.conAspecto { aspecto(p) }
        }
        .foregroundStyle(Tinta.cream)
        .padding(12)
        .frame(maxWidth: 340)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0x1F1933).opacity(0.95)))
        .padding(.top, margenes.top + 8)
        .padding(.bottom, margenes.bottom + 8)
        .frame(width: vista.width, height: vista.height, alignment: barraAbajo ? .bottom : .top)
    }

    private func boton(_ icono: String, _ accion: @escaping () -> Void) -> some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            Image(systemName: icono)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x2E2747)))
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Antes de devolver a su sitio todo lo movido en el modo que se está viendo.
    func preguntaRestablecer(_ abierta: Binding<Bool>, tumbado: Bool, _ accion: @escaping () -> Void) -> some View {
        alert(T("¿Restablecer posiciones y tamaños?"), isPresented: abierta) {
            Button(T("Cancelar"), role: .cancel) {}
            Button(T("Restablecer"), role: .destructive, action: accion)
        } message: {
            Text(T(tumbado
                ? "Las pantallas y los botones de esta consola vuelven a su sitio, solo tal como la ves ahora, en horizontal. La carcasa, los colores, los demás modos y las otras consolas se quedan como están."
                : "Las pantallas y los botones de esta consola vuelven a su sitio, solo tal como la ves ahora, en vertical. La carcasa, los colores, los demás modos y las otras consolas se quedan como están."))
        }
    }
}

/// Un paisaje (pantalla de arriba) o un mapa (la táctil), para ver las pantallas sin juego.
struct MuestraPantalla: View {
    let tactil: Bool

    var body: some View {
        Canvas { ctx, t in
            let todo = Path(CGRect(origin: .zero, size: t))
            if tactil {
                ctx.fill(todo, with: .color(Color(hex: 0xF3E3B8)))
                ctx.fill(Path(CGRect(x: 0, y: t.height * 0.58, width: t.width, height: t.height * 0.13)), with: .color(Color(hex: 0x8CCFD0)))
                ctx.fill(Path(CGRect(x: t.width * 0.46, y: 0, width: t.width * 0.08, height: t.height)), with: .color(Color(hex: 0xE98A6B)))
            } else {
                ctx.fill(todo, with: .color(Color(hex: 0x9FE0EC)))
                ctx.fill(Path(ellipseIn: CGRect(x: t.width * 0.72, y: t.height * 0.14, width: t.height * 0.2, height: t.height * 0.2)),
                         with: .color(Color(hex: 0xFFF3C4)))
                var c = ctx
                c.clip(to: todo)
                c.fill(Path(ellipseIn: CGRect(x: -t.width * 0.2, y: t.height * 0.62, width: t.width * 0.9, height: t.height)),
                       with: .color(Color(hex: 0x7CC576)))
                c.fill(Path(ellipseIn: CGRect(x: t.width * 0.35, y: t.height * 0.7, width: t.width * 0.95, height: t.height)),
                       with: .color(Color(hex: 0x5DAE63)))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Giro de la pantalla

/// Automática, siempre en vertical o siempre en horizontal, mientras se juega.
enum GiroPantalla: String, CaseIterable, Identifiable {
    case automatica, vertical, horizontal

    static let clave = "giroPantalla"
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .automatica: T("Automática")
        case .vertical: T("Vertical")
        case .horizontal: T("Horizontal")
        }
    }

    var mascara: UIInterfaceOrientationMask {
        switch self {
        case .automatica: .allButUpsideDown
        case .vertical: .portrait
        case .horizontal: .landscape
        }
    }

    static var elegido: GiroPantalla {
        GiroPantalla(rawValue: UserDefaults.standard.string(forKey: clave) ?? "") ?? .automatica
    }
}

/// Lo que iOS deja girar en cada momento.
final class DelegadoApp: NSObject, UIApplicationDelegate {
    @MainActor static var permitidas: UIInterfaceOrientationMask = .allButUpsideDown

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.permitidas
    }

    /// Cambia lo permitido y gira ya si hace falta.
    @MainActor static func permitir(_ mascara: UIInterfaceOrientationMask) {
        permitidas = mascara
        for case let escena as UIWindowScene in UIApplication.shared.connectedScenes {
            for ventana in escena.windows {
                var control = ventana.rootViewController
                while let actual = control {
                    actual.setNeedsUpdateOfSupportedInterfaceOrientations()
                    control = actual.presentedViewController
                }
            }
            if mascara != .allButUpsideDown {
                escena.requestGeometryUpdate(.iOS(interfaceOrientations: mascara)) { _ in }
            }
        }
    }
}
