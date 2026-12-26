"""Separa las carcasas en lo que va dentro de la app y lo que se descarga al elegirla. Se pasa antes de `xcodegen generate`.

Uso: python3 scripts/separar_carcasas.py

Los dibujos se quedan juntos en Arcilla/Resources/Carcasas, y ahí es donde se añaden o se cambian. Esto crea Generado/, que no está en git:
  Carcasas/             lo que va dentro: la Clásica, la básica, las miniaturas, «emesoto.es» de cada estilo (nombre/), las medidas y descargas.json (la versión de cada carcasa)
  Descargas/Carcasa-*/  una carpeta por carcasa: dibujos, fondo/, piezas/ y borde/
  descargas.yml         esas carpetas para XcodeGen, cada una con su etiqueta de On-Demand Resources. Las guarda Apple, no van en la app
"""
import hashlib, json, os, shutil

DENTRO = {'base', 'clasica'}
RAIZ = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
ORIGEN = os.path.join(RAIZ, 'Arcilla/Resources/Carcasas')
GENERADO = os.path.join(RAIZ, 'Generado')


def main():
    temas = [t['id'] for t in json.load(open(os.path.join(ORIGEN, 'index.json'), encoding='utf-8'))['themes'] if t['id'] not in DENTRO]
    shutil.rmtree(GENERADO, ignore_errors=True)
    sumas, tamanos = {t: hashlib.sha256() for t in temas}, dict.fromkeys(temas, 0)
    dentro = 0
    for carpeta in ('', 'fondo', 'piezas', 'borde', 'mini', 'base', 'nombre'):
        if not os.path.isdir(os.path.join(ORIGEN, carpeta)):
            continue  # borde/ solo existe si hay algún estilo dibujado con borde
        for archivo in sorted(os.listdir(os.path.join(ORIGEN, carpeta))):
            de = os.path.join(ORIGEN, carpeta, archivo)
            if not os.path.isfile(de):
                continue
            tema = os.path.splitext(archivo)[0].rsplit('-', 1)[-1]
            aparte = carpeta in ('', 'fondo', 'piezas', 'borde') and archivo.endswith('.webp') and tema in sumas
            a = os.path.join(GENERADO, f'Descargas/Carcasa-{tema}' if aparte else 'Carcasas', carpeta, archivo)
            os.makedirs(os.path.dirname(a), exist_ok=True)
            shutil.copyfile(de, a)
            if aparte:
                sumas[tema].update(f'{carpeta}/{archivo}'.encode() + open(de, 'rb').read())
                tamanos[tema] += os.path.getsize(de)
            else:
                dentro += os.path.getsize(de)
    vacios = [t for t in temas if not tamanos[t]]
    if vacios:
        raise SystemExit(f'Estilos sin dibujos: {vacios}')
    with open(os.path.join(GENERADO, 'Carcasas/descargas.json'), 'w', encoding='utf-8') as f:
        json.dump({t: s.hexdigest()[:12] for t, s in sumas.items()}, f)
    with open(os.path.join(GENERADO, 'descargas.yml'), 'w', encoding='utf-8') as f:
        f.write('targets:\n  Arcilla:\n    sources:\n')
        for t in temas:
            f.write(f'      - path: Descargas/Carcasa-{t}\n        type: folder\n        buildPhase: resources\n        resourceTags: [carcasa-{t}]\n')
    print(f'Dentro: {dentro / 1e6:.1f} MB. Aparte: {len(temas)} carcasas, {sum(tamanos.values()) / 1e6:.1f} MB, la mayor de {max(tamanos.values()) / 1e6:.1f} MB')


main()
