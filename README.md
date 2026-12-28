# NES en Tang Nano 9K con cartucho SD

Nucleo NES (fpganes, GPL), HDMI 480p con audio 48 kHz, audio PWM, juegos .nes desde la SD.

- SD: FAT32 (SDHC), los .nes en cualquier carpeta.
- Menu: arriba/abajo elige, A o Start abre, B vuelve, izq/der cambia de pagina.
- S2: volver al menu. S1: reset.
- Partidas (juegos con bateria): crear una vez `NES_SAVES.DAT` en la raiz de la SD
  con `py tools/crear_saves.py E:\` (2 MB, hasta 256 juegos de 8 KB). Al
  lanzar el juego se carga su partida; **se guarda al volver al menu con S2**
  (sale "SAVING..."). Si se apaga sin pulsar S2, se pierde lo jugado desde
  la ultima vez. Si el menu dice "NO NES_SAVES.DAT", falta o esta fragmentado.
- `bash menu/build.sh`      recompila el menu (cc65)
- `python menu/test_fat.py` prueba el FAT32 y el cargador en el PC (gcc)

Mando Sega Genesis (3 o 6 botones) en un DB9: up 30, down 33, left 34, right 40,
patilla 6 en 29, patilla 9 en 35, SELECT (patilla 7) en 41, 5 V en la 5.
C = A, B = B, Start = START, A = SELECT. Mantener X vuelve al menu (igual que
S2). Mantener Y + Z, o S2, 2 segundos sale del core: la FPGA arranca de nuevo
desde la flash interna (X, Y y Z, solo mandos de 6 botones). Un joystick Atari sigue
sirviendo (fuego 35 = A, 29 = B). START y SELECT tambien en los pines 85 y 86.
Audio: pines 77/76 con filtro RC. SD: pines 36-39.
LEDs: 0 NES sincronizado al HDMI, 1 latido, 2 boton, 3 menu, 4 cargando.
sim/run_sys.sh era para la fase 1 (sin PSRAM); ya no aplica.
