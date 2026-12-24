"""Hace las miniaturas de las carcasas, que van siempre dentro de la app para poder elegirlas antes de descargarlas.

Uso: python3 scripts/miniaturas.py [<familia-estilo> ...]      (sin nada: todas). Hay que pasarlo al añadir o cambiar una carcasa.
"""
import os, sys
from concurrent.futures import ProcessPoolExecutor

from PIL import Image

CARPETA = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../Arcilla/Resources/Carcasas')
LADO = 384

os.makedirs(os.path.join(CARPETA, 'mini'), exist_ok=True)
hacer = []
for archivo in sorted(os.listdir(CARPETA)):
    nombre, tipo = os.path.splitext(archivo)
    # La Clásica y la básica van enteras en la app
    if tipo != '.webp' or nombre.rsplit('-', 1)[-1] in ('base', 'clasica') or (sys.argv[1:] and nombre not in sys.argv[1:]):
        continue
    hacer.append(archivo)


def mini(archivo):
    imagen = Image.open(os.path.join(CARPETA, archivo)).convert('RGBA')
    imagen.thumbnail((LADO, LADO), Image.LANCZOS)
    destino = os.path.join(CARPETA, 'mini', archivo)
    imagen.save(destino, quality=78, method=6)
    return os.path.getsize(destino)


if __name__ == "__main__":
    with ProcessPoolExecutor() as grupo:
        print(f"{sum(grupo.map(mini, hacer, chunksize=8)) / 1e6:.1f} MB")
