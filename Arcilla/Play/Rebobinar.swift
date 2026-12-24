import SwiftUI
import UIKit

/// «Rebobinar»: los momentos que la app guarda sola cada pocos segundos, con su foto (RewindPanel en Android).
/// Se toca uno y el juego vuelve a ese momento.
struct PanelRebobinar: View {
    let alElegir: (EmuMomento) -> Void
    let alVolver: () -> Void
    @AppStorage(Preferencias.rebobinar) private var activo = true
    @State private var momentos: [EmuMomento] = []

    var body: some View {
        PanelJuego(titulo: "Rebobinar", alto: momentos.isEmpty ? nil : 520, alVolver: alVolver) { colores in
            if !activo {
                PanelVacio(postura: .doubt, texto: "Vuelve unos segundos atrás cuando algo salga mal. Gasta más memoria y batería.", colores: colores) {
                    BotonAmbar(texto: "Activar") {
                        activo = true
                        EmuCore.shared.rebobinarActivo = true
                    }
                }
            } else if momentos.isEmpty {
                PanelVacio(postura: .run, texto: "Aún no hay adónde volver. Juega unos segundos y vuelve a entrar.", colores: colores) { EmptyView() }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                        ForEach(momentos, id: \.self) { m in tarjeta(m, colores) }
                    }
                }
            }
        }
        .onAppear { momentos = EmuCore.shared.momentosRebobinar() }
    }

    private func tarjeta(_ m: EmuMomento, _ colores: ColoresUI) -> some View {
        let segundos = max(1, Int(-m.fecha.timeIntervalSinceNow.rounded()))
        return Button {
            Vibracion.toque()
            alElegir(m)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Color(hex: 0x14111E)
                    if let imagen = m.imagen {
                        Image(decorative: imagen, scale: 1).resizable().interpolation(.none).scaledToFit()
                    }
                }
                .frame(height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(String(format: T("Hace %d s"), segundos))
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
            }
            .padding(8)
            .tarjetaArcilla(colores)
        }
        .buttonStyle(.plain)
    }
}
