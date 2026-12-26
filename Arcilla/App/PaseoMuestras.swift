import SwiftUI
import UIKit

// Lo que se toca en el paseo de bienvenida (OnboardingDemos.kt en Android).

struct TextosPaseo: View {
    let titulo: String
    let texto: String
    let colores: ColoresUI

    var body: some View {
        VStack(spacing: 8) {
            Text(T(titulo))
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundStyle(colores.texto)
            Text(T(texto))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 6)
    }
}

/// Dónde encontrarlo después.
private struct DondeEsta: View {
    let texto: String
    let colores: ColoresUI

    var body: some View {
        Text(T(texto))
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// La pantalla donde se ve el juego de muestra.
private struct PantallaMuestra<Contenido: View>: View {
    let tumbado: Bool
    @ViewBuilder let contenido: () -> Contenido

    var body: some View {
        Color.clear
            .aspectRatio(JuegoMuestra.medida.width / JuegoMuestra.medida.height, contentMode: .fit)
            .overlay { contenido() }
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 16).fill(Tinta.screenDark))
            .frame(maxWidth: tumbado ? 200 : 320)
    }
}

// MARK: La consola básica

/// Sus colores mezclados y sus tipos de botones, que se ven puestos al momento.
struct MuestraArmar: View {
    @Binding var carcasa: ColorCarcasa
    let colores: ColoresUI
    let tumbado: Bool
    @AppStorage(TipoBotones.clave) private var tipoBotones = TipoBotones.rubber.rawValue

    /// La de la DS, que es también la de la app
    private var pintura: PinturaCarcasa {
        var p = PinturaCarcasa.de(.ds)
        p.color = carcasa
        p.foto = 0
        p.botones = TipoBotones(rawValue: tipoBotones) ?? .rubber
        return p
    }

    var body: some View {
        TextosPaseo(titulo: "Hazme única", texto: "Toca un color mezclado y un tipo de botones.", colores: colores)
        consola
            .frame(maxWidth: tumbado ? 160 : 250)
            .accessibilityHidden(true)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(ColorCarcasa.mezclas) { c in color(c) }
            }
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(TipoBotones.allCases) { b in botones(b) }
            }
        }
        DondeEsta(texto: "Hay más en la pestaña Aspecto. Ahí también guardas tus consolas.", colores: colores)
    }

    /// La de GBA con el juego de muestra.
    @ViewBuilder
    private var consola: some View {
        if let d = Carcasas.dibujo(tema: Carcasas.basica, tumbado: true, modo: .iguales, consola: .gba),
           let pintada = ConsolaBasica.miniatura(d, pintura, ancho: 250) {
            let entera: CGRect = d.cuerpo ?? CGRect(x: 0, y: 0, width: d.ancho, height: d.alto)
            // Más ancha que el dibujo, que arriba y abajo solo tiene plástico, como en los móviles
            let alto: CGFloat = min(entera.height, entera.width / 2)
            let cuerpo = CGRect(x: entera.minX, y: entera.midY - alto / 2, width: entera.width, height: alto)
            Color.clear
                .aspectRatio(cuerpo.width / cuerpo.height, contentMode: .fit)
                .overlay {
                    GeometryReader { g in
                        let e: CGFloat = g.size.width / cuerpo.width
                        ZStack(alignment: .topLeading) {
                            if let hueco = d.huecos.first, let juego = JuegoMuestra.imagen(carcasa) {
                                Image(uiImage: juego).resizable().scaledToFill()
                                    .frame(width: hueco.width * e, height: hueco.height * e)
                                    .clipped()
                                    .offset(x: (hueco.minX - cuerpo.minX) * e, y: (hueco.minY - cuerpo.minY) * e)
                            }
                            Image(uiImage: pintada).resizable()
                                .frame(width: d.ancho * e, height: d.alto * e)
                                .offset(x: -cuerpo.minX * e, y: -cuerpo.minY * e)
                        }
                        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private func color(_ c: ColorCarcasa) -> some View {
        Button {
            Vibracion.toque()
            carcasa = c
        } label: {
            Group {
                if let nombre = c.lamina, let imagen = Laminas.muestra(nombre) {
                    Image(uiImage: imagen).resizable().scaledToFill()
                } else {
                    Color(hex: c.base)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(Circle())
            .padding(5)
            .overlay(Circle().stroke(colores.texto, lineWidth: c == carcasa ? 3 : 0).padding(1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.nombre)
        .accessibilityAddTraits(c == carcasa ? .isSelected : [])
    }

    private func botones(_ b: TipoBotones) -> some View {
        let elegido: Bool = tipoBotones == b.rawValue
        let suya = PinturaCarcasa(color: carcasa, paleta: pintura.paleta, botones: b)
        return Button {
            Vibracion.toque()
            tipoBotones = b.rawValue
        } label: {
            VStack(spacing: 2) {
                if let muestra = ConsolaBasica.muestraBotones(suya) {
                    Image(uiImage: muestra).resizable().scaledToFit().frame(width: 64, height: 42)
                }
                Text(b.nombre)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(colores.texto)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(colores.texto, lineWidth: elegido ? 3 : 0).padding(1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }
}

// MARK: Carcasas

/// Pasan todas solas, sin nada que hacer.
struct MuestraCarcasas: View {
    let colores: ColoresUI
    private static let ancho: CGFloat = 92
    private static let paso: CGFloat = 102
    /// Lo que tarda en pasar cada una
    private static let segundos: Double = 1.8
    @State private var dibujos: [UIImage] = []
    @State private var inicio = Date()

    var body: some View {
        TextosPaseo(titulo: "Vísteme como quieras",
                    texto: "Tengo 8 carcasas. Elígelas en la pestaña Aspecto, o mantén pulsado un juego para ponerle la suya.",
                    colores: colores)
        TimelineView(.animation) { linea in
            GeometryReader { g in
                let vuelta: CGFloat = Self.paso * CGFloat(max(dibujos.count, 1))
                let andado: Double = linea.date.timeIntervalSince(inicio) / Self.segundos
                let corrido: CGFloat = (CGFloat(andado) * Self.paso).truncatingRemainder(dividingBy: vuelta)
                ZStack(alignment: .topLeading) {
                    ForEach(dibujos.indices, id: \.self) { i in
                        let x: CGFloat = lugar(i, corrido, vuelta)
                        if x < g.size.width {
                            carcasa(dibujos[i]).offset(x: x)
                        }
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            }
        }
        .frame(height: Self.ancho * 1.5)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard dibujos.isEmpty else { return }
            dibujos = Carcasas.galeria(familia: "3dsv").compactMap { Arte.miniatura("3dsv-\($0.id)", carpeta: "Carcasas", ancho: Self.ancho) }
            inicio = Date()
        }
    }

    /// Encendida, no con agujeros. El dibujo tapa lo que sobra
    private func carcasa(_ dibujo: UIImage) -> some View {
        let alto: CGFloat = Self.ancho * 1.5
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                MuestraPantalla(tactil: false).frame(width: Self.ancho * 0.8, height: alto * 0.262)
                MuestraPantalla(tactil: true).frame(width: Self.ancho * 0.8, height: alto * 0.258)
            }
            Image(uiImage: dibujo).resizable()
        }
        .frame(width: Self.ancho, height: alto)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    /// Detrás de la última vuelven a salir las primeras
    private func lugar(_ i: Int, _ corrido: CGFloat, _ vuelta: CGFloat) -> CGFloat {
        let x: CGFloat = CGFloat(i) * Self.paso - corrido
        return x < -Self.paso ? x + vuelta : x
    }
}

// MARK: Menú

struct MuestraMenu: View {
    let estilo: EstiloArte
    let carcasa: ColorCarcasa
    let colores: ColoresUI
    @Binding var abierto: Bool

    private static let fichas: [(IconoArte, String, UInt32?)] = [
        (.guardar, "Guardar", 0x35C4B4), (.cargar, "Cargar", 0x5AA7E0), (.paleta, "Calidad", nil), (.chip, "Traducir juego", 0x4FB3E8),
    ]

    var body: some View {
        TextosPaseo(titulo: "Todo está en el menú",
                    texto: abierto ? "En DS, Game Boy y GBA se abre con un toque en START. En 3DS y PSP, con HOME."
                        : "Mientras juegas, ábrelo cuando quieras. Pruébalo: toca el botón.",
                    colores: colores)
        if abierto {
            HStack(alignment: .top, spacing: 4) {
                ForEach(Self.fichas.indices, id: \.self) { i in
                    let f = Self.fichas[i]
                    FichaIcono(icono: f.0, texto: f.1, color: f.2, estilo: estilo, carcasa: carcasa, colores: colores) {}
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: 380)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
        } else {
            BotonArcilla(cara: Tinta.amber, canto: Color(hex: 0xB9781A), radio: 26, fondo: 7) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { abierto = true }
            } contenido: {
                Text(T("Menú").uppercased())
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tinta.ink)
                    .padding(.horizontal, 38)
                    .padding(.vertical, 15)
            }
            .fixedSize()
        }
    }
}

// MARK: Calidad

/// El mismo juego como lo dibujaba la consola y con más resolución. El dedo mueve la raya que los separa.
struct MuestraCalidad: View {
    let carcasa: ColorCarcasa
    let colores: ColoresUI
    let tumbado: Bool
    @State private var raya: CGFloat = 0.5
    @State private var tocado = false

    var body: some View {
        TextosPaseo(titulo: "Tus juegos, más nítidos", texto: "Desliza el dedo por la imagen y compara.", colores: colores)
        PantallaMuestra(tumbado: tumbado) {
            GeometryReader { g in
                let x: CGFloat = g.size.width * raya
                ZStack(alignment: .topLeading) {
                    if let normal = JuegoMuestra.deCerca(carcasa, normal: true) {
                        Image(uiImage: normal).resizable().interpolation(.none)
                    }
                    if let nitida = JuegoMuestra.deCerca(carcasa, normal: false) {
                        Image(uiImage: nitida).resizable()
                            .mask(alignment: .trailing) { Rectangle().frame(width: max(g.size.width - x, 0)) }
                    }
                    Rectangle().fill(.white).frame(width: 3).offset(x: x - 1.5)
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(Tinta.ink)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(.white))
                        .offset(x: x - 15, y: g.size.height * 0.55 - 15)
                }
                .overlay(alignment: .bottomLeading) { rotulo("Normal") }
                .overlay(alignment: .bottomTrailing) { rotulo("Mejorada") }
                .contentShape(Rectangle())
                .onTapGesture { lugar in mover(lugar.x, g.size.width) }
                // Aquí el dedo no pasa de página
                .highPriorityGesture(DragGesture(minimumDistance: 6).onChanged { v in mover(v.location.x, g.size.width) })
            }
        }
        .task {
            // Se mueve sola hasta que alguien lo hace
            var destino: CGFloat = 0.2
            while !tocado, !Task.isCancelled {
                withAnimation(.easeInOut(duration: 1.6)) { raya = destino }
                destino = destino < 0.5 ? 0.8 : 0.2
                try? await Task.sleep(nanoseconds: 1_600_000_000)
            }
        }
        DondeEsta(texto: "Para cambiarla, mantén pulsado un juego, o toca Calidad en el menú. Si va lento, bájala.", colores: colores)
    }

    private func mover(_ x: CGFloat, _ ancho: CGFloat) {
        tocado = true
        var sinAnimar = Transaction()
        sinAnimar.disablesAnimations = true
        withTransaction(sinAnimar) { raya = min(max(x / max(ancho, 1), 0), 1) }
    }

    private func rotulo(_ texto: String) -> some View {
        Text(T(texto))
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(Tinta.screenDark.opacity(0.78)))
            .padding(6)
            .allowsHitTesting(false)
    }
}

// MARK: Traducir

struct MuestraTraducir: View {
    let carcasa: ColorCarcasa
    let colores: ColoresUI
    let tumbado: Bool
    @Binding var traducido: Bool
    @State private var letras = 0

    /// Lo que dice el personaje, igual en todos los idiomas
    private static let enIngles = "Hello! I found a treasure in the cave."
    private static var enTuIdioma: String { T("¡Hola! He encontrado un tesoro en la cueva.") }

    /// Si no hay a qué traducir, este paso no sale
    static var sirve: Bool { Traductor.idioma != nil && enTuIdioma != enIngles }

    private var frase: String { traducido ? Self.enTuIdioma : Self.enIngles }

    var body: some View {
        TextosPaseo(titulo: "Juega en tu idioma", texto: "¿El juego está en inglés o en japonés? Toca el botón.", colores: colores)
        PantallaMuestra(tumbado: tumbado) {
            ZStack(alignment: .bottom) {
                if let juego = JuegoMuestra.imagen(carcasa) { Image(uiImage: juego).resizable() }
                Text(String(frase.prefix(letras)))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Tinta.ink)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Tinta.ink, lineWidth: 2))
                    .padding(6)
            }
        }
        .task(id: traducido) {
            // Letra a letra, como los juegos
            letras = 0
            while letras < frase.count, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 28_000_000)
                letras += 1
            }
        }
        BotonArcilla(cara: traducido ? colores.tarjeta : Tinta.amber, canto: traducido ? colores.borde : Color(hex: 0xB9781A)) {
            traducido.toggle()
        } contenido: {
            Text(T(traducido ? "Volver al inglés" : "Traducir juego"))
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(traducido ? colores.texto : Tinta.ink)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
        }
        .fixedSize()
        DondeEsta(texto: "Lo tienes en el menú, en todas las consolas. La primera vez necesita internet.", colores: colores)
    }
}

// MARK: Lo demás

struct MuestraMas: View {
    let estilo: EstiloArte
    let carcasa: ColorCarcasa
    let colores: ColoresUI
    @State private var elegida: Int?

    private struct Ficha {
        var icono: IconoArte?
        /// Su propio dibujo, para lo que no tiene icono en los menús
        var dibujo: String?
        let nombre: String
        let color: UInt32
        let texto: String
    }

    private static let fichas: [Ficha] = [
        Ficha(icono: .velocidad, nombre: "Acelerar", color: 0xF2746A, texto: "Pasa deprisa los diálogos y los combates lentos."),
        Ficha(icono: .rebobinar, nombre: "Rebobinar", color: 0xB6A4F2, texto: "¿Has fallado? Vuelve unos segundos atrás, en todas las consolas menos la 3DS. Está en el menú del juego."),
        Ficha(icono: .mando, nombre: "Jugar juntos", color: 0x8FC25A, texto: "Juega a DS y 3DS con alguien que tengas cerca, por el mismo wifi."),
        Ficha(icono: .trucos, nombre: "Trucos", color: 0xE58BB5, texto: "Vidas infinitas y más, en todas las consolas. Están en el menú del juego."),
        Ficha(icono: .trofeo, nombre: "Logros", color: 0xF6AB2F, texto: "Consigue los logros de tus juegos de DS con una cuenta gratis de RetroAchievements."),
        Ficha(icono: .pantallas, nombre: "Botones", color: 0xE58B6B, texto: "Mueve los botones y las pantallas con el dedo, cambia su tamaño y oculta los que no uses."),
        Ficha(dibujo: "art_tour_blow", nombre: "¡Sopla!", color: 0x4FC1CF, texto: "Al abrir un juego, quítale el polvo soplando al micrófono. Si no te apetece, se apaga en Ajustes."),
        Ficha(dibujo: "art_tour_camera", nombre: "Cámara", color: 0x7C8CE0, texto: "En 3DS, lee códigos QR y usa las fotos de tu galería. Está en el menú del juego."),
        Ficha(icono: .carpeta, nombre: "Partidas guardadas", color: 0xECA63A, texto: "En 3DS, guarda una copia de tu partida o trae la que ya tenías. Mantén pulsado el juego."),
    ]

    var body: some View {
        TextosPaseo(titulo: "Y aún hay más",
                    texto: elegida.map { Self.fichas[$0].texto } ?? "Toca uno y te cuento para qué sirve.",
                    colores: colores)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 4) {
            ForEach(Self.fichas.indices, id: \.self) { i in
                let f = Self.fichas[i]
                FichaIcono(icono: f.icono, dibujo: f.dibujo, texto: f.nombre, color: f.color, estilo: estilo, carcasa: carcasa, colores: colores) { elegida = i }
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(colores.texto, lineWidth: elegida == i ? 3 : 0))
                    .accessibilityAddTraits(elegida == i ? .isSelected : [])
            }
        }
        .frame(maxWidth: 340)
    }
}

// MARK: El juego de las muestras

/// Un juego que no existe, con la mascota dentro. Las medidas son las mismas que en Android (drawDemoGame).
@MainActor
enum JuegoMuestra {
    static let medida = CGSize(width: 960, height: 540)
    /// Cuánto mejor se ve: lo más que se puede elegir
    private static let mejora: CGFloat = 4
    private static let hechas = NSCache<NSString, UIImage>()

    static func imagen(_ carcasa: ColorCarcasa) -> UIImage? {
        hacer(carcasa.id, medida) { dibujar($0, carcasa) }
    }

    /// Un trozo, porque con el juego entero el móvil es muy pequeño para notar la diferencia.
    /// - normal: con la resolución de la consola
    static func deCerca(_ carcasa: ColorCarcasa, normal: Bool) -> UIImage? {
        guard let entera = imagen(carcasa) else { return nil }
        let e: CGFloat = normal ? 1 / mejora : 1
        return hacer("\(carcasa.id)/\(normal)", CGSize(width: 640 * e, height: 360 * e)) { _ in
            entera.draw(in: CGRect(x: -160 * e, y: -95 * e, width: medida.width * e, height: medida.height * e))
        }
    }

    private static func hacer(_ clave: String, _ tamano: CGSize, _ dibujo: (CGContext) -> Void) -> UIImage? {
        if let hecha = hechas.object(forKey: clave as NSString) { return hecha }
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let hecha = UIGraphicsImageRenderer(size: tamano, format: formato).image { dibujo($0.cgContext) }
        hechas.setObject(hecha, forKey: clave as NSString)
        return hecha
    }

    private static func dibujar(_ c: CGContext, _ carcasa: ColorCarcasa) {
        func circulo(_ x: CGFloat, _ y: CGFloat, _ radio: CGFloat, _ color: UInt32) {
            c.setFillColor(UIColor(Color(hex: color)).cgColor)
            c.fillEllipse(in: CGRect(x: x - radio, y: y - radio, width: radio * 2, height: radio * 2))
        }
        func caja(_ x: CGFloat, _ y: CGFloat, _ ancho: CGFloat, _ alto: CGFloat, _ radio: CGFloat, _ color: UInt32, _ alfa: Double = 1) {
            c.setFillColor(UIColor(Color(hex: color, alpha: alfa)).cgColor)
            c.addPath(UIBezierPath(roundedRect: CGRect(x: x, y: y, width: ancho, height: alto), cornerRadius: radio).cgPath)
            c.fillPath()
        }
        Arte.imagen("art_tour_scene")?.draw(in: CGRect(origin: .zero, size: medida))
        if let mascota = ConsolaBasica.mascota(.run, color: carcasa) {
            let alto: CGFloat = 370
            let ancho: CGFloat = alto * mascota.size.width / max(mascota.size.height, 1)
            mascota.draw(in: CGRect(x: 480 - ancho / 2, y: 478 - alto, width: ancho, height: alto))
        }
        // Los puntos, entre las nubes
        caja(312, 22, 150, 52, 26, 0x1B1630, 0.8)
        circulo(340, 48, 17, 0xF6AB2F)
        circulo(340, 48, 10, 0xFFD98A)
        let letra: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 32, weight: .bold), .foregroundColor: UIColor.white]
        NSAttributedString(string: "x 128", attributes: letra).draw(at: CGPoint(x: 368, y: 28))
    }
}
