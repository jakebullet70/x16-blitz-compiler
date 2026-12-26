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
		bcc 	_CDCreate 					; brand new array -> create its record
		;
		;		The array already has a record. If an earlier reference (before this DIM in source
		;		order) auto-registered it via RegisterImplicitArray, take it over -- tombstone the
		;		implicit entry so the prologue does not also default-dimension it. An array may have
		;		several DIMs. The runtime raises ARRAY REDEFINED when a second one runs.
		;
		jsr 	TakeOverImplicitArray 		; YX = slot address, before and after
		bra 	_CDDimension
_CDCreate:
		jsr 	CreateVariableRecord 		; create the basic variable
		lda 	#NSSIFloat+NSSIInt16 		; the head slot is a pointer, read as an int16 below
		jsr 	AllocateBytesForType 		; allocate memory for it
_CDDimension:
		pla 								; restore type bits
		phy 								; save the address of the basic storage
		phx
		pha
		jsr 	OutputIndexGroup 			; create an index group and generate them, preserving type data
		pla
		and 	#NSSTypeMask+NSSIInt16 		; 2 bit type data
		jsr 	PushIntegerA 				; push that type data out.

		.keyword PCD_DIM 					; call the keyword to dimension the array with this information.

		plx 								; restore address
		ply
		lda 	#NSSIFloat+NSSIInt16 		; pretend it is an int16 reference.
		sec
		jsr 	GetSetVariable 				; store the address in the reference to the array structure.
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
;		Write the call of the implicit-DIM prologue, line $FFFF. It goes at the start of the
;		program and after every CLR, which clears the arrays. The .def entry of CLR is
;		CLR T X:CommandClrCompile N. Returns carry clear, like every generator helper (see
;		gensupport.asm).
;
; ************************************************************************************************

CommandClrCompile:
		lda 	#$FF
		sta 	branchTarget
		sta 	branchTarget+1
		lda 	#PCD_CMD_GOSUB
		jsr 	WriteBranchTo
		clc
		rts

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
refIndexCount: 								; GetReferenceTerm's copy of IndexCount, taken the moment
		.fill 	1 							; the subscripts are compiled and read back after
											; GetSetVariable to pick the array keyword. Held apart
											; from IndexCount so nothing between the two can matter.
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
