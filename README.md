# NES en Tang Nano 9K con cartucho SD

Nucleo NES (fpganes, GPL), HDMI 480p con audio 48 kHz, audio PWM, juegos .nes desde la SD.

- SD: FAT32 (SDHC), los .nes en cualquier carpeta.
- Menu: arriba/abajo elige, A o Start abre, B vuelve, izq/der cambia de pagina.
- S2: volver al menu. S1: reset.
- `bash menu/build.sh`      recompila el menu (cc65)
- `python menu/test_fat.py` prueba el FAT32 y el cargador en el PC (gcc)

Mando: up 30, down 33, left 34, right 40, A 35, B 29, Start 85, Select 86.
Audio: pines 77/76 con filtro RC. SD: pines 36-39.
LEDs: 0 NES sincronizado al HDMI, 1 latido, 2 boton, 3 menu, 4 cargando.
sim/run_sys.sh era para la fase 1 (sin PSRAM); ya no aplica.
