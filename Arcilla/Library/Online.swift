import Network
import SwiftUI

/// El online de DS, con servidores que mantienen los fans (OnlineGuide.kt en Android).
enum Online {
    /// El motor pregunta aquí a dónde conectarse
    static let servidor = "178.62.43.212"

    /// Las opciones del motor de DS
    static let opciones = ["melonds_network_mode": "indirect", "melonds_firmware_wfc_dns": servidor]

    static func responde() async -> Bool {
        let conexion = NWConnection(host: NWEndpoint.Host(servidor), port: 443, using: .tcp)
        defer { conexion.cancel() }
        conexion.start(queue: .global(qos: .userInitiated))
        for _ in 0..<50 {
            switch conexion.state {
            case .ready: return true
            case .failed, .cancelled: return false
            default: break
            }
            guard (try? await Task.sleep(nanoseconds: 100_000_000)) != nil else { return false }
        }
        return false
    }
}

struct PaginaOnline: View {
    let colores: ColoresUI
    /// nil: comprobando
    @State private var responde: Bool?
    @State private var intento = 0

    private static let pasos = [
        "Abre tu juego como siempre. No hay que configurar nada: la consola ya usa el internet de tu móvil.",
        "Entra en la opción online del juego. En Pokémon está en el Centro Pokémon, y en otros juegos se llama CWF de Nintendo. La primera vez, acepta todo lo que te pida.",
        "Para jugar con un amigo, intercambiad vuestras claves de amigo. Los dos tenéis que añadir al otro.",
    ]

    var body: some View {
        HStack(spacing: 12) {
            Text(T("Jugar online")).font(.system(size: 24, weight: .heavy, design: .rounded))
            Spacer(minLength: 0)
            Mascota(postura: responde.map { $0 ? .thumb : .sad } ?? .run).frame(width: 112, height: 96)
        }
        Button {
            Vibracion.toque()
            intento += 1
        } label: {
            HStack(spacing: 12) {
                Circle().fill(Color(hex: responde.map { $0 ? 0x85B650 : 0xF2746A } ?? 0xF6AB2F)).frame(width: 16, height: 16)
                Text(T(estado))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(colores.tarjeta))
            .background(RoundedRectangle(cornerRadius: 16).fill(colores.borde).offset(y: 3))
        }
        .buttonStyle(.plain)
        .disabled(responde != false)
        .task(id: intento) {
            responde = nil
            let bien = await Online.responde()
            if !Task.isCancelled { responde = bien }
        }
        ForEach(Self.pasos.indices, id: \.self) { i in
            HStack(alignment: .top, spacing: 12) {
                NumeroPaso(numero: i + 1)
                Text(T(Self.pasos[i]))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        Text(T("Estos servidores los mantienen fans, gratis, y no tienen relación con Nintendo. A veces pueden fallar, y si usas trucos te pueden bloquear."))
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(colores.tenue)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var estado: String {
        switch responde {
        case nil: "Comprobando la conexión…"
        case true?: "Todo listo. Ya puedes conectarte desde tus juegos"
        case false?: "El servidor no responde. Revisa tu internet y toca para probar otra vez"
        }
    }
}
