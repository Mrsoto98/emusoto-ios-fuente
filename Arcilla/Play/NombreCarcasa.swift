import SwiftUI
import UIKit

/// «emesoto.es» en la carcasa (CaseTag en Android). Se mueve y cambia de tamaño en el editor, pero no se puede ocultar y nunca va encima ni
/// debajo de nada: se para en las pantallas con su marco, en los botones y en los filos de la vista. En todo lo demás se puede dejar a mano.
/// Mientras nadie lo mueva, tampoco va encima de los altavoces, los tornillos ni las luces.
enum NombreCarcasa {
    /// Lo que lee la persona. Es igual en todos los idiomas
    static let rotulo = "emesoto.es"

    /// Mitades de la placa a su tamaño entero, en píxeles del dibujo, y lo que su imagen lleva alrededor para la sombra
    /// (TAG_ROOM en arte/scripts/mkrealistas.py, en emesoto)
    private static let mitad = CGSize(width: 113, height: 29)
    private static let aire: CGFloat = 13

    /// Sitio libre entre el nombre y lo demás
    private static let separacion: CGFloat = 1
    /// Desde el filo de la vista, que lo tapa el borde de la carcasa
    private static let filo: CGFloat = 6
    /// Las esquinas del móvil son redondas, y mucho más en los que no tienen botón de inicio
    private static let esquina: CGFloat = 14
    private static let esquinaRedonda: CGFloat = 55
    /// Parte de la zona del gesto de cerrar en la que no se puede dejar, porque luego no se podría coger
    private static let gesto: CGFloat = 0.6
    /// Con el móvil tumbado, a qué lado queda la cámara. nil: no se sabe. Lo pone quien lee los márgenes de la ventana
    static var camaraIzquierda: Bool?
    /// Cuánto se encoge, paso a paso, si no hay sitio para él
    private static let paso: CGFloat = 0.85
    private static let minimo: CGFloat = 0.35
    /// Partes del alto de un botón redondo y lo ancho que es hasta ahí, para poder acercarse a él por sus esquinas
    private static let redondo: [(CGFloat, CGFloat)] = [(0.25, 1), (0.5, 0.97), (0.75, 0.87), (1, 0.67)]

    /// La de la básica vale para cualquier color. Van siempre en la app: las carcasas descargadas no lo llevan
    static func imagen(_ tema: String) -> UIImage? { Arte.imagen(tema, carpeta: "Carcasas/nombre") }

    /// Dónde va su imagen, con la sombra.
    static func sitioImagen(_ r: CGRect) -> CGRect {
        r.insetBy(dx: -r.width / 2 * aire / mitad.width, dy: -r.height / 2 * aire / mitad.height)
    }

    /// Dónde queda el nombre cuando todo lo demás ya está en su sitio. nil: no cabe en ninguno, y el editor no deja que pase
    /// - Parameter botones: los de la app que se ven, que no vienen en el dibujo
    /// - Parameter puesto: si lo ha dejado ahí la persona
    static func colocar(_ querido: CGRect, plan: PlanCarcasa, dibujo: DibujoCarcasa, botones: [CGRect], puesto: Bool, vista: CGSize, seguro: EdgeInsets) -> CGRect? {
        var ocupado: [CGRect] = botones + pantallas(plan, dibujo) + teclas(plan, dibujo) + camaras(vista, seguro)
        ocupado = ocupado.map { $0.insetBy(dx: -separacion, dy: -separacion) }
        ocupado += esquinas(vista, seguro)
        if !puesto {
            // Nadie ha elegido el sitio, así que va al mejor: al lado de la cámara se pierde un lado entero de la vista
            let limites = CGRect(x: seguro.leading + filo, y: seguro.top + filo,
                                 width: max(0, vista.width - seguro.leading - seguro.trailing - filo * 2),
                                 height: max(0, vista.height - seguro.top - seguro.bottom - filo * 2))
            if let sitio = sitioLibre(querido, ocupado: ocupado + fijos(plan, dibujo, vista), limites: limites, encogiendo: false) { return sitio }
        }
        let abajo = max(filo, seguro.bottom * gesto)
        let limites = CGRect(x: filo, y: filo, width: max(0, vista.width - filo * 2), height: max(0, vista.height - filo - abajo))
        // Antes de ponerlo más pequeño se usa también ese lado
        if !puesto, let sitio = sitioLibre(querido, ocupado: ocupado + fijos(plan, dibujo, vista), limites: limites, encogiendo: false) { return sitio }
        return sitioLibre(querido, ocupado: ocupado, limites: limites)
    }

    /// Lo que tapan la isla o la muesca. iOS solo dice cuánto hay que apartarse, que es un lado entero.
    static func camaras(_ vista: CGSize, _ seguro: EdgeInsets) -> [CGRect] {
        let tumbado = vista.width > vista.height
        let hondo = tumbado ? max(seguro.leading, seguro.trailing) : seguro.top
        guard hondo >= 40 else { return [] }
        // La isla es más estrecha que las muescas, y deja más margen
        let isla = hondo > 50
        let largo: CGFloat = isla ? 138 : 216
        let fondo: CGFloat = isla ? hondo - 8 : 36
        guard tumbado else { return [CGRect(x: (vista.width - largo) / 2, y: 0, width: largo, height: fondo)] }
        let y = (vista.height - largo) / 2
        var lados: [CGRect] = []
        if camaraIzquierda != false { lados.append(CGRect(x: 0, y: y, width: fondo, height: largo)) }
        if camaraIzquierda != true { lados.append(CGRect(x: vista.width - fondo, y: y, width: fondo, height: largo)) }
        return lados
    }

    /// Lo que hay que mover unos botones, todos juntos, para que la cámara no tape ninguno: lo menos posible.
    static func fueraDeCamara(_ botones: [CGRect], vista: CGSize, seguro: EdgeInsets) -> CGSize {
        let camaras = Self.camaras(vista, seguro)
        func tapados(_ d: CGSize) -> Bool {
            botones.contains { r in camaras.contains { $0.insetBy(dx: 0.01, dy: 0.01).intersects(r.offsetBy(dx: d.width, dy: d.height)) } }
        }
        guard tapados(.zero) else { return .zero }
        var salidas: [CGSize] = []
        for c in camaras {
            for r in botones {
                salidas += [CGSize(width: c.maxX - r.minX, height: 0), CGSize(width: c.minX - r.maxX, height: 0),
                            CGSize(width: 0, height: c.maxY - r.minY), CGSize(width: 0, height: c.minY - r.maxY)]
            }
        }
        let suelo = vista.height - seguro.bottom
        func cabe(_ d: CGSize) -> Bool {
            botones.allSatisfy { r in
                let s = r.offsetBy(dx: d.width, dy: d.height)
                // Lo que ya se salía se puede quedar igual
                return s.minX >= min(0, r.minX) && s.maxX <= max(vista.width, r.maxX) && s.minY >= min(0, r.minY) && s.maxY <= max(suelo, r.maxY)
            }
        }
        return salidas.filter { !tapados($0) && cabe($0) }.min { abs($0.width + $0.height) < abs($1.width + $1.height) } ?? .zero
    }

    /// Las esquinas redondas, a escalones.
    private static func esquinas(_ vista: CGSize, _ seguro: EdgeInsets) -> [CGRect] {
        var tamanos = [CGSize(width: esquina, height: esquina)]
        if seguro.bottom > 0 {
            let r = esquinaRedonda
            tamanos = [CGFloat(0.1), 0.2, 0.35, 0.55].map { parte in
                let alto: CGFloat = r * parte
                let resto: CGFloat = r - alto
                return CGSize(width: r - (r * r - resto * resto).squareRoot(), height: alto)
            }
        }
        return tamanos.flatMap { t in
            [CGFloat(0), vista.width - t.width].flatMap { x in
                [CGFloat(0), vista.height - t.height].map { y in CGRect(x: x, y: y, width: t.width, height: t.height) }
            }
        }
    }

    /// El sitio libre más cercano al querido. Si no cabe en ninguno, más pequeño.
    static func sitioLibre(_ querido: CGRect, ocupado: [CGRect], limites: CGRect, encogiendo: Bool = true) -> CGRect? {
        var escala: CGFloat = 1
        while escala >= minimo {
            let medio = CGSize(width: querido.width / 2 * escala, height: querido.height / 2 * escala)
            if let c = masCercano(CGPoint(x: querido.midX, y: querido.midY), medio, ocupado, limites) {
                return CGRect(x: c.x - medio.width, y: c.y - medio.height, width: medio.width * 2, height: medio.height * 2)
            }
            guard encogiendo else { return nil }
            escala *= paso
        }
        return nil
    }

    private static func masCercano(_ centro: CGPoint, _ medio: CGSize, _ ocupado: [CGRect], _ limites: CGRect) -> CGPoint? {
        // Solo se mueve el centro: lo demás crece media placa
        let minX = limites.minX + medio.width, maxX = limites.maxX - medio.width
        let minY = limites.minY + medio.height, maxY = limites.maxY - medio.height
        guard minX <= maxX, minY <= maxY else { return nil }
        let muros = ocupado.map { $0.insetBy(dx: -medio.width, dy: -medio.height) }
        let x = min(max(centro.x, minX), maxX)
        let y = min(max(centro.y, minY), maxY)
        // El más cercano está siempre al lado de un muro o en la esquina de dos
        let columnas = ([x] + muros.flatMap { [$0.minX, $0.maxX] }).filter { $0 >= minX && $0 <= maxX }
        let filas = ([y] + muros.flatMap { [$0.minY, $0.maxY] }).filter { $0 >= minY && $0 <= maxY }
        // Que el redondeo no cuente como tocarse
        let roce: CGFloat = 0.001
        var mejor: CGPoint?
        var corta = CGFloat.greatestFiniteMagnitude
        for cx in columnas {
            for cy in filas {
                let lejos: CGFloat = (cx - x) * (cx - x) + (cy - y) * (cy - y)
                guard lejos < corta else { continue }
                let choca = muros.contains { m in
                    cx > m.minX + roce && cx < m.maxX - roce && cy > m.minY + roce && cy < m.maxY - roce
                }
                if !choca {
                    corta = lejos
                    mejor = CGPoint(x: cx, y: cy)
                }
            }
        }
        return mejor
    }

    /// Los botones del dibujo que se ven.
    private static func teclas(_ plan: PlanCarcasa, _ dibujo: DibujoCarcasa) -> [CGRect] {
        plan.teclas.filter { !plan.ocultas.contains($0.key) }.flatMap { t, s -> [CGRect] in
            if t == .DPAD, let c = dibujo.cruz, let antes = dibujo.teclas[t], antes.rx > 0 {
                // El nombre cabe entre sus brazos
                let k: CGFloat = s.rx / antes.rx
                let borde: CGFloat = max(0, s.rx - c.largo * k)
                let largo: CGFloat = c.largo * k + borde
                let ancho: CGFloat = c.ancho * k + borde
                let x: CGFloat = s.x + (c.x - antes.x) * k
                let y: CGFloat = s.y + (c.y - antes.y) * k
                return [CGRect(x: x - largo, y: y - ancho, width: largo * 2, height: ancho * 2),
                        CGRect(x: x - ancho, y: y - largo, width: ancho * 2, height: largo * 2)]
            }
            guard s.rx == s.ry else { return [s.rect] }
            return redondo.map { alto, ancho in s.rect.insetBy(dx: s.rx * (1 - ancho), dy: s.ry * (1 - alto)) }
        }
    }

    /// Las pantallas con su marco, donde están ahora.
    private static func pantallas(_ plan: PlanCarcasa, _ dibujo: DibujoCarcasa) -> [CGRect] {
        let antes = plan.pantallasDelDibujo ?? plan.cristales
        let bordes = dibujo.bordes.map { plan.enVista($0, dibujo) }
        let marcos = plan.marcosDePantallas(dibujo)
        let todas = antes.dropFirst().reduce(antes.first ?? .zero) { $0.union($1) }
        let comun = bordes.first { $0.insetBy(dx: -1, dy: -1).contains(todas) }
        return plan.cristales.indices.map { i in
            let r = plan.cristales[i]
            if let m = marcos[i], antes.indices.contains(i) { return plan.conPantalla(i, dibujo.bordes[m], dibujo).union(r) }
            // El que pone la app, o uno para las dos, que no llenan todo su contorno
            let c = comun ?? todas
            let izquierda: CGFloat = max(6, todas.minX - c.minX)
            let derecha: CGFloat = max(6, c.maxX - todas.maxX)
            let arriba: CGFloat = max(6, todas.minY - c.minY)
            let abajo: CGFloat = max(6, c.maxY - todas.maxY)
            return CGRect(x: r.minX - izquierda, y: r.minY - arriba, width: r.width + izquierda + derecha, height: r.height + arriba + abajo)
        }
    }

    /// Los altavoces, los tornillos y las luces.
    private static func fijos(_ plan: PlanCarcasa, _ dibujo: DibujoCarcasa, _ vista: CGSize) -> [CGRect] {
        let entero = CGRect(x: 0, y: 0, width: dibujo.ancho, height: dibujo.alto)
        // El fondo estirado hasta los filos los lleva con él
        let estirado = dibujo.esBasica && !plan.estirada ? nil : plan.sitioFondo(vista)
        return dibujo.fijos.compactMap { r in
            if let e = estirado {
                let kx = e.width / entero.width
                let ky = e.height / entero.height
                return CGRect(x: e.minX + r.minX * kx, y: e.minY + r.minY * ky, width: r.width * kx, height: r.height * ky)
            }
            let centro = CGPoint(x: r.midX, y: r.midY)
            guard plan.piezas.isEmpty || plan.piezas.contains(where: { $0.origen.contains(centro) }) else { return nil }
            return plan.enVista(r, dibujo)
        }
    }

    /// Una imagen de la carcasa entera, del tamaño que sea, con el nombre donde va sin moverlo: para las muestras.
    static func poner(en imagen: UIImage, _ dibujo: DibujoCarcasa) -> UIImage {
        guard let sitio = dibujo.nombre, let suya = Self.imagen(dibujo.tema) else { return imagen }
        let k = imagen.size.width / dibujo.ancho
        let r = sitioImagen(sitio)
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = imagen.scale
        formato.opaque = false
        return UIGraphicsImageRenderer(size: imagen.size, format: formato).image { lienzo in
            imagen.draw(in: CGRect(origin: .zero, size: imagen.size))
            lienzo.cgContext.interpolationQuality = .high
            suya.draw(in: CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k))
        }
    }
}

/// El nombre encima de la carcasa, debajo de su borde.
struct NombreEncima: View {
    let sitio: CGRect
    let tema: String

    var body: some View {
        if let imagen = NombreCarcasa.imagen(tema) {
            let r = NombreCarcasa.sitioImagen(sitio)
            Image(uiImage: imagen).resizable().interpolation(.high)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
