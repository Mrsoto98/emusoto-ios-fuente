#!/usr/bin/env python3
"""Comprueba que un motor (.dylib para iPhone) es como lo pide la App Store.

Apple lo mira al subir la app, cuando ya se ha compilado todo (error 90125). Aquí se ve antes.
Uso: comprobar_motor.py <archivo>   (sale con error si no vale)
"""
import struct
import sys

PAGINA = 16384
MH_DYLIB = 6
LC_SEGMENT_64 = 0x19
LC_VERSION_MIN_IPHONEOS = 0x25
LC_ENCRYPTION_INFO_64 = 0x2C
LC_BUILD_VERSION = 0x32
PLATAFORMA_IOS = 2


def fallos(datos):
    magia, _, _, tipo, cuantas, _, _, _ = struct.unpack_from("<8I", datos)
    if magia != 0xFEEDFACF:
        return ["no es un binario de 64 bits de una sola arquitectura"]
    lista = []
    if tipo != MH_DYLIB:
        lista.append(f"es de tipo {tipo} y Apple solo acepta el 6 (MH_DYLIB)")
    plataforma = cifrado = texto = None
    sitio = 32
    for _ in range(cuantas):
        orden, tam = struct.unpack_from("<2I", datos, sitio)
        if orden == LC_BUILD_VERSION:
            plataforma = struct.unpack_from("<I", datos, sitio + 8)[0]
        elif orden == LC_VERSION_MIN_IPHONEOS:
            plataforma = PLATAFORMA_IOS
        elif orden == LC_ENCRYPTION_INFO_64:
            cifrado = struct.unpack_from("<3I", datos, sitio + 8)
        elif orden == LC_SEGMENT_64 and datos[sitio + 8:sitio + 24].rstrip(b"\0") == b"__TEXT":
            texto = struct.unpack_from("<Q", datos, sitio + 48)[0]
        sitio += tam
    if plataforma != PLATAFORMA_IOS:
        lista.append(f"es para la plataforma {plataforma} y tiene que ser para iPhone (2)")
    if cifrado is None:
        lista.append("no tiene LC_ENCRYPTION_INFO_64")
    else:
        inicio, tam, cifrador = cifrado
        if cifrador or not inicio or not tam or inicio % PAGINA or tam % PAGINA or inicio + tam > (texto or 0):
            lista.append(f"LC_ENCRYPTION_INFO_64 no vale: cryptoff {inicio}, cryptsize {tam}, cryptid {cifrador}, __TEXT {texto}")
    return lista


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as archivo:
        malos = fallos(archivo.read())
    for malo in malos:
        print(f"{sys.argv[1]}: {malo}")
    if malos:
        sys.exit(1)
    print(f"{sys.argv[1]}: vale para la App Store")
