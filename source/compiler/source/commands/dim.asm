; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		dim.asm
;		Purpose:	DIM command
;		Created:	26th April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;											DIM command
;
; ************************************************************************************************

CommandDIM:
		jsr 	GetNextNonSpace 			; get the first non space character
		jsr 	ExtractVariableName 		; variable name to XY
		phx 								; save name with type bits.
		cpx 	#0 							; is it an array (bit 7 / NSSArray set) ?
		bpl 	_CDScalar 					; no -- DIM of a simple variable, just reserve it.
		jsr 	FindVariable	 			; see if already exist
		bcs 	_CDDimension 				; an array may have several DIMs, or be used above its DIM
		jsr 	CreateArraySlot
_CDDimension:
		phx 								; save the slot address
		phy
		jsr 	OutputIndexGroup 			; the dimensions and how many there are
		.keyword PCD_DIM
		ply
		plx
		pla 								; type bits
		jsr 	WriteArraySlot
		bra 	_CDComma
		;
		;		DIM of a simple variable. Stock BASIC allows this (e.g. DIM A%,B%) and it is
		;		valid on the X16 -- it just forces the variable to exist now instead of on first
		;		use. There is nothing to dimension and no runtime code to emit, so we only reserve
		;		the record. Already exists (used before the DIM) -> leave it, don't redefine-error;
		;		the redefine rule is for arrays, and scalars carry no dimensions to conflict.
		;
_CDScalar:
		jsr 	FindVariable 				; does it already exist ?
		bcs 	_CDScalarDone 				; yes -- nothing to do.
		jsr 	CreateVariableRecord 		; no -- create it
		pla 								; size it by its real type, not the zero FindVariable
		pha 								; leaves behind
		jsr 	AllocateBytesForType 		; and give it storage.
_CDScalarDone:
		pla 								; discard the saved type bits.
		;
_CDComma:
		jsr 	LookNextNonSpace 			; , follows ?
		cmp 	#","
		bne 	_CDExit
		jsr 	GetNext 					; consume comma
		bra 	CommandDIM 					; do another DIM
_CDExit:
		rts

; ************************************************************************************************
;
;		Create the array with the name YX. Its slot is 2 bytes whatever the element type is.
;		Returns YX = the address of the slot.
;
; ************************************************************************************************

CreateArraySlot:
		jsr 	CreateVariableRecord
		lda 	#NSSIFloat+NSSIInt16
		jmp 	AllocateBytesForType

; ************************************************************************************************
;
;		Write <slot>, which follows DIM, ARRAY1 and ARRAY: a read of the variable YX with the type
;		of the elements. A = type bits.
;
; ************************************************************************************************

WriteArraySlot:
		and 	#NSSTypeMask+NSSIInt16
		clc
		jmp 	GetSetVariable

; ************************************************************************************************
;
;									Consume an index group
;
; ************************************************************************************************

;		Compile an index group and push the count word after it. DIM wants this form: the
;		runtime's PCD_DIM always reads a count, however many dimensions were written.
;
OutputIndexGroup:
		jsr 	OutputIndexGroupNC 			; the indices themselves
		lda 	IndexCount
		jsr 	PushIntegerA 				; compile the dimension count.
		rts

; ************************************************************************************************
;
;		The same thing WITHOUT the trailing count word, leaving the tally in IndexCount for the
;		caller to act on. An array REFERENCE uses this: with one index -- which is very nearly
;		all of them -- it emits the fused PCD_ARRAY1 instead, and that keyword knows the count is
;		one, so pushing a word for the runtime to read straight back is pure cost. See
;		GetReferenceTerm in refterm.asm.
;
; ************************************************************************************************

OutputIndexGroupNC:
		stz 	IndexCount 					; count of number of indices.
_OIGNext:
		;
		;		IndexCount is a single global, and CompileExpressionAt0 can recurse right back
		;		into here: A(B(I)) compiles B(I) as the outer subscript, and that inner reference
		;		zeroed this counter and counted its own indices into it. The outer then resumed
		;		from the INNER's tally, so A(B(I)) emitted a two-index access against a
		;		one-dimensional array and died at runtime with BAD ARRAY INDEX. Nested subscripts
		;		are ordinary BASIC, so save the tally across the descent.
		;
		lda 	IndexCount
		pha
		jsr 	CompileExpressionAt0 		; get a dimension
		plx 								; restore our own count -- X is free here, and A is
		stx 	IndexCount 					; the expression type the next lines test
		and 	#NSSTypeMask 				; check it is numeric
		cmp 	#NSSIFloat
		bne 	_OIGType
		inc 	IndexCount 					; bump the counter.
		jsr 	LookNextNonSpace 			; does a , follow ?
		cmp 	#","
		bne 	_OIGCheckEnd
		jsr 	GetNext 					; consume comma
		bra 	_OIGNext 					; get next dimension
_OIGCheckEnd:
		jsr 	CheckNextRParen 			; check and consume )
		rts

_OIGType:
		.error_type
		
		.send code

		.section storage
IndexCount:
		.fill 	1
		.send storage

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
