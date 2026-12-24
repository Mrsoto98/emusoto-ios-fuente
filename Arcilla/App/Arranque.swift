import SwiftUI

/// Arranque de la consola: la mascota cae en el escenario y aparece el nombre. Un toque lo salta (BootScreen.kt).
struct Arranque: View {
    let estilo: EstiloArte
    let carcasa: ColorCarcasa
    let alAcabar: () -> Void

    @Environment(\.colorScheme) private var esquema
    @State private var caida: CGFloat = 0
    @State private var aplastado: CGFloat = 0
    @State private var titulo: CGFloat = 0
    @State private var opacidad: Double = 1
    @State private var acabado = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // Todo el escenario tiene que verse, también con el móvil de lado
            let suelo = h * (w > h ? 0.84 : estilo.escenario)
            let altoMascota = min(h * 0.4, w * 0.58)
            let colorTexto = esquema == .dark ? Tinta.cream : Tinta.ink

            ZStack {
                Escenario(estilo: estilo, carcasa: carcasa, suelo: suelo)
                Ellipse()
                    .fill(Color.black.opacity(0.22 * caida))
                    .frame(width: altoMascota * (0.35 + 0.4 * caida), height: altoMascota * 0.09)
                    .position(x: w / 2, y: suelo)
                Mascota(postura: .cheer)
                    .frame(height: altoMascota)
                    .scaleEffect(x: 1 + aplastado * 0.12, y: 1 - aplastado * 0.16, anchor: .bottom)
                    .offset(y: (caida - 1) * suelo)
                    .position(x: w / 2, y: suelo - altoMascota / 2)
                VStack(spacing: 2) {
                    Text("emusoto")
                        .font(.system(size: 52, weight: .heavy, design: .rounded))
                    Text("tu consola de bolsillo")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .opacity(0.75)
                }
                .foregroundStyle(colorTexto)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .scaleEffect(0.6 + titulo * 0.4)
                .opacity(Double(min(max(titulo, 0), 1)))
                .frame(width: w, height: max(suelo - altoMascota, 1))
                .position(x: w / 2, y: max(suelo - altoMascota, 1) / 2)
            }
        }
        .ignoresSafeArea()
        .opacity(opacidad)
        .contentShape(Rectangle())
        .onTapGesture { acabar(rapido: true) }
        .task { await animar() }
    }

    private func animar() async {
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.easeIn(duration: 0.34)) { caida = 1 }
        try? await Task.sleep(for: .milliseconds(340))
        withAnimation(.linear(duration: 0.08)) { aplastado = 1 }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { titulo = 1 }
        try? await Task.sleep(for: .milliseconds(80))
        withAnimation(.spring(response: 0.35, dampingFraction: 0.32)) { aplastado = 0 }
        try? await Task.sleep(for: .milliseconds(1100))
        acabar(rapido: false)
    }

    private func acabar(rapido: Bool) {
        guard !acabado else { return }
        acabado = true
        let duracion = rapido ? 0.12 : 0.22
        withAnimation(.easeOut(duration: duracion)) { opacidad = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + duracion) { alAcabar() }
    }
}
