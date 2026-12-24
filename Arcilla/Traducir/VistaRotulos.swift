import CoreText
import SwiftUI
import UIKit

/// Pinta las traducciones con una letra hecha de píxeles, como las de los juegos (CaptionPainter en Android).
@MainActor
enum PintorRotulos {
    private static let minimo: CGFloat = 11

    private static let letra: String? = {
        guard let url = Bundle.main.url(forResource: "pixelify_sans", withExtension: "ttf", subdirectory: "Traductor"),
              let datos = CGDataProvider(url: url as CFURL), let fuente = CGFont(datos) else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return fuente.postScriptName as String?
    }()

    private static func fuente(_ tam: CGFloat) -> UIFont {
        letra.flatMap { UIFont(name: $0, size: tam) } ?? .systemFont(ofSize: tam, weight: .bold)
    }

    /// `zona`: dónde está la imagen del juego
    static func pintar(_ rotulos: [Rotulo], en zona: CGRect, lienzo: CGContext) {
        for r in rotulos {
            let caja = CGRect(x: zona.minX + r.caja.minX * zona.width, y: zona.minY + r.caja.minY * zona.height,
                              width: r.caja.width * zona.width, height: r.caja.height * zona.height).intersection(zona)
            guard !caja.isNull, caja.width > 1, caja.height > 1 else { continue }
            lienzo.setFillColor(color(r.fondo).cgColor)
            lienzo.fill(caja)

            if let lineas = r.lineas {
                pintar(lineas, de: r, en: caja, zona, lienzo)
                continue
            }

            let aire = min(caja.width * 0.02, caja.height * 0.1)
            let ancho = max(caja.width - aire * 2, 1)
            let alto = caja.height - aire
            // Las palabras de un menú no tienen sitio para crecer: pueden ser más pequeñas que los diálogos
            let limite = r.filas == 1 ? minimo * 0.6 : minimo
            var tam = max(caja.height / CGFloat(r.filas) * 0.62, limite)
            var texto = Renglones(r.texto, fuente(tam), color(r.tinta), ancho)
            while texto.alto > alto, tam > limite {
                tam = max(tam * 0.94, limite)
                texto = Renglones(r.texto, fuente(tam), color(r.tinta), ancho)
            }

            // Si no cabe, el final no se ve
            let visibles = 0..<min(max(texto.cajas.prefix { $0.maxY <= alto }.count, 1), texto.cajas.count)
            guard let ultima = visibles.last else { continue }
            let visto = texto.cajas[ultima].maxY
            let arriba = caja.minY + (caja.height - visto) / 2
            lienzo.saveGState()
            lienzo.clip(to: CGRect(x: caja.minX, y: arriba, width: caja.width, height: visto))
            texto.pintar(visibles, en: CGPoint(x: caja.minX + aire, y: arriba))
            lienzo.restoreGState()
        }
    }

    /// Cada línea donde está la original, y con las letras tan grandes como las del juego
    private static func pintar(_ lineas: [Rotulo.Linea], de r: Rotulo, en caja: CGRect, _ zona: CGRect, _ lienzo: CGContext) {
        guard let menor = lineas.map({ $0.abajo - $0.arriba }).min() else { return }
        let alto = menor * zona.height
        // Así las mayúsculas miden lo que las del juego, que ocupan 7 de los 8 píxeles de su casilla
        var tam = alto * 1.2
        let ancho = (r.texto as NSString).size(withAttributes: [.font: fuente(tam)]).width
        if ancho > caja.width { tam *= caja.width / ancho }
        let letra = fuente(tam)
        let tinta = color(r.tinta)
        for l in lineas {
            let base = zona.minY + l.abajo * zona.height - alto * 0.16
            (l.escrito as NSString).draw(at: CGPoint(x: caja.minX, y: base - letra.ascender), withAttributes: [.font: letra, .foregroundColor: tinta])
        }
        guard r.flecha else { return }
        let lado = alto * 0.8
        lienzo.setFillColor(tinta.cgColor)
        lienzo.move(to: CGPoint(x: caja.maxX - lado, y: caja.maxY - lado))
        lienzo.addLine(to: CGPoint(x: caja.maxX, y: caja.maxY - lado))
        lienzo.addLine(to: CGPoint(x: caja.maxX - lado / 2, y: caja.maxY - lado * 0.3))
        lienzo.closePath()
        lienzo.fillPath()
    }

    private static func color(_ c: UInt32) -> UIColor {
        UIColor(red: CGFloat(c >> 16 & 0xFF) / 255, green: CGFloat(c >> 8 & 0xFF) / 255, blue: CGFloat(c & 0xFF) / 255, alpha: 1)
    }
}

/// Un texto repartido en renglones.
@MainActor
private struct Renglones {
    private let texto: NSTextStorage
    private let reparto = NSLayoutManager()
    private var rangos: [NSRange] = []
    private(set) var cajas: [CGRect] = []
    var alto: CGFloat { cajas.last?.maxY ?? 0 }

    init(_ s: String, _ fuente: UIFont, _ color: UIColor, _ ancho: CGFloat) {
        texto = NSTextStorage(string: s, attributes: [.font: fuente, .foregroundColor: color])
        let hueco = NSTextContainer(size: CGSize(width: ancho, height: .greatestFiniteMagnitude))
        hueco.lineFragmentPadding = 0
        reparto.addTextContainer(hueco)
        texto.addLayoutManager(reparto)
        var hallados: [(CGRect, NSRange)] = []
        reparto.enumerateLineFragments(forGlyphRange: reparto.glyphRange(for: hueco)) { caja, _, _, rango, _ in hallados.append((caja, rango)) }
        cajas = hallados.map(\.0)
        rangos = hallados.map(\.1)
    }

    func pintar(_ cuales: Range<Int>, en punto: CGPoint) {
        for i in cuales { reparto.drawGlyphs(forGlyphRange: rangos[i], at: punto) }
    }
}

/// Las traducciones encima del juego, cada una donde está su texto original. No recibe toques.
struct VistaRotulos: UIViewRepresentable {
    let rotulos: [Rotulo]
    /// Dónde está la imagen del juego en esta vista
    let zona: CGRect

    final class Lienzo: UIView {
        var rotulos: [Rotulo] = []
        var zona = CGRect.zero

        override func draw(_ rect: CGRect) {
            guard let lienzo = UIGraphicsGetCurrentContext() else { return }
            PintorRotulos.pintar(rotulos, en: zona, lienzo: lienzo)
        }
    }

    func makeUIView(context: Context) -> Lienzo {
        let vista = Lienzo(frame: .zero)
        vista.isOpaque = false
        vista.backgroundColor = .clear
        vista.isUserInteractionEnabled = false
        vista.contentMode = .redraw
        return vista
    }

    func updateUIView(_ vista: Lienzo, context: Context) {
        guard vista.rotulos != rotulos || vista.zona != zona else { return }
        vista.rotulos = rotulos
        vista.zona = zona
        vista.setNeedsDisplay()
    }
}

/// Cómo va la traducción del juego entero (TranslationProgress en Android).
struct PanelTraduciendo: View {
    @ObservedObject var traductor: TraductorEnVivo
    let alJugar: () -> Void
    let alCancelar: () -> Void
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        let colores = ColoresUI(esquema)
        let estado = traductor.estado
        let acabado = estado == .listo || estado == .soloPantalla
        MensajeArcilla(titulo: estado == .listo ? "Juego traducido" : "Traduciendo el juego completo", texto: T(explicacion(estado)),
                       postura: acabado ? .cheer : .fix, colores: colores,
                       principal: (acabado ? "Jugar" : "Jugar mientras tanto", alJugar),
                       secundario: acabado ? nil : ("Cancelar", alCancelar),
                       extra: acabado ? nil : AnyView(progreso(estado, colores)))
            .ventanaArcilla(vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay, esquema)
    }

    private func explicacion(_ estado: TraductorEnVivo.Estado) -> String {
        switch estado {
        case .leyendo: "Buscando los textos dentro del juego…"
        case .descargando: "Descargando el traductor. Solo la primera vez…"
        case .traduciendo: "Estoy pasando todos los textos del inglés a tu idioma. Tarda unos minutos y solo se hace una vez."
        case .listo: "Los diálogos saldrán en tu idioma. Para quitarlo, abre el menú y toca Traducir juego."
        case .soloPantalla: "Este juego guarda sus textos de una forma que no se puede leer. Los traduciré según salgan en la pantalla, con menos precisión."
        }
    }

    private func progreso(_ estado: TraductorEnVivo.Estado, _ colores: ColoresUI) -> some View {
        VStack(spacing: 8) {
            if case let .traduciendo(hechos, total, quedan) = estado {
                let parte = CGFloat(hechos) / CGFloat(max(total, 1))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(colores.borde)
                        Capsule().fill(Tinta.amber).frame(width: max(16, g.size.width * parte))
                    }
                }
                .frame(height: 16)
                Text(["\(Int(parte * 100)) %", tiempo(quedan)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 14, weight: .heavy, design: .rounded).monospacedDigit())
            } else {
                ProgressView().tint(Tinta.amber)
            }
        }
        .padding(.bottom, 10)
    }

    private func tiempo(_ quedan: Int?) -> String? {
        guard let quedan else { return nil }
        return quedan < 60 ? T("queda menos de un minuto") : String(format: T("quedan unos %d min"), (quedan + 59) / 60)
    }
}

/// La foto de las pantallas con la traducción de cada texto encima (TranslationPanel en Android).
struct PanelTraducirFoto: View {
    let imagen: ImagenJuego?
    let alVolver: () -> Void
    @State private var dibujo: UIImage?
    @State private var rotulos: [Rotulo]?
    @State private var descargando = false
    @State private var fallo: String?
    @AppStorage("estilo") private var estiloId = EstiloArte.clay.rawValue
    @Environment(\.aspectoConsola) private var vestido
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        let colores = ColoresUI(esquema)
        VStack(spacing: 10) {
            HStack {
                Text(T("Traducir juego")).font(.system(size: 20, weight: .heavy, design: .rounded))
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
            if let dibujo, let imagen {
                Image(uiImage: dibujo).resizable().interpolation(.none)
                    .aspectRatio(CGFloat(imagen.ancho) / CGFloat(imagen.alto), contentMode: .fit)
                    .overlay {
                        GeometryReader { g in
                            VistaRotulos(rotulos: rotulos ?? [], zona: CGRect(origin: .zero, size: g.size))
                        }
                    }
                    .overlay { if rotulos == nil, fallo == nil { ProgressView().tint(.white) } }
            }
            if let mensaje {
                Text(mensaje)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(colores.tenue)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(colores.texto)
        .frame(maxWidth: 420)
        .ventanaArcilla(vestido?.estilo ?? EstiloArte(rawValue: estiloId) ?? .clay, esquema)
        .task { await traducir() }
        .onDisappear { Traductor.cerrar() }
    }

    private var mensaje: String? {
        if let fallo { return fallo }
        guard let rotulos else { return T(descargando ? "Descargando el traductor. Solo la primera vez…" : "Leyendo los textos…") }
        guard rotulos.isEmpty else { return nil }
        return T(Traductor.idioma == nil ? "El móvil está en inglés: no hay nada que traducir." : "Aquí no hay textos que traducir.")
    }

    private func traducir() async {
        guard let imagen else {
            rotulos = []
            return
        }
        dibujo = imagen.imagen.map { UIImage(cgImage: $0) }
        do {
            let hechos = try await Traductor.traducir(imagen) { descargando = true }
            rotulos = hechos
        } catch {
            if !Task.isCancelled { fallo = Traductor.explicar(error) }
        }
    }
}
