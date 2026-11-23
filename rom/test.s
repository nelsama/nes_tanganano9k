; Phase 1 test ROM (NROM-128): text, colour bars, pad state, a sprite, sound.
; d-pad moves the sprite, A = square beep, B = noise, Start = triangle.
.segment "HEADER"
  .byte "NES",$1a,1,1,0,0
.segment "ZEROPAGE"
pad:   .res 1
sx:    .res 1
sy:    .res 1
ready: .res 1
frame: .res 1
tmp:   .res 1
oldp:  .res 1
ptr:   .res 2
.segment "CODE"
reset:
  sei
  cld
  ldx #$40
  stx $4017
  ldx #$ff
  txs
  inx
  stx $2000
  stx $2001
  stx $4010
  bit $2002
:  bit $2002
  bpl :-
  lda #0
  tax
:  sta $00,x
  sta $0300,x
  inx
  bne :-
  lda #$f8
:  sta $0200,x
  inx
  bne :-
:  bit $2002
  bpl :-
  ; palette
  lda #$3f
  ldx #$00
  jsr setaddr
:  lda pal,x
  sta $2007
  inx
  cpx #32
  bne :-
  ; clear name table + attributes
  lda #$20
  ldx #0
  jsr setaddr
  lda #0
  ldx #4
  tay
:  sta $2007
  iny
  bne :-
  dex
  bne :-
  ; text records: addr_hi, addr_lo, chars..., 0 ; addr_hi = 0 ends
  lda #<text
  sta ptr
  lda #>text
  sta ptr+1
  ldy #0
rec:
  jsr next
  beq bars
  tax
  jsr next
  stx $2006
  sta $2006
:  jsr next
  beq rec
  sta $2007
  jmp :-
bars:
  ; rows 16..19: solid tiles 1 2 3
  lda #$22
  ldx #$00
  jsr setaddr
  ldx #128
  ldy #0
:  lda tiles,y
  sta $2007
  iny
  cpy #4
  bne :+
  ldy #0
:  dex
  bne :--
  ; attribute row for rows 16..19
  lda #$23
  ldx #$e0
  jsr setaddr
  ldy #0
:  lda attr,y
  sta $2007
  iny
  cpy #8
  bne :-
  lda #120
  sta sx
  sta sy
  lda #$0f
  sta $4015
  lda #$80
  sta $2000
main:
  lda ready
  beq main
  lda #0
  sta ready
  jsr readpad
  lsr a            ; pad in A: bit 0 right, 1 left, 2 down, 3 up
  bcc :+
  inc sx
:  lsr a
  bcc :+
  dec sx
:  lsr a
  bcc :+
  inc sy
:  lsr a
  bcc :+
  dec sy
:
  lda sy
  sta $0200
  sta $0204
  clc
  adc #8
  sta $0208
  sta $020c
  lda sx
  sta $0203
  sta $020b
  clc
  adc #8
  sta $0207
  sta $020f
  lda #4
  sta $0201
  sta $0205
  sta $0209
  sta $020d
  lda #0
  sta $0202
  lda #$40
  sta $0206
  lda #$80
  sta $020a
  lda #$c0
  sta $020e
  ; sound only when the pad changes
  lda pad
  cmp oldp
  beq main
  sta oldp
  asl a            ; A
  ldx #$b0
  bcc :+
  ldx #$bf
:  stx $4000
  ldx #$08
  stx $4001
  ldx #253         ; 440 Hz
  stx $4002
  ldx #0
  stx $4003
  asl a            ; B
  ldx #$30
  bcc :+
  ldx #$3f
:  stx $400c
  ldx #$05
  stx $400e
  ldx #$00
  stx $400f
  asl a            ; Select
  asl a            ; Start
  ldx #$80
  bcc :+
  ldx #$ff
:  stx $4008
  ldx #253
  stx $400a
  ldx #0
  stx $400b
  jmp main

setaddr:
  sta $2006
  stx $2006
  rts

next:              ; A = byte, Z set when 0; keeps X
  lda (ptr),y
  iny
  bne :+
  inc ptr+1
:  cmp #0
  rts

readpad:
  lda #1
  sta $4016
  lda #0
  sta $4016
  ldx #8
:  lda $4016
  lsr a
  rol pad
  dex
  bne :-
  lda pad
  rts

nmi:
  pha
  txa
  pha
  lda #0
  sta $2003
  lda #2
  sta $4014
  ; pad bits (A B Select Start U D L R), row 10 column 17
  lda #$21
  ldx #$51
  jsr setaddr
  lda pad
  sta tmp
  ldx #8
:  lda #'0'
  asl tmp
  adc #0
  sta $2007
  dex
  bne :-
  ; frame counter, hex, row 12 column 17
  inc frame
  lda #$21
  ldx #$91
  jsr setaddr
  lda frame
  lsr a
  lsr a
  lsr a
  lsr a
  jsr hex
  lda frame
  and #15
  jsr hex
  lda #0
  sta $2005
  sta $2005
  lda #$80
  sta $2000
  lda #$1e
  sta $2001
  inc ready
  pla
  tax
  pla
irq:
  rti
hex:
  cmp #10
  bcc :+
  adc #6           ; carry set: +7
:  adc #'0'
  sta $2007
  rts

pal:
  .byte $0f,$16,$27,$30, $0f,$1a,$2a,$30, $0f,$12,$21,$30, $0f,$14,$24,$38
  .byte $0f,$16,$27,$30, $0f,$1a,$2a,$30, $0f,$12,$21,$30, $0f,$14,$24,$38
tiles:
  .byte 0,1,2,3
attr:
  .byte $00,$00,$55,$55,$aa,$aa,$ff,$ff
text:
  .byte $20,$86,"TANG NANO 9K  NES TEST",0
  .byte $20,$c8,"FASE 1 NROM BSRAM",0
  .byte $21,$24,"PAD          ABsSUDLR",0
  .byte $21,$84,"FRAME",0
  .byte $22,$c4,"A BEEP   B NOISE",0
  .byte $22,$e4,"START TRIANGLE",0
  .byte 0
.segment "VECTORS"
  .word nmi, reset, irq
.segment "CHARS"
  .incbin "test.chr"
