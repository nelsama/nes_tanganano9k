#!/usr/bin/env python3
"""crear_saves.py UNIDAD_O_CARPETA : crea NES_SAVES.DAT (las partidas guardadas).

    py tools/crear_saves.py E:\\

El menú guarda la RAM con batería de los juegos (8 KB cada uno, hasta 256
juegos) dentro de este archivo, sin crear ni agrandar archivos: sólo escribe
sus sectores. Por eso tiene que existir, estar en la raíz de la SD y ocupar
clústeres seguidos (lo normal al copiarlo a una SD con sitio libre; si el
menú dice "NO NES_SAVES.DAT", borrarlo y volver a crearlo, o desfragmentar).

No sobrescribe un NES_SAVES.DAT que ya exista (se perderían las partidas).
"""
import os
import sys

SLOTS, IDX, SEC = 256, 2, 16
TAM = (IDX + SLOTS * SEC) * 512          # 2.098.176 bytes

if len(sys.argv) != 2:
    sys.exit(__doc__)
ruta = os.path.join(sys.argv[1], "NES_SAVES.DAT")
if os.path.exists(ruta):
    sys.exit("%s ya existe: no se toca (tiene las partidas)" % ruta)
with open(ruta, "wb") as f:
    f.write(bytes(TAM))
print("creado %s (%d bytes)" % (ruta, TAM))
