; AP68040-60 front end: JMP and JSR through a register
; assembled with vasmm68k_mot -Fbin -m68040
;
; The fetch BTB predicts JMP/JSR (An), d16(An), d8(An,Xn) and d8(PC,Xn) at
; the target EX resolved last time.  Every case checks the architectural
; result; those with a fixed target also check, through the bench's
; counter of mispredicted computed transfers ($F2B8), that none is
; mispredicted once learned:
;   1    JSR d16(A6) to a jump table entry JMP abs.L (an AmigaOS library
;        call), and the RTS behind it
;   2    JSR (A0), JMP (A0)
;   3    JSR d8(A0,D3.L), JMP d8(PC,D3.W)
;   4    the target changes on every call: the sum
;   5    the target changes once: relearned after one misprediction
;   6    JSR through a memory indirect (full format) mode, never predicted:
;        the sum, and the surrounding returns
;   7    a learned JMP (A0) whose address then holds the middle of a longer
;        instruction (code rewritten, CPUSHA): the flag is inside it
;   8    a learned JMP (A0) sent to an odd address: an address error, its
;        frame PC the instruction's + 2, the address with A0 cleared
;   9    a learned JSR (A0) sent to an odd address: the push undone
;  10    the instruction at the target depends on the one before the jump,
;        and pairs with it: the sum
;  11    traced (T0) JSR (A0): one trace a call, and one a return

FAILREG	equ	$F100
DONEREG	equ	$F102
MISP	equ	$F2B8		; JMP/JSR <register>, RTS mispredicted
CODE	equ	$6000		; rewritten code (test 7)
naerr	equ	$3600		; address errors taken
aepc	equ	$3604		; ... the last one's frame PC
aead	equ	$3608		; ... and address
aesp	equ	$360C		; ... the stack pointer before its frame
aecont	equ	$3610		; where the handler goes on
ntrace	equ	$3614		; traces taken

failt	macro
	move.w	#\1,d7
	bra	fail_all
	endm

chkl	macro
	cmp.l	#\2,\1
	beq.s	.ok\@
	failt	\3
.ok\@:
	endm

; at most \1 mispredicted since MISP was cleared, else fail \2
chkmp	macro
	cmp.l	#\1,(MISP).l
	bls.s	.ok\@
	failt	\2
.ok\@:
	endm

	org	0
	dc.l	$3400
	dc.l	start
	dc.l	unexp
	dc.l	h_aerr		; 3 address error
	rept	5
	dc.l	unexp
	endr
	dc.l	h_trace		; 9 trace
	rept	246
	dc.l	unexp
	endr

	org	$400
start:
	move.l	#$0000A040,d0		; DTT1: supervisor data noncachable
	movec	d0,dtt1			; (the bench registers)
	move.l	#$80008000,d0
	movec	d0,cacr
	clr.l	(naerr).l
	clr.l	(ntrace).l

;---------------------------------------------- 1 a library call
	lea	(libbase).l,a6
	moveq	#0,d0
	moveq	#3,d6
	bsr	t1loop
	clr.l	(MISP).l
	moveq	#39,d6
	bsr	t1loop
	chkmp	0,1
	chkl	d0,44*(3+5),2
	bra	t2

t1loop:	jsr	-30(a6)
	jsr	-36(a6)
	dbra	d6,t1loop
	rts
fn3:	addq.l	#3,d0
	rts
fn5:	addq.l	#5,d0
	rts
	dc.w	$4EF9,fn5>>16,fn5&$FFFF		; -36
	dc.w	$4EF9,fn3>>16,fn3&$FFFF		; -30
	ds.b	24
libbase:

;---------------------------------------------- 2 (An)
t2:	lea	(fn3).l,a0
	lea	(.j2).l,a1
	moveq	#0,d0
	moveq	#3,d6
	moveq	#1,d5
.l2:	jsr	(a0)
	jmp	(a1)
	failt	3
.j2:	addq.l	#1,d0
	dbra	d6,.l2
	tst.l	d5
	beq.s	.e2
	moveq	#0,d5
	clr.l	(MISP).l
	moveq	#39,d6
	bra.s	.l2
.e2:	chkmp	0,4
	chkl	d0,44*4,5

;---------------------------------------------- 3 indexed
	lea	(fn3-$20).l,a0
	moveq	#$10,d3
	moveq	#0,d0
	moveq	#3,d6
	moveq	#1,d5
.l3:	jsr	$10(a0,d3.l)
	jmp	.t3(pc,d3.w)
.t3:	dcb.w	8,$4AFC			; ILLEGAL: $10 bytes past it
.j3:	addq.l	#1,d0
	dbra	d6,.l3
	tst.l	d5
	beq.s	.e3
	moveq	#0,d5
	clr.l	(MISP).l
	moveq	#39,d6
	bra.s	.l3
.e3:	chkmp	0,6
	chkl	d0,44*4,7

;---------------------------------------------- 4 a new target every call
	lea	(fn3).l,a0
	lea	(fn5).l,a1
	moveq	#0,d0
	moveq	#39,d6
.l4:	exg	a0,a1
	jsr	(a0)
	jsr	(a1)
	jsr	(a0)
	dbra	d6,.l4
	chkl	d0,20*(5+3+5)+20*(3+5+3),8

;---------------------------------------------- 5 the target changes once
	lea	(fn3).l,a0
	moveq	#0,d0
	moveq	#39,d6
.l5:	jsr	(a0)
	cmp.w	#20,d6
	bne.s	.n5
	lea	(fn5).l,a0
	clr.l	(MISP).l
.n5:	dbra	d6,.l5
	chkmp	1,9
	chkl	d0,20*3+20*5,10

;---------------------------------------------- 6 memory indirect
	lea	(.p6).l,a0
	moveq	#0,d0
	moveq	#19,d6
.l6:	jsr	([a0])
	jsr	([0.w,a0],0.w)
	jsr	(fn5).l
	dbra	d6,.l6
	chkl	d0,20*(3+3+5),11
	bra.s	t7
	cnop	0,4
.p6:	dc.l	fn3

;---------------------------------------------- 7 a stale entry
t7:	lea	(CODE).l,a2
	lea	(CODE+6).l,a0
	move.w	#$4E71,(a2)		; CODE:   nop
	move.w	#$4ED0,2(a2)		; CODE+2: jmp (a0)
	move.w	#$4AFC,4(a2)		;         illegal (skipped)
	move.w	#$7002,6(a2)		; CODE+6: moveq #2,d0
	move.w	#$4E75,8(a2)		;         rts
	cpusha	bc
	moveq	#20,d6
.l7:	moveq	#0,d0
	jsr	(CODE).l
	dbra	d6,.l7
	chkl	d0,2,12
	move.w	#$203C,(a2)		; CODE: move.l #$4ED04444,d0
	move.w	#$4444,4(a2)
	move.w	#$4E75,6(a2)		;       rts
	cpusha	bc
	moveq	#0,d0
	jsr	(CODE).l
	chkl	d0,$4ED04444,13

;---------------------------------------------- 8 JMP to an odd address
	lea	(.j8).l,a0
	moveq	#0,d0
	moveq	#9,d6
.l8:	move.l	a0,a1
	tst.w	d6
	bne.s	.x8
	move.l	#.c8,(aecont).l
	lea	(.j8+1).l,a1
.x8:	jmp	(a1)
	failt	14
.j8:	addq.l	#1,d0
	dbra	d6,.l8
	failt	15
.c8:	chkl	d0,9,16
	cmp.l	#.x8+2,(aepc).l
	beq.s	.o8
	failt	17
.o8:	cmp.l	#.j8,(aead).l
	beq.s	.p8
	failt	18
.p8:	cmp.l	#1,(naerr).l
	beq.s	t9
	failt	19

;---------------------------------------------- 9 JSR to an odd address
t9:	lea	(fn3).l,a0
	moveq	#0,d0
	moveq	#9,d6
	move.l	a7,a3
.l9:	tst.w	d6
	bne.s	.x9
	move.l	#.c9,(aecont).l
	addq.l	#1,a0
.x9:	jsr	(a0)
	dbra	d6,.l9
	failt	20
.c9:	chkl	d0,27,21
	cmp.l	(aesp).l,a3
	beq.s	.o9
	failt	22
.o9:	cmp.l	#2,(naerr).l
	beq.s	t10
	failt	23

;---------------------------------------------- 10 pairs across the jump
t10:	lea	(.j10).l,a0
	lea	(.k10).l,a1
	moveq	#0,d0
	moveq	#1,d1
	moveq	#0,d2
	moveq	#39,d6
.l10:	add.l	d1,d0
	jmp	(a0)
	failt	24
.k10:	addq.l	#1,d2
	dbra	d6,.l10
	bra.s	.e10
	cnop	0,4
.j10:	add.l	d0,d2
	add.l	d1,d2
	jmp	(a1)
	failt	25
.e10:	chkl	d2,820+40+40,26

;---------------------------------------------- 11 traced
	lea	(fn3).l,a0
	moveq	#0,d0
	moveq	#9,d6
.l11:	move.w	#$6700,sr		; T0: trace on a change of flow
	jsr	(a0)
	move.w	#$2700,sr
	dbra	d6,.l11
	chkl	d0,30,27
	move.l	(ntrace).l,d1
	divul.l	#10,d2:d1		; the same number on every pass
	chkl	d2,0,28
	cmp.l	#2,d1			; the call and the return at least
	bcc.s	.o11
	failt	29
.o11:
;----------------------------------------------------------------- done
	move.w	#$600D,(DONEREG).l
	bra.s	*

fail_all:
	move.w	d7,(FAILREG).l
	move.w	#$BAD0,(DONEREG).l
	bra.s	*

unexp:
	failt	99

h_aerr:	addq.l	#1,(naerr).l
	move.l	2(sp),(aepc).l
	move.l	8(sp),(aead).l
	lea	12(sp),sp
	move.l	sp,(aesp).l
	move.l	(aecont).l,a4
	jmp	(a4)

h_trace:
	addq.l	#1,(ntrace).l
	rte
