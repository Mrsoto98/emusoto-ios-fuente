import SwiftUI

/// Cuánto tapa el teclado. La pantalla del juego no se mueve con él, así que las ventanas con algo que escribir se apartan solas.
final class Teclado: ObservableObject {
    static let comun = Teclado()

    @Published private(set) var alto: CGFloat = 0

    private init() {
        let avisos = NotificationCenter.default
        // Vive lo que la app: no hace falta quitar los avisos
        _ = avisos.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] aviso in
            guard let marco = aviso.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            MainActor.assumeIsolated { self?.poner(max(0, UIScreen.main.bounds.height - marco.minY)) }
        }
        _ = avisos.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            self?.poner(0)
        }
    }

    private func poner(_ nuevo: CGFloat) {
        guard nuevo != alto else { return }
        withAnimation(.easeOut(duration: 0.25)) { alto = nuevo }
    }

    @MainActor static func cerrar() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Ventana de arcilla de lo que se abre desde el menú de pausa: título, botón de cerrar y lo suyo debajo.
struct PanelJuego<Contenido: View>: View {
    let titulo: String
    /// Lo más alta que puede ser. Sin él, lo que ocupe
    var alto: CGFloat?
    /// Sin título y más ancha: con el móvil tumbado, el teclado casi no deja sitio
    var estrecha = false
    let alVolver: () -> Void
    @ViewBuilder let contenido: (ColoresUI) -> Contenido
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        let colores = ColoresUI(esquema)
        let estilo = vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay
        return VStack(spacing: 12) {
            if !estrecha {
                HStack {
                    Text(T(titulo)).font(.system(size: 20, weight: .heavy, design: .rounded))
                    Spacer()
                    BotonCuadrado(icono: "xmark", nombre: "Cerrar", colores: colores, accion: alVolver)
                }
            }
            contenido(colores)
        }
        .foregroundStyle(colores.texto)
        .tint(Tinta.amber)
        .frame(maxWidth: estrecha ? 640 : 400, maxHeight: alto)
        .ventanaArcilla(estilo, esquema)
        // Un toque en la ventana no cierra el menú, pero sí el teclado
        .contentShape(Rectangle())
        .onTapGesture { Teclado.cerrar() }
    }
}

struct BotonCuadrado: View {
    let icono: String
    let nombre: String
    let colores: ColoresUI
    var lado: CGFloat = 44
    let accion: () -> Void

    var body: some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            Image(systemName: icono)
                .font(.system(size: lado * 0.36, weight: .heavy))
                .frame(width: lado, height: lado)
                .background(RoundedRectangle(cornerRadius: 14).fill(colores.tarjeta))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(T(nombre))
    }
}

/// Botón ámbar de arcilla con texto, del ancho que haya.
struct BotonAmbar: View {
    let texto: String
    var icono: String?
    let accion: () -> Void

    var body: some View {
        BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB8741A), accion: accion) {
            HStack(spacing: 8) {
                if let icono { Image(systemName: icono) }
                Text(T(texto)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.system(size: 16, weight: .heavy, design: .rounded))
            .foregroundStyle(Tinta.ink)
            .padding(.vertical, 13)
            .padding(.horizontal, 8)
        }
    }
}

/// Cuando un panel aún no tiene nada que enseñar.
struct PanelVacio<Boton: View>: View {
    let postura: PosturaMascota
    let texto: String
    let colores: ColoresUI
    @ViewBuilder let boton: () -> Boton

    var body: some View {
        VStack(spacing: 12) {
            Mascota(postura: postura).frame(width: 110, height: 96)
            Text(T(texto))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            boton()
        }
        .padding(.vertical, 4)
    }
}

/// Fondo de una fila o una tarjeta de arcilla que se puede tocar.
extension View {
    func tarjetaArcilla(_ colores: ColoresUI, radio: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: radio).fill(colores.tarjeta))
            .background(RoundedRectangle(cornerRadius: radio).fill(colores.borde).offset(y: 4))
            .padding(.bottom, 4)
            .contentShape(Rectangle())
    }
}

/// Elegir uno entre pocos, con fichas de arcilla (como el filtro de la imagen).
struct SelectorFichas<Valor: Hashable>: View {
    @Binding var valor: Valor
    let opciones: [(valor: Valor, nombre: String)]
    var columnas = 2
    let colores: ColoresUI

    var body: some View {
        let rejilla = Array(repeating: GridItem(.flexible(), spacing: 8), count: columnas)
        LazyVGrid(columns: rejilla, spacing: 8) {
            ForEach(opciones, id: \.valor) { opcion in ficha(opcion.valor, opcion.nombre) }
        }
    }

    private func ficha(_ suyo: Valor, _ nombre: String) -> some View {
        let elegido = valor == suyo
        return Button {
            Vibracion.toque()
            valor = suyo
        } label: {
            Text(nombre)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(elegido ? Tinta.ink : colores.texto)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 14).fill(elegido ? Tinta.amber : colores.borde.opacity(0.45)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }
}

/// Elegir uno entre muchos: una ficha que abre la lista.
struct SelectorLista<Valor: Hashable>: View {
    let titulo: String
    @Binding var valor: Valor
    let opciones: [(valor: Valor, nombre: String)]
    let colores: ColoresUI

    var body: some View {
        let nombre = opciones.first { $0.valor == valor }?.nombre ?? ""
        Menu {
            Picker(T(titulo), selection: $valor) {
                ForEach(opciones, id: \.valor) { opcion in Text(opcion.nombre).tag(opcion.valor) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(nombre).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .heavy))
            }
            .font(.system(size: 14, weight: .heavy, design: .rounded))
            .foregroundStyle(colores.texto)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(colores.borde.opacity(0.45)))
        }
        .accessibilityLabel(T(titulo))
        .accessibilityValue(nombre)
    }
}
