"""Quita estilos de carcasa de la app.

Uso: python -I quitar-carcasas.py <raíz del repositorio> <estilo> [<estilo> ...]      (por ejemplo: . mario mew)

Borra sus dibujos, miniaturas, fondos y botones, y sus entradas de carcasas/*.json y botones.json. Quien tuviera puesto uno de ellos
pasa a la Clásica, y los juegos que lo tenían solo para ellos, a la carcasa de su consola.
Después hay que quitarlos de las listas de estilos del código (ConsoleCases.kt en Android, Pantallas3DS.swift en iPhone), añadirlos a
QUITADAS en arte/scripts/mkbotones.py y, en Android, pasar arte/scripts/empaquetar-carcasas.py.
Vale para los repositorios de Android y de iPhone.
"""
import json, os, sys


def main(root, chosen):
    folders = [folder for folder, _, _ in os.walk(root) if os.path.basename(folder).lower() == 'carcasas' and '/build/' not in folder.replace(os.sep, '/') + '/']
    index = next(os.path.join(f, 'index.json') for f in folders if os.path.exists(os.path.join(f, 'index.json')))
    data = json.load(open(index, encoding='utf-8'))
    marked = {theme['id'] for theme in data['themes']} & set(chosen)
    removed = 0
    for folder in folders:
        for path, _, files in os.walk(folder):
            for file in files:
                if file.endswith('.webp') and file[:-5].rsplit('-', 1)[-1] in marked:
                    os.remove(os.path.join(path, file))
                    removed += 1
    data['themes'] = [theme for theme in data['themes'] if theme['id'] not in marked]
    data['cases'] = [case for case in data['cases'] if case['theme'] not in marked]
    json.dump(data, open(index, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
    # Los centros de las crucetas y las palancas, con una carcasa por línea
    for name in ('crucetas.json', 'palancas.json'):
        file = os.path.join(os.path.dirname(index), name)
        if not os.path.exists(file):
            continue
        places = json.load(open(file, encoding='utf-8'))
        kept = [f'{json.dumps(key)}: {json.dumps(value)}' for key, value in places.items() if key.rsplit('-', 1)[-1] not in marked]
        if len(kept) < len(places):
            open(file, 'w', encoding='utf-8').write('{\n' + ',\n'.join(kept) + '\n}\n')
    # Los botones de la app a juego con cada una
    for folder, _, files in os.walk(root):
        if os.path.basename(folder).lower() != 'botones' or 'botones.json' not in files or '/build/' in folder.replace(os.sep, '/') + '/':
            continue
        file = os.path.join(folder, 'botones.json')
        buttons = json.load(open(file, encoding='utf-8'))
        for theme in marked & set(buttons['cases']):
            del buttons['cases'][theme]
            os.remove(os.path.join(folder, theme + '.webp'))
            removed += 1
        json.dump(buttons, open(file, 'w', encoding='utf-8'), separators=(',', ':'))
    print('Quitados', len(marked), 'estilos y', removed, 'ficheros')


main(sys.argv[1], sys.argv[2:])
