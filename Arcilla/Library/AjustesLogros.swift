import SwiftUI
import UIKit

/// Ajustes → Logros: la cuenta de RetroAchievements y cómo se ven los logros (RetroAchievementsPreferencesFragment en Android).
struct AjustesLogros: View {
    let colores: ColoresUI
    @AppStorage(CuentaLogros.claveUsuario) private var usuario = ""
    @AppStorage(CuentaLogros.claveDuro) private var duro = false
    @AppStorage(CuentaLogros.clavePresencia) private var presencia = true
    @AppStorage(CuentaLogros.claveRetos) private var retos = true
    @AppStorage(CuentaLogros.claveProgreso) private var progreso = true
    @AppStorage(CuentaLogros.claveMarcas) private var marcas = true
    @State private var saliendo = false

    var body: some View {
        if !usuario.isEmpty, CuentaLogros.abierta {
            TarjetaAjuste("RetroAchievements", colores: colores) {
                Text(String(format: T("Sesión iniciada como %@"), usuario)).font(.system(size: 15, weight: .bold, design: .rounded))
                BotonAjuste("Cerrar sesión", "rectangle.portrait.and.arrow.right") { saliendo = true }
            }
            .confirmationDialog(T("¿Cerrar la sesión de RetroAchievements?"), isPresented: $saliendo, titleVisibility: .visible) {
                Button(T("Cerrar sesión"), role: .destructive) { CuentaLogros.salir() }
            } message: {
                Text(T("No podrás desbloquear logros mientras juegas."))
            }
            interruptor("Modo Hardcore", "Gana el doble de puntos, pero no puedes cargar momentos guardados, rebobinar ni usar trucos mientras juegas.", $duro)
            interruptor("Enseñar a qué juegas", "Permite que otros usuarios de RetroAchievements vean lo que estás jugando.", $presencia)
            interruptor("Mostrar los retos activos", "Muestra un aviso en pantalla mientras se puede conseguir un logro", $retos)
            interruptor("Mostrar el progreso", "Muestra un aviso en pantalla cuando avanzas hacia un logro", $progreso)
            interruptor("Mostrar las clasificaciones", "Muestra un aviso en pantalla durante un intento de clasificación", $marcas)
            Text(T("El modo Hardcore y lo que ven los demás cambian al abrir el siguiente juego."))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(colores.tenue)
        } else {
            TarjetaAjuste("RetroAchievements", "Consigue logros en tus juegos de DS. Hace falta una cuenta gratuita de RetroAchievements.", colores: colores) {
                EntrarLogros(colores: colores)
            }
        }
    }

    private func interruptor(_ titulo: String, _ texto: String, _ valor: Binding<Bool>) -> some View {
        TarjetaAjuste(titulo, texto, colores: colores) { Toggle(T("Activado"), isOn: valor) }
    }
}

/// Usuario y contraseña de RetroAchievements.
struct EntrarLogros: View {
    let colores: ColoresUI
    @State private var usuario = ""
    @State private var contrasena = ""
    @State private var entrando = false
    @State private var error: String?
    @FocusState private var enContrasena: Bool

    private var listo: Bool { !entrando && !usuario.trimmingCharacters(in: .whitespaces).isEmpty && !contrasena.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(T("Nombre de usuario"), text: $usuario)
                .textContentType(.username)
                .submitLabel(.next)
                .onSubmit { enContrasena = true }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .modifier(CampoLogros(colores: colores))
            SecureField(T("Contraseña"), text: $contrasena)
                .textContentType(.password)
                .focused($enContrasena)
                .submitLabel(.go)
                .onSubmit { if listo { entrar() } }
                .modifier(CampoLogros(colores: colores))
            if let error {
                Text(error)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: 0xC4404F))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if entrando {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
            } else {
                BotonAjuste("Iniciar sesión", "person.fill.checkmark", accion: entrar)
                    .disabled(!listo)
                    .opacity(listo ? 1 : 0.5)
            }
            Button {
                if let url = URL(string: "https://retroachievements.org/createaccount.php") { UIApplication.shared.open(url) }
            } label: {
                Text(T("Crear una cuenta")).font(.system(size: 14, weight: .heavy, design: .rounded))
            }
            .buttonStyle(.plain)
            .foregroundStyle(colores.tenue)
        }
    }

    private func entrar() {
        entrando = true
        error = nil
        EmuLogros.entrar(usuario: usuario.trimmingCharacters(in: .whitespaces), contrasena: contrasena) { nombre, llave, fallo in
            entrando = false
            if let nombre, let llave {
                contrasena = ""
                CuentaLogros.entrar(usuario: nombre, llave: llave)
            } else {
                error = T(fallo == .datos ? "El usuario o la contraseña no son correctos." : "No se ha podido conectar con RetroAchievements. Mira si tienes internet.")
            }
        }
    }
}

private struct CampoLogros: ViewModifier {
    let colores: ColoresUI

    func body(content: Content) -> some View {
        content
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(colores.borde.opacity(0.45)))
    }
}
