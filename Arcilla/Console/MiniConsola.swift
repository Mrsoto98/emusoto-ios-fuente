import SwiftUI

/// La consola en pequeño, tal como se verá al jugar: su carcasa (o su color) y las pantallas de ese modo.
struct MiniConsola: View {
    let consola: Consola
    let tema: String
    let modo: ModoPantallas
    var tumbado = false
    var cambiadas = false
    /// Sus colores, para la básica y la de piezas
    let pintura: PinturaCarcasa

    /// El tamaño de un iPhone; después se reduce
    private var vista: CGSize { tumbado ? CGSize(width: 780, height: 380) : CGSize(width: 380, height: 780) }

    var body: some View {
        GeometryReader { g in
            let k = g.size.width / vista.width
            let dibujo = Carcasas.dibujo(tema: tema, tumbado: tumbado, modo: modo, consola: consola)
            ZStack(alignment: .topLeading) {
                Color(hex: 0x14111E)
                if let dibujo, let mini = miniatura(dibujo, ancho: max(g.size.width, 60) * 1.3) {
                    if dibujo.familia == "gb" {
                        deUnaPantalla(dibujo, mini, g.size)
                    } else {
                        let plan = PlanCarcasa(dibujo: dibujo, vista: vista, cambiadas: cambiadas, modo: modo, forma: consola.forma)
                        let r = reducir(plan.imagen, k)
                        Image(uiImage: mini).resizable()
                            .frame(width: r.width, height: r.height)
                            .offset(x: r.minX, y: r.minY)
                        pantallas(plan.colocacion, k)
                    }
                } else {
                    sinCarcasa(k)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .aspectRatio(vista.width / vista.height, contentMode: .fit)
        .allowsHitTesting(false)
    }

    private func miniatura(_ d: DibujoCarcasa, ancho: CGFloat) -> UIImage? {
        guard d.esBasica else { return Arte.miniatura(d.archivo, carpeta: "Carcasas", ancho: ancho) }
        return ConsolaBasica.miniatura(d, pintura, ancho: ancho)
    }

    private func reducir(_ r: CGRect, _ k: CGFloat) -> CGRect {
        CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k)
    }

    private func pantallas(_ c: Colocacion, _ k: CGFloat) -> some View {
        ForEach(Array(c.trozos.enumerated()), id: \.offset) { _, t in
            let r = reducir(t.destino, k)
            MuestraPantalla(tactil: !consola.unica && t.origen == consola.forma.abajo)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
        }
    }

    /// La carcasa vertical de GBA y Game Boy: el dibujo entero, con el nombre en la pantalla.
    private func deUnaPantalla(_ d: DibujoCarcasa, _ mini: UIImage, _ t: CGSize) -> some View {
        let e = min(t.width / d.ancho, t.height / d.alto)
        let hueco = d.huecos.first ?? .zero
        return ZStack(alignment: .topLeading) {
            Color(hex: 0x14111E).frame(width: d.ancho * e, height: d.alto * e)
            Image(uiImage: mini).resizable().frame(width: d.ancho * e, height: d.alto * e)
            Text(consola.etiqueta)
                .font(.system(size: max(9, hueco.height * e * 0.3), weight: .heavy, design: .rounded))
                .foregroundStyle(Color(hex: consola.colorEtiqueta))
                .frame(width: hueco.width * e, height: hueco.height * e)
                .offset(x: hueco.minX * e, y: hueco.minY * e)
        }
        .frame(width: t.width, height: t.height)
    }

    private func sinCarcasa(_ k: CGFloat) -> some View {
        let escena = Escena(tamano: vista, seguro: EdgeInsets(), modo: modo, dibujo: nil, cambiadas: cambiadas, forma: consola.forma)
        let sitios = Mandos(zona: escena.mandos, tumbado: tumbado, consola: consola).marcos(en: vista)
        return ZStack(alignment: .topLeading) {
            FondoConsola(color: pintura.color, dibujo: pintura.dibujo, estilo: pintura.estilo, foto: FotoFondo.imagen(pintura.foto))
            pantallas(escena.colocacion, k)
            ForEach(PiezaMando.allCases, id: \.self) { p in
                if let r0 = sitios[p]?.ahora {
                    let r = reducir(r0, k)
                    pieza(p).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                }
            }
        }
    }

    @ViewBuilder
    private func pieza(_ p: PiezaMando) -> some View {
        switch p {
        case .palanca, .cstick: Circle().fill(Tinta.cream)
        case .gatilloL, .gatilloR, .sistema: Capsule().fill(Tinta.cream.opacity(0.7))
        case .cruceta:
            GeometryReader { g in
                ZStack {
                    RoundedRectangle(cornerRadius: 1.5).frame(width: g.size.width, height: g.size.height / 3)
                    RoundedRectangle(cornerRadius: 1.5).frame(width: g.size.width / 3, height: g.size.height)
                }
                .foregroundStyle(Tinta.cream)
            }
        case .diamante:
            GeometryReader { g in
                let lado = g.size.width * 0.34
                let paso = g.size.width * 0.32
                ZStack {
                    Circle().fill(Color(hex: 0xEA7468)).frame(width: lado, height: lado).offset(x: paso)
                    Circle().fill(Color(hex: 0xF6AB2F)).frame(width: lado, height: lado).offset(y: paso)
                    if !consola.unica || consola.conSimbolos {
                        Circle().fill(Color(hex: 0x5AA7E0)).frame(width: lado, height: lado).offset(y: -paso)
                        Circle().fill(Color(hex: 0x85B650)).frame(width: lado, height: lado).offset(x: -paso)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
            }
        }
    }
}
