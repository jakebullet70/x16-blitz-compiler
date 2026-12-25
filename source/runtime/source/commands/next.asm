; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		next.asm
;		Purpose:	NEXT command
;		Created:	20th April 2023
;		Reviewed: 	No
;		Author : 	Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section 	code

; ************************************************************************************************
;
;										<RefAddr|$FFFF> NEXT
;
; ************************************************************************************************

CommandXNext: ;; [next]
		.entercmd
_CNRetry:
		;
		;		A well-nested loop has its FOR frame ALREADY ON TOP, so StackFindFrame spends
		;		34 cycles an iteration finding what is under its nose: jsr, sta requiredFrame,
		;		load, two compares, rts. Ten cycles of guard skip it.
		;
		;		Behaviourally identical, not a shortcut with a caveat: requiredFrame is written
		;		and read ONLY inside StackFindFrame (nothing else in the runtime touches it), so
		;		not writing it is unobservable; A is dead here (FixUpY preserves it and the next
		;		instruction is an lda); and Y is untouched, because this is the 65C02's zp
		;		INDIRECT mode, not indirect-indexed. Any other byte on top -- a $E4 GOSUB frame,
		;		or the $FF fail marker that raises NEXT WITHOUT FOR -- falls through to the
		;		general path exactly as before, so error addresses do not move.
		;
		lda 	(runtimeStackPtr) 			; FOR frame already on top?
		cmp 	#FRAME_FOR
		beq 	_CNFrameOnTop 				; yes -- skip the search
		lda 	#FRAME_FOR 					; find the FOR
		jsr 	StackFindFrame
_CNFrameOnTop:
		jsr 	FixUpY 						; so we can use Y
		;
		;		Index variable check ?
		;
		lda 	NSMantissa0,x 				; check no index variable, both are $FF
		and 	NSMantissa1,x
		cmp 	#$FF
		beq 	_CNNoIndexVariable

		lda 	NSMantissa0,x
		ldy 	#5
		cmp 	(runtimeStackPtr),y
		bne 	_CNNIndexFail
		lda 	NSMantissa1,x
		iny
		cmp 	(runtimeStackPtr),y
		beq 	_CNNoIndexVariable
_CNNIndexFail:		
		ldy 	#0 							; so we don't fix up Y again !
		jsr 	StackCloseFrame 			; close this frame
		bra 	_CNRetry


_CNNoIndexVariable:
		dex

		ldy 	#4 							; check for optimised NEXT
		lda 	(runtimeStackPtr),y
		and 	#$40	 					; bit 6
		bne 	_CNOptimisedNext
		;
		;		Increment the index, overwrite index reference with index value
		;		
		ldy 	#5 							; copy address to zTemp0
		lda 	(runtimeStackPtr),y
		sta 	zTemp0
		iny
		lda 	(runtimeStackPtr),y
		clc 
		adc 	variableStartPage 			; point to variable page.
		sta 	zTemp0+1
_CNGeneralNext:
		lda 	zTemp0 						; save for write back
		pha
		lda 	zTemp0+1
		pha
		jsr 	ReadFloatZTemp0Sub 			; read current index onto stack.
		;		
		ldy 	#7  						; read step onto stack +1
		inx 
		jsr 	CopyOffsetYToTOS 			
		;
		jsr 	FloatAdd

		pla 								; restore address
		sta 	zTemp0+1
		pla
		sta 	zTemp0
		jsr 	WriteFloatZTemp0Sub			; write float.
		;
		;		Now check against terminal value
		;
		inx  								; recover written
		inx 								; load offset
		ldy 	#13
		jsr 	CopyOffsetYToTOS
		jsr 	FloatCompare 				; and compare the floats.
		dex 								; throw result (in NSMantissa0+1)

		;
		;		Exit iff sign(compare(index,limit)) == sign(step), where sign(0) = 0. That is a
		;		THREE-way test. Branching on the step's sign BIT alone only gives two cases and
		;		drops a ZERO step into the ascending path, so it exited the moment index > limit
		;		-- i.e. immediately. A zero step is neither ascending nor descending: it must
		;		exit ONLY on exact equality, which is what makes
		;
		;			FOR I=0 TO -1 STEP 0 ... NEXT
		;
		;		work -- a real idiom that loops until the body itself sets I to the limit.
		;		(FloatCompare returns 0 equal, 1 greater, $FF less.)
		;
		ldy 	#7 							; is the step zero ? test its mantissa, as FloatIsZero
		lda 	(runtimeStackPtr),y 		; does -- a zero mantissa is zero whatever the exponent.
		iny
		ora 	(runtimeStackPtr),y
		iny
		ora 	(runtimeStackPtr),y
		iny
		ora 	(runtimeStackPtr),y
		beq 	_CNZeroStep

		ldy 	#12 						; get the sign of the step.
		lda 	(runtimeStackPtr),y
		bmi 	_CNDownStep
		;
		lda 	NSMantissa0+1,x 			; get comparator
		cmp 	#1 							; gone higher
		beq 	_CNExitFor 					; if so exit the loop
		bra 	_CNLoopBack

_CNZeroStep:
		lda 	NSMantissa0+1,x 			; zero step: exit only on EXACT equality.
		beq 	_CNExitFor
		bra 	_CNLoopBack

_CNDownStep:
		lda 	NSMantissa0+1,x 			; get comparator
		cmp 	#255 						; gone lower
		beq 	_CNExitFor
		;
		; 		Here to loop back. The body may start in the middle of a line, past its new.line,
		;		so the temporary strings of this pass are given back here.
		;
_CNLoopBack:
		.resetStringSystem
		jsr 	StackLoadCurrentPosition 	; loop back
		ldy 	#0
		.exitcmd
		;
		; 		Here to exit out.
		;
_CNExitFor:						
		jsr 	StackCloseFrame 			; remove the frame and exit
		ldy 	#0
		.exitcmd
;
; 		Optimised next code.
;
_CNOptimisedNext:
		ldy 	#5 							; copy address to zTemp0, save for write back
		lda 	(runtimeStackPtr),y
		sta 	zTemp0
		iny
		lda 	(runtimeStackPtr),y
		clc 
		adc 	variableStartPage 			; point to variable page.
		sta 	zTemp0+1
		;
		;		The body may have stored a fraction or a negative number in the index. Then the
		;		status (offset 5) or the exponent (offset 4) is not zero.
		;
		dey
		lda 	(zTemp0),y
		dey
		ora 	(zTemp0),y
		bne 	_CNGeneralNext
		;
		;		Add the step. The carry is all that goes on into the next byte. It never leaves the
		;		top byte, because the index is a positive 31 bit integer and the step one byte.
		;
		ldy 	#7 							; STEP value
		lda 	(runtimeStackPtr),y
		ldy 	#$FF
		clc		
_CNOIncrement:
		iny
		adc 	(zTemp0),y
		sta 	(zTemp0),y
		lda 	#0
		bcs 	_CNOIncrement
		;
		;		Calculate terminal - value, when this goes -ve loop over.
		;
		ldy 	#13
		lda 	(runtimeStackPtr),y 		; byte 0
		cmp 	(zTemp0)
		iny
		lda 	(runtimeStackPtr),y 		; byte 1
		ldy 	#1
		sbc 	(zTemp0),y
		ldy 	#15
		lda 	(runtimeStackPtr),y 		; byte 2
		ldy 	#2
		sbc 	(zTemp0),y
		ldy 	#16
		lda 	(runtimeStackPtr),y 		; byte 3
		ldy 	#3
		sbc 	(zTemp0),y
		bcc	 	_CNExitFor
		bra 	_CNLoopBack

; ************************************************************************************************
;
;								Copy Stack frame offset Y to TOS
;
; ************************************************************************************************

CopyOffsetYToTOS:
		lda 	(runtimeStackPtr),y
		sta 	NSMantissa0,x
		iny
		lda 	(runtimeStackPtr),y
		sta 	NSMantissa1,x
		iny
		lda 	(runtimeStackPtr),y
		sta 	NSMantissa2,x
		iny
		lda 	(runtimeStackPtr),y
		sta 	NSMantissa3,x
		iny
		lda 	(runtimeStackPtr),y
		sta 	NSExponent,x
		iny
		lda 	(runtimeStackPtr),y
		sta 	NSStatus,x
		rts

		.exitcmd	

		.send 	code
		
; ************************************************************************************************
;
;									Changes and Updates
;
; ************************************************************************************************
;
;		Date			Notes
;		==== 			=====
;		23/06/23 		Does a search rather than a check. If the index variable match fails,
; 						keeps closing frames until it finds the right one, copying MS Basic standard.
;
; ************************************************************************************************
