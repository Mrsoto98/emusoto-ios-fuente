# Parches de los motores

## azahar-2127.1.1-salas.patch (3DS)

El motor de 3DS ya no se descarga hecho: `scripts/compilar_azahar.sh` baja el código de Azahar 2127.1.1, le aplica estos parches y lo compila en Codemagic, con las mismas opciones que usa Azahar para su versión de iPhone.

Es el mismo cambio que `patches/azahar-2127.1-salas.patch` de Android. Si cambia uno, hay que cambiar el otro: las dos apps juegan en la misma sala. Qué hace:

- Añade cuatro funciones para «Jugar juntos»: `emusoto_room_create`, `emusoto_room_join`, `emusoto_room_leave` y `emusoto_room_members`. Las busca `EmuCore.m`. Si no están, la app funciona igual, pero no deja crear salas de 3DS.
- La sala admite nombres de 1 a 40 bytes, con acentos.
- Salir de una sala a la que no se llegó a entrar ya no cierra la app, y los paquetes salen antes (2 ms de espera en vez de 16).
- Corrige `GetApplicationData`: devolvía basura en parte del tamaño.

## azahar-2127.1.1-paradas.patch (3DS)

Quita las paradas del juego cuando sale un efecto nuevo. Va encima del de las salas. Hace lo mismo que `patches/azahar-2127.1-paradas.patch` de Android, pero el código es otro: Android dibuja con OpenGL y el iPhone con Vulkan (MoltenVK).

- Añade la opción `citra_async_shader_compilation`, que Azahar ya tenía por dentro pero no ofrecía en esta versión. `EmuCore.m` la activa. Lo que usa un efecto nuevo no se dibuja hasta que está listo, salvo los dibujos de 6 vértices o menos, que esperan y pasan delante en la cola.
- No usa `VK_EXT_pipeline_creation_cache_control` en MoltenVK. Azahar pregunta con ella si un efecto ya está hecho, pero MoltenVK 1.4.2 lo compila en ese momento o espera a los otros hilos, y paraba el juego.
- El programa de vértices se identifica por su código y no por toda la memoria de shaders, restos incluidos. Así no se prepara otra vez el mismo efecto.
- El hilo que manda los dibujos a la gráfica tiene la misma prioridad que el del juego.

El parche de Dynarmic de Android no hace falta: en iPhone no se usa, porque Apple no deja generar código.

La primera vez que se abre cada juego con este motor, la caché de efectos guardada se convierte y tarda algo más.

## azahar-2127.1.1-reloj.patch (3DS)

Añade `emusoto_clock_sync`, que pone el reloj de la consola a la hora del iPhone. Azahar solo mira la hora al abrir el juego y el reloj se atrasaba lo que durase cada pausa. La llama `EmuReloj.c`. Antes se corregía en la memoria del motor oficial, y al compilarlo nosotros dejó de funcionar. Si no está, el juego funciona igual, pero el reloj se atrasa.

## azahar-2127.1.1-trucos.patch (3DS)

Es el mismo que `patches/azahar-2127.1-trucos.patch` de Android. Azahar sabe usar trucos (Gateway y Action Replay), pero su motor libretro tenía vacías las funciones que los reciben.

## azahar-2127.1.1-guardar.patch (3DS)

Es el mismo que `patches/azahar-2127.1-guardar.patch` de Android. Un momento de 3DS son unos 300 MB sin comprimir. El motor los copiaba varias veces, más de 1 GB, y los comprimía con un solo hilo. Ahora los escribe una vez y los comprime con varios. Así da tiempo a guardar cuando se deja la app, antes de que iOS la cierre. Los momentos de antes siguen valiendo.

## azahar-2127.1.1-partidas.patch (3DS)

Es el mismo que `patches/azahar-2127.1-partidas.patch` de Android. Arregla tres cosas:

- Un momento guardaba la ruta completa de la carpeta de las partidas, e iOS cambia esa carpeta cada vez que se actualiza la app. Al seguir un momento de antes de actualizar, el juego no podía leer ni guardar su partida. Ahora la ruta se adapta a la carpeta actual, también en los momentos que ya estaban guardados.
- Un juego que se cierra solo (algunos lo hacen si no pueden guardar) dejaba la pantalla muerta, y ese estado se guardaba al salir. Ahora el juego empieza de nuevo.
- Un truco con una condición dentro de un bucle que acaba en `D2000000` podía parar el juego para siempre. Además, cada carga de un momento añadía una pasada más de los trucos.

## azahar-2127.1.1-camara.patch (3DS)

Hace lo mismo que `patches/azahar-2127.1-camara.patch` de Android; solo cambia dónde encaja en `CMakeLists.txt`. Añade `emusoto_camera_image`, que pone lo que ven las cámaras de la consola hasta que llega otra imagen. La llama `EmuCore.m`. Una imagen de la galería se ve entera, con blanco alrededor y nunca del revés, para que se puedan leer los códigos QR. La cámara del iPhone lo llena todo. Va encima de los demás.

## Comprobaciones y caché

Apple rechaza la app (error 90125) si a un motor le falta `LC_ENCRYPTION_INFO`. `scripts/comprobar_motor.py` lo mira en los cuatro motores antes de compilar la app, y `compilar_azahar.sh` lo prueba con una biblioteca mínima antes de compilar Azahar.

La primera compilación tarda bastante más. Después se guarda en la caché de Codemagic y solo se repite si cambia algún parche, la versión de Azahar o el propio script. Cada flujo tiene su caché, y solo se guarda si la compilación entera termina bien.

La sala de DS no necesita parche: la lleva la app (`EmuSala.cpp` y `localroom.cpp`, este último igual al de Android).

## melonDS-hd.patch y melonds-ds-1.4.0-hd.patch (DS)

El motor de DS tampoco se descarga hecho: `scripts/compilar_melonds.sh` baja melonDS DS 1.4.0 y su melonDS, les aplica estos parches y los compila en Codemagic. Tiene su propia caché, con las mismas reglas que la de 3DS.

En Android el 3D en HD lo dibuja la gráfica con OpenGL. En iPhone OpenGL está retirado, así que aquí lo dibuja el procesador:

- El dibujo de siempre sigue igual, a la resolución de la DS: es el que ven las capturas del juego. Con ×1 la imagen sale idéntica, píxel a píxel.
- Desde ×2, `GPU_SoftHD.cpp` vuelve a dibujar los mismos polígonos a más resolución en hasta cuatro hilos aparte y los pone entre las capas 2D de cada línea.
- La opción es `melonds_software_resolution` (de 1 a 4) y se puede cambiar jugando. La imagen pasa a medir 256×384 por esas veces.
- Los juegos con 3D en las dos pantallas a la vez se quedan a la resolución normal: dibujan una en cada imagen y enseñan una captura de la otra, y si no, las dos parpadearían.
- El motor no cambia los dibujos 2D. Los redibuja la app después, sobre la imagen ya terminada, con «Mejorar los dibujos» (`EmuFiltroDibujosDS` en `EmuFiltros.c`, el mismo filtro que HdShader en Android). Las texturas del 3D no se suavizan en iPhone.
