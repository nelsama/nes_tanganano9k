# NES en Tang Nano 9K

Fase 1: nucleo NES (fpganes, GPL) + HDMI 480p + audio PWM + joystick, con un
juego NROM de 16 KB PRG + 8 KB CHR en BSRAM.

- `python tools/ines2hex.py juego.nes`  mete una ROM (mapper 0, 16K+8K)
- `bash tools/build.sh pnr`             bitstream: build/pnr/impl/pnr/nes_top.fs
- `bash sim/run_sys.sh 12 81@6-11`      simula el netlist, imagenes en build/sim
- `python tools/make_sdc.py`            regenera el .sdc (tras build.sh syn)
- `rom/test.s`                          ROM de prueba (ca65/ld65 con rom/test.cfg)

Mando: up 30, down 33, left 34, right 40, A 29, B 35, Start 85, Select 86 (activos en bajo).
Reset = S1. Audio: pines 77/76 con filtro RC.
LEDs: 0 HDMI sincronizado, 1 latido, 2 boton pulsado.
