; startup of the menu (16 KB at $C000, no interrupts)
.export _exit, __STARTUP__ : absolute = 1
.import _main, zerobss, __STACKTOP__
.importzp sp
.segment "STARTUP"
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
  stx $4015
  txa
:  sta $00,x
  inx
  bne :-
  lda #<__STACKTOP__
  sta sp
  lda #>__STACKTOP__
  sta sp+1
  jsr zerobss
  jsr _main
_exit:
  jmp _exit
irq:
  rti
.segment "VECTORS"
  .word irq, reset, irq
