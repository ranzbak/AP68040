; AP68040: the side-band instruction-cache invalidation (xinv) of a system
; with no bus snooping -- the Minimig bridge, rtl/soc/ap68040_minimig.sv,
; which keeps the 68040 the only bus master and lets code from chip RAM
; into the instruction cache.  The system presents a line address on xinv
; for every write it sees that may hit code: the chipset's DMA (a poke
; here), and the processor's own bus writes (its self-snoop, presented as
; TS is asserted).  The line leaves the instruction cache as a snooped
; write's does (MC68040UM table 4-3), and code the front end fetched from
; it is fetched again -- for a self-snoop, everything after the storing
; instruction, so a store into code followed at once by a call of it runs
; the new code without CINV/CPUSH (more than the 68040 promises, 4.5).
; assembled with vasmm68k_mot -Fbin -m68040
;
; The bench ($F2F0-$F2FC, tb_ap68040.sv):
;   $F2FC word  bit 0 self-snoop, bit 1 a poke drives xinv, bit 2 a poke
;               writes four lines $10 apart on consecutive clocks, bits
;               15:8 the clocks a poke waits before it lands
;   $F2F4 long  poke data;  $F2F0 long  poke address (memory = the data)
; The data cache is off (CACR.DE = 0): every store is a bus write, as a
; store to chip RAM is behind the bridge (TCI).
;
;   1  a poke without xinv: the cached line still runs (so it IS cached)
;   2  a poke with xinv, ten times: the new code runs each time (the
;      program synchronizes with the DMA first, NOP: a snoop drops only
;      what the front end has not passed AG with)
;   3  four pokes on consecutive clocks (more than the queue holds): all
;      four routines run their new code
;   4  a store into a cached routine, then at once a call of it, ten
;      times (the BTB predicts the call, the old line is fetched ahead)
;   5  the same through MOVEM.L (the store is not the instruction's last
;      uop)
;   6  the same with a word store into the routine's second instruction
;      and a DBRA loop calling it: every iteration sees its own value
;   7  the same with a DMA invalidation queued just ahead of the store's
;      own (the poke lands 0..31 clocks late, one delay per iteration):
;      the store's runs after its bus write is done, and the store must
;      wait for it at WB (the DMU holds it) -- as it must for a line fill
;      that holds the queue (the fetch takes no invalidation in one)
;   8  reset: a line cached, memory changed behind it, the bench resets
;      the processor; with the instruction cache enabled again and no
;      CINV, the old line runs (the 68040, 4.1-4.2) -- or with RST_ICINV
;      (the bench's $F2E8 bit 1) the new code

FAILREG	equ	$F100
DONEREG	equ	$F102
XIADDR	equ	$F2F0
XIDATA	equ	$F2F4
XICTL	equ	$F2FC
STUB	equ	$5000		; far from the code below: no SMC redirect
STUB2	equ	$5400
STUB4	equ	$5800		; four routines, $10 apart
STUB8	equ	$5C00
HALTCNT	equ	$F15A		; resets so far
TRESET	equ	$F168		; reset the processor this many clocks later
OPTS	equ	$F2E8		; the core's options: bit 1 RST_ICINV

failt	macro
	move.w	#\1,d7
	bra	fail_all
	endm

; poke \1 = long \2, then NOP: the program synchronizes with the DMA's
; end before it runs the code (as it would poll the chipset)
poke	macro
	move.l	#\2,(XIDATA).l
	move.l	#\1,(XIADDR).l
	nop
	endm

; call \1, D0 must be \2
call	macro
	moveq	#0,d0
	jsr	(\1).l
	cmp.l	#\2,d0
	beq.s	.k\@
	failt	\3
.k\@:
	endm

	org	0
	dc.l	$3400
	dc.l	start
	rept	254
	dc.l	unexp
	endr

	org	$400
start:
	move.w	(HALTCNT).l,d0
	bne	phase1
	move.l	#$00008000,d0	; IE only: stores go to the bus
	movec	d0,cacr
	move.l	#$70014E75,(STUB).l	; moveq #1,d0 ; rts
	move.l	#$70014E75,(STUB2).l
	move.l	#$70114E75,(STUB4).l
	move.l	#$70124E75,(STUB4+$10).l
	move.l	#$70134E75,(STUB4+$20).l
	move.l	#$70144E75,(STUB4+$30).l
	cinva	ic

;--------------------------------------------- 1 a poke without xinv
	call	STUB,1,1
	move.w	#0,(XICTL).l
	poke	STUB,$70024E75
	call	STUB,1,1		; the cached copy still runs
	call	STUB,1,1

;------------------------------------------------ 2 a poke with xinv
	move.w	#2,(XICTL).l
	moveq	#9,d5
	move.l	#$70204E75,d1
.l2:	move.l	d1,(XIDATA).l
	move.l	#STUB,(XIADDR).l
	nop
	moveq	#0,d0
	jsr	(STUB).l
	bsr	expect
	bne	.f2
	add.l	#$00010000,d1
	dbra	d5,.l2
	bra.s	.t3
.f2:	failt	2

;------------------------------------- 3 four pokes on consecutive clocks
.t3:	call	STUB4,$11,3
	call	STUB4+$10,$12,3
	call	STUB4+$20,$13,3
	call	STUB4+$30,$14,3
	move.w	#6,(XICTL).l
	poke	STUB4,$70314E75
	call	STUB4,$31,3
	call	STUB4+$10,$31,3
	call	STUB4+$20,$31,3
	call	STUB4+$30,$31,3

;------------------------------------- 4 a store, then a call at once
	move.w	#1,(XICTL).l
	call	STUB2,1,4
	moveq	#9,d5
	move.l	#$70404E75,d1
.l4:	move.l	d1,(STUB2).l
	moveq	#0,d0
	jsr	(STUB2).l
	bsr	expect
	bne	.f4
	add.l	#$00010000,d1
	dbra	d5,.l4
	bra.s	.t5
.f4:	failt	4

;------------------------------------------------- 5 the same, MOVEM.L
.t5:	moveq	#9,d5
	move.l	#$70504E75,d1
	move.l	#$4AFC4AFC,d3
.l5:	movem.l	d1/d3,(STUB2).l
	moveq	#0,d0
	jsr	(STUB2).l
	bsr	expect
	bne	.f5
	add.l	#$00010000,d1
	dbra	d5,.l5
	bra.s	.t6
.f5:	failt	5

;---------------------- 6 a word store into the second instruction, DBRA
; STUB2: moveq #0,d0 ; addi.w #n,d0 ; rts -- the store rewrites n
.t6:	move.l	#$70000640,(STUB2).l
	move.l	#$00004E75,(STUB2+4).l
	moveq	#19,d5
	moveq	#0,d6
.l6:	addq.w	#1,d6
	move.w	d6,(STUB2+4).l
	jsr	(STUB2).l
	cmp.w	d6,d0
	bne.s	.f6
	dbra	d5,.l6
	bra.s	.t7
.f6:	failt	6

;------------------------- 7 the store waits for the invalidation queue
.t7:	move.l	#$4E714E71,(XIDATA).l	; (the poke: NOPs at $6000)
	moveq	#31,d5
	move.l	#$70004E75,d1
	move.w	#3,d6			; self-snoop, pokes snoop, no delay
.l7:	move.w	d6,(XICTL).l
	add.w	#$0100,d6		; (the next one a clock later)
	move.l	#$6000,(XIADDR).l	; the poke's invalidation, then
	move.l	d1,(STUB2).l		; ... the store's, behind it
	moveq	#0,d0
	jsr	(STUB2).l
	bsr	expect
	bne	.f7
	add.l	#$00010000,d1
	dbra	d5,.l7
	bra	.t8
.f7:	failt	7

;------------------------------------------------------------- 8 reset
.t8:	move.w	#0,(XICTL).l		; nothing invalidates now
	move.l	#$70014E75,(STUB8).l
	cinva	ic
	call	STUB8,1,8
	move.l	#$70084E75,(STUB8).l	; memory changes under the line
	call	STUB8,1,8		; (the line is cached)
	move.w	#40,(TRESET).l
	bra.s	*

phase1:
	move.l	#$00008000,d0		; the cache on again, no CINV
	movec	d0,cacr
	moveq	#0,d0
	jsr	(STUB8).l
	moveq	#1,d1			; the old line ...
	btst	#1,(OPTS+3).l
	beq.s	.p1
	moveq	#8,d1			; ... or with RST_ICINV the new code
.p1:	cmp.l	d1,d0
	beq	done
	failt	8

done:
	move.w	#0,(XICTL).l
	move.w	#$600D,(DONEREG).l
	bra.s	*

fail_all:
	move.w	#0,(XICTL).l
	move.w	d7,(FAILREG).l
	move.w	#$BAD0,(DONEREG).l
	bra.s	*

; D0 must be the immediate of the MOVEQ in D1's upper word (Z set if so)
expect:
	move.l	d1,d2
	swap	d2
	ext.w	d2
	ext.l	d2
	cmp.l	d2,d0
	rts

unexp:
	failt	99
