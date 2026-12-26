; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		refterm.asm
;		Purpose:	Get reference term
;		Created:	25th April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

; ************************************************************************************************
;
;		On entry, A contains the first character.  Extract the variable name and locate it
;		creating if necessary, returning offset in YX, type in A.
;
; ************************************************************************************************

		.section code

GetReferenceTerm:
		jsr 	ExtractVariableName 		; get name & type info
		cpx 	#0 							; check for array handler
		bmi 	_GRTArray
		phx 								; save type on stack
		jsr 	FindVariable 				; find it
		bcs 	_GRTNoCreate 				; create if required.
		jsr 	CreateVariableRecord 		; create a variable.
		pla 								; the real type back: the allocator sizes from A, and
		pha 								; A arrives from FindVariable as the zero end marker
		jsr 	AllocateBytesForType 		; allocate memory for it
_GRTNoCreate:		
		pla 								; get type back, strip out type information.
		and 	#NSSTypeMask+NSSIInt16
		rts		
	
_GRTArray:
		phx 								; save type information
		jsr 	FindVariable 				; CS: found, slot address in YX. CC: unknown -> YX = name.
		bcs 	_GRTKnown
		jsr 	CreateArraySlot 			; the runtime dimensions it when it is used
_GRTKnown:
		phx
		phy
		jsr 	OutputIndexGroupNC 			; compile the subscripts; IndexCount = how many
		ply
		plx
		lda 	IndexCount
		cmp 	#1
		bne 	_GRTManyIndices
		.keyword PCD_ARRAY1 				; one subscript, and no count
		bra 	_GRTSlot
_GRTManyIndices:
		phx
		phy
		jsr 	PushIntegerA 				; two or more -> PCD_ARRAY reads a count word
		ply
		plx
		.keyword PCD_ARRAY
_GRTSlot:
		pla
		pha
		jsr 	WriteArraySlot
		pla 								; and the type data into A
		and 	#NSSTypeMask+NSSIInt16
		ora 	#$80 						; with the array flag set.
		rts

		.send code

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
