; AP68040-60: an FPU store that ends in an exception and takes a page fault
; assembled with vasmm68k_mot -Fbin -m68040
;
; FMOVE.X of a denormal number writes nothing and takes the unsupported
; data type exception (vector 55) after the instruction.  Here its
; destination crosses into an invalid page: the access error comes first,
; and its stack frame must be written although the instruction's own stores
; are suppressed.  The handler maps the page, RTE runs the store again, and
; vector 55 follows with the operand's address.  Both ways round: the
; invalid page is the operand's last long word's, then its first one's.

FAILREG	equ	$F100
DONEREG	equ	$F102
PAGE8	equ	$4420			; the descriptors of $8000 and $9000
PAGE9	equ	$4424

failt	macro
	move.w	#\1,d7
	bra	fail_all
	endm

	org	0
	dc.l	$3400,start,h_aerr
	rept	52
	dc.l	unexp
	endr
	dc.l	h_unsup			; vector 55
	rept	200
	dc.l	unexp
	endr

	org	$400
start:
	move.w	#$2700,sr
	moveq	#0,d0
	movec	d0,cacr
	movec	d0,tc
	lea	($4400).l,a0		; 4K pages, the first 256K one to one
	moveq	#63,d1
.t:	move.l	d0,d2
	lsl.l	#8,d2
	lsl.l	#4,d2
	addq.l	#3,d2
	move.l	d2,(a0)+
	addq.l	#1,d0
	dbra	d1,.t
	move.l	#$4203,($4000).l
	move.l	#$4403,($4200).l
	move.l	#$4000,d0
	movec	d0,srp
	movec	d0,urp
	move.l	#$8000,d0
	movec	d0,tc
	pflusha
	fmove.l	#0,fpcr
	fmovem.x (denorm).l,fp1

	move.l	#$9000,(PAGE9).l	; the last long word's page
	moveq	#0,d4			; access errors
	moveq	#0,d5			; unsupported data types
	bsr	one
	move.l	#$8000,(PAGE8).l	; the first one's
	bsr	one

	move.w	#$600D,(DONEREG).l
	bra.s	*

one:	moveq	#0,d4
	moveq	#0,d5
	moveq	#-1,d0
	move.l	d0,d1
	lea	($8FF8).l,a0
	pflusha
	fmove.x	fp1,(a0)+
	fnop
	cmp.l	#$9004,a0
	beq.s	.a
	failt	1
.a:	cmp.w	#1,d4
	beq.s	.b
	failt	2
.b:	cmp.w	#1,d5
	beq.s	.c
	failt	3
.c:	tst.l	($8FF8).l		; (nothing was written)
	bne.s	.d
	tst.l	($9000).l
	beq.s	.e
.d:	failt	4
.e:	rts

h_aerr:	addq.w	#1,d4
	move.l	a0,d6			; the restart's registers: not moved yet
	cmp.l	#$8FF8,d6
	beq.s	.a
	failt	5
.a:	move.w	6(sp),d6
	cmp.w	#$7008,d6
	beq.s	.b
	failt	6
.b:	cmp.w	#3,d4
	bcs.s	.c
	failt	7
.c:	move.l	#$8003,(PAGE8).l
	move.l	#$9003,(PAGE9).l
	pflusha
	rte

h_unsup:
	addq.w	#1,d5
	move.w	6(sp),d6
	cmp.w	#$30DC,d6
	beq.s	.a
	failt	8
.a:	cmp.l	#$8FF8,8(sp)
	beq.s	.b
	failt	9
.b:	fsave	-(sp)
	move.b	1(sp),d6		; (drop the frame, leave the FPU idle)
	and.w	#$FF,d6
	lea	4(sp,d6.w),sp
	move.l	#$41000000,-(sp)
	frestore (sp)+
	rte

unexp:	move.w	6(sp),d7
fail_all:
	move.w	d7,(FAILREG).l
	move.w	#$BAD0,(DONEREG).l
	bra.s	*

	cnop	0,4
denorm:	dc.l	$00000000,$00000001,$00000000
