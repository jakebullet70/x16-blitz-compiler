; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		array.asm
;		Purpose:	Convert an array index reference to a physical address
;		Created:	27th April 2023
;		Reviewed: 	No
;		Author : 	Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section 	code

; ************************************************************************************************
;
;						<i1> ARRAY1 <slot>							one subscript
;						<i1> <i2> <i3> <icount> ARRAY <slot>		two or more
;
;		<slot> is the opcode that reads the array's variable, with the element type in it. It is
;		not executed. ArraySlot reads the address out of it, and DIMArray reads the type.
;
;		A slot that holds 0 is an array without a DIM so far. _ACCreate dimensions it to 0..10
;		in each dimension and starts the command again.
;
; ************************************************************************************************

ArrayConvert1: ;; [array1]
		.entercmd
		lda 	#1 							; one subscript, and no count on the stack
		bra 	ACFindSlot

ArrayConvert: ;; [array]
		.entercmd
		lda 	NSMantissa0,x 				; the count is a constant the compiler pushed
		dex
ACFindSlot:
		sta 	zTemp2 						; count of indices to follow
		jsr 	ArraySlot
		beq 	_ACCreate
		phy
		lda 	zTemp1+1 					; offset to real address. Carry is clear.
		adc 	variableStartPage
		sta 	zTemp1+1
		txa 								; X = the first index
		sec
		sbc 	zTemp2
		tax
		inx
		phx 								; its place takes the result
		bra 	ACIndexLoop
		;
		;		Dimension the array: 10 for each index, above the stack in use.
		;
_ACCreate:
		lda 	zTemp2
		pha
		phx
		sta 	zTemp1
_ACCNext:
		inx
		lda 	#10
		sta 	NSMantissa0,x
		stz 	NSMantissa1,x
		stz 	NSExponent,x
		stz 	NSStatus,x
		dec 	zTemp1
		bne 	_ACCNext
		phy
		jsr 	DIMArray
		ply
		dey 								; back to the start of <slot>
		dey
		plx
		pla
		bra 	ACFindSlot
		;
		;		The loop for following down the indices.
		;
ACIndexLoop:
		;
		;		GetInteger16Bit opens with .floatinteger, which IS jsr FloatIntegerPart, so the
		;		explicit call that used to stand here ran it twice on every index of every array
		;		access in the program. The second call could only ever take the do-nothing path:
		;		the first leaves NSExponent zero, which is the test FloatIntegerPart exits on. So
		;		it bought nothing and cost jsr+pha+lda+beq+pla+rts = 26 cycles an index.
		;
		jsr 	GetInteger16Bit 			; truncate to integer and fetch the index => zTemp0
		ldy 	#1 							; compare against the index count.
		lda 	zTemp0
		cmp 	(zTemp1)
		lda 	zTemp0+1
		sbc 	(zTemp1),y
		bcs 	_ACBadIndex 				; index error.
		dec 	zTemp2 						; decrement count, if zero, then innermost level
		beq 	_ACInnerLevel
		;
		;		Follow down a level
		;
		ldy 	#2 							; check sub index.
		lda 	(zTemp1),y
		bpl 	_ACBadIndex

		asl 	zTemp0 						; double the index and add it to the base address
		rol 	zTemp0+1 					
		clc
		lda		zTemp0
		adc 	zTemp1
		sta 	zTemp0	
		lda		zTemp0+1
		adc 	zTemp1+1
		sta 	zTemp0+1
		;
		;		Follow the link address and set up zTemp1 one level down.
		;
		ldy 	#3 							; we offset by 3 because 3 at entry, now get the address
		lda 	(zTemp0),y 					; into zTemp1 as a real address, not offset
		sta 	zTemp1
		iny
		lda 	(zTemp0),y
		clc
		adc 	variableStartPage
		sta 	zTemp1+1
		inx 								; next index
		bra 	ACIndexLoop
		;
		;		Reached the innermost level.
		;
_ACInnerLevel:
		;
		;		Check it is an inner level, and get the type
		;
		ldy 	#2
		lda 	(zTemp1),y
		bmi 	_ACBadIndex 				; it has sub arrays, so bad index.
		and 	#NSSTypeMask+NSSIInt16 		; check if it is an iFloat
		cmp 	#NSSIFloat
		bne 	_ACNotFloat
		;
		;		x2 or x6 depending on type.
		;
		lda 	zTemp0+1 					; double and add zTemp0 (x3)
		pha
		lda 	zTemp0

		asl 	zTemp0 						; x 2
		rol 	zTemp0+1

		clc 								; add back x 3
		adc 	zTemp0
		sta 	zTemp0
		pla
		adc 	zTemp0+1
		sta 	zTemp0+1
_ACNotFloat:
		asl 	zTemp0 						; x 2 or x 6 depending. 
		rol 	zTemp0+1
		;
		;		Add 3 , the prefix of the array structure
		;
		clc
		lda 	zTemp0
		adc 	#3
		sta 	zTemp0
		bcc 	_ACNoCarry
		inc 	zTemp0+1
_ACNoCarry:		
		;
		;		Add the base address of the array, making it back into an offset.
		;	
		plx 								; X points to first slot of array parameters
		clc
		lda 	zTemp0
		adc 	zTemp1
		sta 	NSMantissa0,x
		lda 	zTemp0+1
		adc 	zTemp1+1
		sec 	
		sbc 	variableStartPage
		sta 	NSMantissa1,x
		stz 	NSMantissa2,x
		stz 	NSMantissa3,x
		stz 	NSStatus,x
		stz 	NSExponent,x
		ply 	 							; restore code pointer

		.exitcmd

_ACBadIndex:
		plx 								; drop the saved parameter slot index, and
		ply 	 							; RESTORE THE CODE POINTER, exactly as the normal exit
											; above does. Every branch here (the two in the index
											; loop and the sub-array check) still has the entry
											; phy/phx on the stack, and Y is whatever the bounds
											; compare last left it -- 1. The error report prints
											; codePtr+Y, so without this the "@ $xxxx" was a fixed
											; meaningless address ($0002, or $FFFB when an implicit
											; array shifts things) no matter which line the bad
											; subscript was on, and GPC.ERR could only answer
											; "before the first mapped line". Same trap, and same
											; fix, as LoadSaveError in x16/commands/loadsave.asm.
		.error_index

		.send 	code
		
; ************************************************************************************************
;
;									Changes and Updates
;
; ************************************************************************************************
;
;		Date			Notes
;		==== 			=====
;
; ************************************************************************************************
