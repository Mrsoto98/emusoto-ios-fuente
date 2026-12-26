import SwiftUI

/// Un código de trucos. Cada consola tiene los suyos: ver `CodigoTruco`.
struct Truco: Codable, Identifiable, Equatable {
    var id = UUID()
    var nombre: String
    var codigo: String
    var activo = true
}

/// Los trucos de cada juego: Archivos → emusoto → Partidas → Trucos → <tipo de archivo> → <juego>.json
enum Trucos {
    static func archivo(_ juego: Juego) -> URL {
        let todos = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Partidas/Trucos", isDirectory: true)
        let suyo = todos.appendingPathComponent("\(juego.url.pathExtension.lowercased())/\(juego.nombre).json")
        Juegos.traerAntiguo(todos.appendingPathComponent("\(juego.nombre).json"), a: suyo, de: juego)
        return suyo
    }

    static func leer(_ juego: Juego) -> [Truco] {
        guard let datos = try? Data(contentsOf: archivo(juego)) else { return [] }
        return (try? JSONDecoder().decode([Truco].self, from: datos)) ?? []
    }

    static func guardar(_ trucos: [Truco], de juego: Juego) {
        let url = archivo(juego)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let codificador = JSONEncoder()
        codificador.outputFormatting = .prettyPrinted
        if let datos = try? codificador.encode(trucos) { try? datos.write(to: url, options: .atomic) }
    }

    /// Pone en el juego los que están encendidos.
    static func aplicar(_ juego: Juego) {
        let puestos = Preferencias.trucosActivos ? leer(juego).filter(\.activo).map(\.codigo) : []
        EmuCore.shared.ponerTrucos(CodigoTruco.paraMotor(puestos, consola: juego.consola))
    }
}

/// Los códigos como los quieren los motores: sus líneas unidas por «+» (RetroCheats en Android). La gente los pega con nombres,
/// comentarios y los espacios en otros sitios.
enum CodigoTruco {
    static func paraMotor(_ codigos: [String], consola: Consola) -> [String] {
        let limpios = codigos.compactMap { codigo -> String? in
            if let limpio = limpiar(codigo, consola: consola) { return limpio }
            // Los que se guardaron antes de comprobar los códigos van como estaban
            let lineas = lineas(codigo)
            return consola.conGPU || lineas.isEmpty ? nil : lineas.joined(separator: "+")
        }
        // El motor de PSP se lía con varios trucos, pero en el mismo caben todas las líneas que hagan falta
        return consola == .psp && !limpios.isEmpty ? [limpios.joined(separator: "+")] : limpios
    }

    /// - Returns: nil si hay algo que no es un código de esa consola
    static func limpiar(_ codigo: String, consola: Consola) -> String? {
        let todas = lineas(codigo)
        // Los de DS los entiende el motor como vengan
        if consola == .ds { return todas.isEmpty ? nil : todas.joined(separator: "+") }
        let suyas = todas.map(sinComentario).filter { !$0.isEmpty && !esTitulo($0, consola: consola) }
        guard !suyas.isEmpty else { return nil }
        var limpias: [String] = []
        for linea in suyas {
            guard let limpia = limpiarLinea(linea, consola: consola) else { return nil }
            limpias.append(limpia)
        }
        return limpias.joined(separator: "+")
    }

    private static func lineas(_ codigo: String) -> [String] {
        codigo.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func sinComentario(_ linea: String) -> String {
        var resto = linea
        for marca in ["//", "#"] {
            if let sitio = resto.range(of: marca) { resto = String(resto[..<sitio.lowerBound]) }
        }
        return resto.trimmingCharacters(in: .whitespaces)
    }

    /// _S y _G son el juego, y _C el nombre del truco. En 3DS el nombre va entre corchetes
    private static func esTitulo(_ linea: String, consola: Consola) -> Bool {
        let mayusculas = linea.uppercased()
        switch consola {
        case .psp: return ["_S", "_G", "_C"].contains { mayusculas.hasPrefix($0) }
        case .tres: return linea.hasPrefix("[") && linea.hasSuffix("]")
        default: return false
        }
    }

    private static func limpiarLinea(_ linea: String, consola: Consola) -> String? {
        let palabras = linea.split { $0.isWhitespace || $0 == "+" || $0 == ":" }.map(String.init)
        guard !palabras.isEmpty else { return nil }
        switch consola {
        case .gb:
            return palabras.allSatisfy { esGameGenie($0) || esHexadecimal($0, 8) } ? palabras.joined(separator: "+") : nil
        case .gba:
            let cifras = palabras.joined()
            // La segunda mitad tiene 8 cifras, o 4 en los de CodeBreaker
            guard cifras.count == 16 || cifras.count == 12, esHexadecimal(cifras, cifras.count) else { return nil }
            return "\(cifras.prefix(8)) \(cifras.dropFirst(8))"
        case .psp, .tres:
            var numeros: [String] = []
            for palabra in palabras where palabra.uppercased() != "_L" {
                let numero = palabra.lowercased().hasPrefix("0x") ? String(palabra.dropFirst(2)) : palabra
                if numero.count == 16 {
                    numeros.append(String(numero.prefix(8)))
                    numeros.append(String(numero.suffix(8)))
                } else {
                    numeros.append(numero)
                }
            }
            guard !numeros.isEmpty, numeros.count.isMultiple(of: 2), numeros.allSatisfy({ esHexadecimal($0, 8) }) else { return nil }
            let delante = consola == .psp ? "0x" : ""
            let parejas = stride(from: 0, to: numeros.count, by: 2).map { i -> String in
                "\(delante)\(numeros[i]) \(delante)\(numeros[i + 1])"
            }
            return parejas.joined(separator: "+")
        case .ds:
            return linea
        }
    }

    private static func esHexadecimal(_ palabra: String, _ cifras: Int) -> Bool {
        palabra.count == cifras && palabra.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    /// 00A-17B o 00A-17B-C49
    private static func esGameGenie(_ palabra: String) -> Bool {
        let partes = palabra.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        return (2...3).contains(partes.count) && partes.allSatisfy { esHexadecimal($0, 3) }
    }

    /// Qué códigos valen en cada consola, con un ejemplo.
    static func ayuda(_ consola: Consola) -> String {
        switch consola {
        case .ds: "DS: Action Replay (12345678 12345678). Si son varios, uno por línea."
        case .gb: "Game Boy: GameShark (8 caracteres, 01FF56D3) o Game Genie (00A-17B-C49). Si son varios, uno por línea."
        case .gba: "GBA: GameShark, Action Replay o CodeBreaker (82025840 0044). Si son varios, uno por línea."
        case .psp: "PSP: CWCheat (_L 0x20345678 0x0000270F). Si son varios, uno por línea."
        case .tres: "3DS: Gateway o Action Replay (0032C8A0 0000270F). Si son varios, uno por línea."
        }
    }
}

/// «Trucos», en el menú del juego: los que se le han añadido (CheatsPanel en Android).
struct PanelTrucos: View {
    let juego: Juego
    let alVolver: () -> Void
    @AppStorage(Preferencias.trucos) private var activos = true
    @ObservedObject private var teclado = Teclado.comun
    @Environment(\.verticalSizeClass) private var altura
    @FocusState private var campo: Campo?
    @State private var trucos: [Truco] = []
    @State private var nombre = ""
    @State private var codigo = ""
    @State private var escribiendo = false
    /// El que se está cambiando, o nil si es nuevo
    @State private var cambiando: UUID?
    @State private var codigoMal = false
    /// Los de la base de datos importada, si trae este juego
    @State private var carpetas: [BaseTrucos.Carpeta] = []
    @State private var viendoBase = false

    private enum Campo: Hashable { case nombre, codigo }

    /// Escribiendo con el móvil tumbado
    private var estrecho: Bool { escribiendo && teclado.alto > 0 && altura == .compact }

    /// Sin nada que deslizar, la ventana mide lo que ocupa
    private var alto: CGFloat? { !activos || trucos.isEmpty && !escribiendo && !viendoBase ? nil : 540 }

    var body: some View {
        PanelJuego(titulo: "Trucos", alto: alto, estrecha: estrecho, alVolver: volver) { colores in
            if !activos {
                PanelVacio(postura: .doubt, texto: "Vidas infinitas, más dinero… Activa los trucos para añadirlos a este juego.", colores: colores) {
                    BotonAmbar(texto: "Activar") {
                        activos = true
                        Trucos.aplicar(juego)
                    }
                }
            } else if escribiendo {
                formulario(colores)
            } else if viendoBase {
                base(colores)
            } else if trucos.isEmpty {
                PanelVacio(postura: .point, texto: "Este juego aún no tiene trucos. Busca sus códigos en Internet y pégalos aquí.", colores: colores) {
                    VStack(spacing: 10) { botones(colores) }
                }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($trucos) { $t in fila($t, colores) }
                        nota("Si el juego hace cosas raras, quita el último. Guarda la partida antes de probar uno nuevo.", colores)
                    }
                }
                botones(colores)
            }
        }
        .padding(.bottom, teclado.alto)
        .onAppear { trucos = Trucos.leer(juego) }
        .task {
            let juego = juego
            carpetas = await Task.detached(priority: .userInitiated) { BaseTrucos.trucos(de: juego) }.value
        }
        .onChange(of: trucos) { _, nuevos in
            Trucos.guardar(nuevos, de: juego)
            Trucos.aplicar(juego)
        }
    }

    private func volver() {
        if escribiendo {
            cancelar()
        } else if viendoBase {
            viendoBase = false
        } else {
            alVolver()
        }
    }

    @ViewBuilder
    private func botones(_ colores: ColoresUI) -> some View {
        if !carpetas.isEmpty {
            BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: { viendoBase = true }) {
                Label(T("Elegir de los importados"), systemImage: "books.vertical.fill")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(colores.texto)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.vertical, 13)
                    .padding(.horizontal, 8)
            }
        }
        BotonAmbar(texto: "Añadir truco", icono: "plus") { escribir(nil) }
    }

    private func nota(_ texto: String, _ colores: ColoresUI) -> some View {
        Text(T(texto))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Los importados

    /// Por carpetas: al tocar uno se añade o se quita.
    private func base(_ colores: ColoresUI) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(carpetas) { c in
                    Text(c.nombre)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(colores.tenue)
                        .padding(.top, 6)
                    ForEach(c.trucos) { e in entrada(e, colores) }
                }
            }
        }
    }

    private func entrada(_ e: BaseTrucos.Entrada, _ colores: ColoresUI) -> some View {
        let puesto = trucos.contains { $0.codigo == e.codigo }
        return Button {
            Vibracion.toque()
            if puesto {
                trucos.removeAll { $0.codigo == e.codigo }
            } else {
                trucos.append(Truco(nombre: e.nombre, codigo: e.codigo))
            }
        } label: {
            HStack(spacing: 10) {
                MarcaTruco(puesta: puesto, colores: colores)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.nombre).font(.system(size: 15, weight: .heavy, design: .rounded))
                    if let nota = e.nota {
                        Text(nota).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(colores.tenue)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(12)
            .tarjetaArcilla(colores)
        }
        .buttonStyle(.plain)
    }

    // MARK: Los del juego

    private func fila(_ t: Binding<Truco>, _ colores: ColoresUI) -> some View {
        let truco = t.wrappedValue
        return HStack(spacing: 10) {
            Button {
                Vibracion.toque()
                t.wrappedValue.activo.toggle()
            } label: {
                HStack(spacing: 10) {
                    MarcaTruco(puesta: truco.activo, colores: colores)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(truco.nombre)
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(truco.codigo.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(colores.tenue)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(truco.activo ? .isSelected : [])
            pequeno("pencil", "Editar", colores) { escribir(truco) }
            pequeno("trash", "Borrar", colores) { trucos.removeAll { $0.id == truco.id } }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .tarjetaArcilla(colores)
    }

    private func pequeno(_ icono: String, _ nombre: String, _ colores: ColoresUI, accion: @escaping () -> Void) -> some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            Image(systemName: icono)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(colores.tenue)
                .frame(width: 34, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(T(nombre))
    }

    // MARK: Escribir uno

    private func escribir(_ truco: Truco?) {
        cambiando = truco?.id
        nombre = truco?.nombre ?? ""
        codigo = truco?.codigo ?? ""
        codigoMal = false
        escribiendo = true
    }

    private func guardar() {
        let limpio = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CodigoTruco.limpiar(limpio, consola: juego.consola) != nil else {
            codigoMal = true
            return
        }
        let escrito = nombre.trimmingCharacters(in: .whitespaces)
        if let i = trucos.firstIndex(where: { $0.id == cambiando }) {
            if !escrito.isEmpty { trucos[i].nombre = escrito }
            trucos[i].codigo = limpio
        } else {
            let suyo = escrito.isEmpty ? String(format: T("Truco %d"), trucos.count + 1) : escrito
            trucos.append(Truco(nombre: suyo, codigo: limpio))
        }
        Teclado.cerrar()
        escribiendo = false
    }

    private func formulario(_ colores: ColoresUI) -> some View {
        // Con el teclado y el móvil tumbado, los botones van al lado. Es la misma vista: si fuera otra, el teclado se cerraría
        let caja: AnyLayout = estrecho ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
        return caja {
            ScrollViewReader { lista in
                ScrollView { campos(colores) }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: campo) { _, nuevo in ensenar(nuevo, lista) }
                    .onChange(of: teclado.alto) { _, _ in ensenar(campo, lista) }
                    .onChange(of: codigoMal) { _, mal in if mal { withAnimation { lista.scrollTo("fallo", anchor: .bottom) } } }
            }
            HStack(spacing: 10) {
                if estrecho {
                    BotonCuadrado(icono: "keyboard.chevron.compact.down", nombre: "Cerrar el teclado", colores: colores) { Teclado.cerrar() }
                } else {
                    BotonArcilla(cara: colores.tarjeta, canto: colores.borde, accion: cancelar) {
                        Text(T("Cancelar"))
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(colores.texto)
                            .padding(.vertical, 13)
                    }
                }
                BotonAmbar(texto: "Guardar", accion: guardar)
            }
            .frame(maxWidth: estrecho ? 190 : .infinity)
        }
    }

    /// Lleva a la vista lo que se está escribiendo.
    private func ensenar(_ campo: Campo?, _ lista: ScrollViewProxy) {
        guard let campo else { return }
        withAnimation { lista.scrollTo(campo, anchor: .center) }
    }

    private func cancelar() {
        Teclado.cerrar()
        escribiendo = false
    }

    private func campos(_ colores: ColoresUI) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            rotulo("Nombre", colores)
            TextField(T("Vidas infinitas"), text: $nombre)
                .textFieldStyle(.plain)
                .focused($campo, equals: .nombre)
                .submitLabel(.next)
                .onSubmit { campo = .codigo }
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(colores.tarjeta))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(colores.borde, lineWidth: 2))
                .id(Campo.nombre)
            rotulo("Código", colores).padding(.top, 4)
            TextEditor(text: $codigo)
                .focused($campo, equals: .codigo)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                .scrollContentBackground(.hidden)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .frame(height: 110)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 14).fill(colores.tarjeta))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(codigoMal ? Color(hex: 0xE0504C) : colores.borde, lineWidth: 2))
                .onChange(of: codigo) { _, _ in codigoMal = false }
                .id(Campo.codigo)
            if codigoMal {
                Text(T("Este código no vale para esta consola. Mira que no le falte nada."))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: 0xE0504C))
                    .fixedSize(horizontal: false, vertical: true)
                    .id("fallo")
            }
            nota(CodigoTruco.ayuda(juego.consola), colores)
        }
        .padding(2)
    }

    private func rotulo(_ texto: String, _ colores: ColoresUI) -> some View {
        Text(T(texto))
            .font(.system(size: 14, weight: .heavy, design: .rounded))
            .foregroundStyle(colores.tenue)
    }
}

/// La marca de encendido, como la de Android.
private struct MarcaTruco: View {
    let puesta: Bool
    let colores: ColoresUI

    var body: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(puesta ? Tinta.amber : colores.borde.opacity(0.45))
            .frame(width: 28, height: 28)
            .overlay {
                if puesta {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .black)).foregroundStyle(Tinta.ink)
                }
            }
    }
}
