// Imagen por Vulkan (MoltenVK) para los núcleos que dibujan con la GPU, como Azahar (3DS).
// El núcleo entrega un marco con las dos pantallas apiladas; aquí se recorta cada una y se coloca
// en su sitio de la pantalla del iPhone con dos copias escaladas (vkCmdBlitImage), sin sombreadores.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <CoreGraphics/CGGeometry.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Crea la instancia, la superficie sobre la capa de Metal y el dispositivo (negociado con el núcleo si
/// lo ofrece). Devuelve la interfaz retro_hw_render_interface_vulkan para el núcleo, o NULL si falla.
/// - metalLayer: la CAMetalLayer de la vista de juego.
/// - negotiation: retro_hw_render_context_negotiation_interface_vulkan del núcleo, o NULL.
const void *EmuVulkanCreate(void *metalLayer, const void *negotiation, char *error, size_t errorSize);

/// Dónde va cada pantalla. dst en píxeles de la capa; src en fracciones del marco del núcleo (0…1).
/// Un rectángulo vacío en dst oculta esa pantalla. Se puede llamar desde cualquier hilo.
void EmuVulkanSetScreens(CGRect dstA, CGRect srcA, CGRect dstB, CGRect srcB);

/// La vista ha cambiado de tamaño (por ejemplo, al girar el móvil): se rehace la cadena de imágenes.
void EmuVulkanNeedsResize(void);

/// Antes de cambiar la resolución del núcleo: espera a que la GPU acabe y olvida su última imagen, porque la va a destruir.
/// Solo desde el hilo del núcleo.
void EmuVulkanForgetImage(void);

/// Presenta el marco. newFrame: el núcleo acaba de llamar a set_image (si no, se repite el anterior).
void EmuVulkanPresent(bool newFrame, unsigned width, unsigned height);

/// Libera todo. Llamar después de context_destroy del núcleo.
void EmuVulkanDestroy(void);

#ifdef __cplusplus
}
#endif
