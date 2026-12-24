"""Icono de la app (1024x1024, sin transparencia) a partir de arte/icono.png del repositorio de Android.

Uso: python3 tools/hacer_icono.py <ruta de icono.png> <raíz de este repositorio>
"""
import sys
from pathlib import Path

from PIL import Image

N = 1024
# Caja de la consola en icono.png y su alto como parte del lado: igual que en mkicono.py de Android.
CAJA = (257, 72, 995, 1117)
ALTO = 0.92

arte = Image.open(sys.argv[1]).convert("RGB")
lado = (CAJA[3] - CAJA[1]) / ALTO
x = (CAJA[0] + CAJA[2] - lado) / 2
y = (CAJA[1] + CAJA[3] - lado) / 2
icono = arte.resize((N, N), Image.LANCZOS, box=(x, y, x + lado, y + lado))
icono.save(Path(sys.argv[2]) / "Arcilla/Assets.xcassets/AppIcon.appiconset/icono-1024.png")
