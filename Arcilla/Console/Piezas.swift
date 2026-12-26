import SwiftUI

/// Los iconos de arcilla de cada estilo, en el orden de su hoja: cuatro por fila (GameIcon en Android).
enum IconoArte: Int {
    case jugar, guardar, cargar, rebobinar, trucos, trofeo, paleta, ajustes
    case reiniciar, salir, carpeta, sonido, pantallas, mando, velocidad, chip

    /// El icono recortado de la hoja y teñido.
    func imagen(_ estilo: EstiloArte, color: UInt32) -> UIImage? {
        guard let hoja = Arte.tenida(estilo.pieza("icons"), color: color), let cg = hoja.cgImage else { return nil }
        let lado = cg.width / 4
        let trozo = CGRect(x: rawValue % 4 * lado, y: rawValue / 4 * lado, width: lado, height: lado)
        return cg.cropping(to: trozo).map { UIImage(cgImage: $0) }
    }
}

/// Un icono grande de arcilla con su nombre debajo (IconTile en Android).
struct FichaIcono: View {
    let icono: IconoArte?
    /// Un dibujo suelto, si no tiene icono. Se tiñe igual
    var dibujo: String?
    let texto: String
    /// nil: el color de la consola
    var color: UInt32?
    let estilo: EstiloArte
    let carcasa: ColorCarcasa
    let colores: ColoresUI
    let accion: () -> Void
    @Environment(\.colorScheme) private var esquema

    private var tono: UInt32 {
        if let color { return color }
        // Estos dos se perderían sobre el fondo
        if carcasa.id == "SNOW", esquema == .light { return 0xBDB094 }
        if ["NIGHT", "COAL"].contains(carcasa.id), esquema == .dark { return carcasa.claro }
        return carcasa.base
    }

    var body: some View {
        Button {
            Vibracion.toque()
            accion()
        } label: {
            VStack(spacing: 4) {
                Group {
                    if let imagen = icono?.imagen(estilo, color: tono) ?? dibujo.flatMap({ Arte.tenida($0, color: tono) }) {
                        Image(uiImage: imagen).resizable().scaledToFit()
                    } else {
                        Circle().fill(Color(hex: tono))
                    }
                }
                .frame(width: 62, height: 62)
                Text(T(texto))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(colores.texto)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PulsarEncoge())
    }
}

/// Se encoge un poco mientras se pulsa.
struct PulsarEncoge: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

extension View {
    /// La ventana del estilo elegido detrás del contenido: se estira todo menos las esquinas (clayWindow en Android).
    func ventanaArcilla(_ estilo: EstiloArte, _ esquema: ColorScheme) -> some View {
        padding(20).background {
            GeometryReader { g in
                let nombre = estilo.pieza("window")
                if let ventana = esquema == .dark ? Arte.tenida(nombre, color: 0x2B2449) : Arte.imagen(nombre) {
                    let borde = ventana.size.width * 0.22
                    // La esquina mide siempre 46 puntos en pantalla
                    let escala = 46 / borde
                    Image(uiImage: ventana)
                        .resizable(capInsets: EdgeInsets(top: borde, leading: borde, bottom: borde, trailing: borde))
                        .frame(width: g.size.width / escala, height: g.size.height / escala)
                        .scaleEffect(escala, anchor: .topLeading)
                } else {
                    RoundedRectangle(cornerRadius: 24).fill(ColoresUI(esquema).fondo)
                }
            }
        }
    }
}

/// Tarjeta de los ajustes: título, explicación y lo que se cambia.
struct TarjetaAjuste<Contenido: View>: View {
    let titulo: String
    var texto: String?
    let colores: ColoresUI
    @ViewBuilder let contenido: () -> Contenido

    init(_ titulo: String, _ texto: String? = nil, colores: ColoresUI, @ViewBuilder contenido: @escaping () -> Contenido) {
        self.titulo = titulo
        self.texto = texto
        self.colores = colores
        self.contenido = contenido
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(T(titulo)).font(.system(size: 17, weight: .heavy, design: .rounded))
            if let texto {
                Text(T(texto))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                    .fixedSize(horizontal: false, vertical: true)
            }
            contenido()
        }
        .font(.system(size: 15, weight: .bold, design: .rounded))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.tarjeta))
        .background(RoundedRectangle(cornerRadius: 20).fill(colores.borde).offset(y: 4))
        .padding(.bottom, 4)
    }
}

/// Un número en un círculo, para los pasos.
struct NumeroPaso: View {
    let numero: Int

    var body: some View {
        Text("\(numero)")
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(Tinta.ink)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Tinta.amber))
    }
}
