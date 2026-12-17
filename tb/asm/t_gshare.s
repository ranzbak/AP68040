; AP68040-60 front end: the branch history
; assembled with vasmm68k_mot -Fbin -m68040
;
; Bcc and DBcc are predicted by counters indexed by the branch's address
; and the outcomes of the last conditional branches.  Every case checks the
; architectural result and, through the bench's Bcc/DBcc misprediction
; counter ($F2E4), that a pattern a counter per address cannot follow is
; predicted once learned (the bound leaves the pass's own exit and one
; more):
;   1    a forward branch that alternates
;   2    a loop of trip 4 inside a longer one, by Bcc
;   3    the same by DBRA, trip 3
;   4    two branches that turn together every third pass (66 of 100
;        without the history)
;   5    the alternating branch with a TRAP in every pass: the history is
;        put back after the flush
;   6    ... and with a mispredicted return in every pass (a redirect from
;        EX): the same
;        Cases 1 and 4 also bound D1's redirects ($F2BC): the fetch BTB
;        keeps the entry of a branch that is taken as often as not (one
;        redirect for each time it is not taken, not two)
;   7    a branch taken one pass in four loses its entry at once (two
;        redirects each time it is taken, not three)
;   8    256 branches with pseudo-random directions: the sum only

FAILREG	equ	$F100
DONEREG	equ	$F102
MISP	equ	$F2E4		; Bcc/DBcc mispredicted (bench counter)
D1RED	equ	$F2BC		; D1's redirects (bench counter)
ntrap	equ	$3600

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

; at most \1 redirects by D1 since the pass was learned, else fail \2
chkd1	macro
	cmp.l	#\1,(D1RED).l
	bls.s	.ok\@
	failt	\2
.ok\@:
	endm

; run the pass \1 d6+1 = 200 times to learn, then 100 times counted
learn	macro
	move.w	#199,d6
	bsr	\1
	clr.l	(MISP).l
	clr.l	(D1RED).l
	move.w	#99,d6
	bsr	\1
	endm

	org	0
	dc.l	$3400
	dc.l	start
	rept	30
	dc.l	unexp
	endr
	dc.l	h_trap0		; 32 TRAP #0
	rept	223
	dc.l	unexp
	endr

	org	$400
start:
	move.l	#$0000A040,d0		; DTT1: supervisor data noncachable
	movec	d0,dtt1			; (the bench registers)
	move.l	#$80008000,d0
	movec	d0,cacr
	clr.l	(ntrap).l

	moveq	#0,d0
	moveq	#0,d1
	learn	alt
	chkmp	3,1
	chkd1	60,16
	chkl	d0,300+150,2

	moveq	#0,d0
	learn	trip4
	chkmp	3,3
	chkl	d0,300*4,4

	moveq	#0,d0
	learn	trip3
	chkmp	3,5
	chkl	d0,300*3,6

	moveq	#0,d0
	moveq	#0,d1
	learn	corr
	chkd1	80,17
	chkmp	10,7			; (the first passes' history holds the last exit)
	chkl	d0,100*(1+2),8

	moveq	#0,d0
	moveq	#0,d1
	learn	altt
	chkmp	3,9
	chkl	d0,300+150,10
	cmp.l	#300,(ntrap).l
	beq.s	.o5
	failt	11
.o5:
	moveq	#0,d0
	moveq	#0,d1
	learn	altr
	chkmp	3,12
	chkl	d0,300+150,13

	moveq	#0,d0
	moveq	#0,d1
	learn	rare
	chkd1	60,18
	chkl	d0,300+75,19

	; 256 branches, each taken by a bit of a generator's word: the sum of
	; the ones not taken against the count of clear bits
	moveq	#0,d0			; not taken
	moveq	#0,d3			; clear bits, counted without a branch
	move.l	#$12345678,d1
	moveq	#3,d6
.l7:
	rept	64
	move.l	d1,d2			; x = x * 5 + 1 (mod 2^32), bit 13
	lsl.l	#2,d1
	add.l	d2,d1
	addq.l	#1,d1
	btst	#13,d1
	seq	d2
	neg.b	d2
	ext.w	d2
	ext.l	d2
	add.l	d2,d3
	btst	#13,d1
	bne.s	*+4
	addq.l	#1,d0
	endr
	dbra	d6,.l7
	cmp.l	d0,d3
	beq.s	.o7
	failt	14
.o7:	tst.l	d0
	bne.s	.p7
	failt	15
.p7:
;----------------------------------------------------------------- done
	move.w	#$600D,(DONEREG).l
	bra.s	*

fail_all:
	move.w	d7,(FAILREG).l
	move.w	#$BAD0,(DONEREG).l
	bra.s	*

unexp:
	failt	99

h_trap0:
	addq.l	#1,(ntrap).l
	rte

; 1: taken every other pass
	cnop	0,16
alt:	addq.l	#1,d0
	bchg	#0,d1
	beq.s	.n
	addq.l	#1,d0
.n:	dbra	d6,alt
	rts

; 2: four times round by Bcc
	cnop	0,16
trip4:	moveq	#4,d2
.i:	addq.l	#1,d0
	subq.l	#1,d2
	bne.s	.i
	dbra	d6,trip4
	rts

; 3: three times round by DBRA
	cnop	0,16
trip3:	moveq	#2,d2
.i:	addq.l	#1,d0
	dbra	d2,.i
	dbra	d6,trip3
	rts

; 4: every third pass, decided twice
	cnop	0,16
corr:	addq.l	#1,d1
	cmp.l	#3,d1
	bne.s	.a
	addq.l	#1,d0
.a:	addq.l	#1,d3
	cmp.l	#3,d1
	bne.s	.b
	addq.l	#2,d0
	moveq	#0,d1
.b:	dbra	d6,corr
	rts

; 5: alternating, with an exception between
	cnop	0,16
altt:	addq.l	#1,d0
	trap	#0
	bchg	#0,d1
	beq.s	.n
	addq.l	#1,d0
.n:	dbra	d6,altt
	rts

; 6: alternating, with a return the return stack gets wrong between
	cnop	0,16
altr:	addq.l	#1,d0
	pea	(.r).l
	rts
	nop
.r:	bchg	#0,d1
	beq.s	.n
	addq.l	#1,d0
.n:	dbra	d6,altr
	rts

; 7: taken every fourth pass
	cnop	0,16
rare:	addq.l	#1,d0
	addq.l	#1,d1
	move.l	d1,d2
	and.l	#3,d2
	beq.s	.t
.n:	dbra	d6,rare
	rts
.t:	addq.l	#1,d0
	bra.s	.n
