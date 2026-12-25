; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		deffn.asm
;		Purpose:	Def Fn command
;		Created:	29th April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;										DEF FN
;
; ************************************************************************************************

CommandDEF: 		
		;
		;		Jump over the body. Pass one writes down where the body ends, as it does for a
		;		GP.IF alternative, and pass two reads it. A DEF is not a structure, so the count
		;		dead code removal compares is moved on as well.
		;
		jsr 	BlockAltOpen
		inc 	dcStartAlts
		lda 	blockAlt
		sta 	defEnd
		lda 	blockAlt+1
		sta 	defEnd+1
		lda 	passNumber
		bne 	_CDJump
		lda 	#PCD_CMD_GOTO
		jsr 	WriteCodeByte
		jsr 	IfWritePlaceholder
		bra 	_CDJumpDone
_CDJump:
		jsr 	BlockAltRead
		lda 	#PCD_CMD_GOTO
		jsr 	WriteBranchToAddress
_CDJumpDone:
		;
		;	 	Check FN keyword
		;
		lda 	#C64_FN
		jsr 	CheckNextA
		;
		;		Identify FNxx(
		;
		jsr 	GetNextNonSpace				; get variable name w/type must be array e.g. DEF FNx(a)
		jsr 	ExtractVariableName 
		txa
		bpl 	_CDError
		;
		txa 								; convert to a function reference - bit 7:0 clear bit 7:1 set
		and 	#$7F
		tax
		tya
		ora 	#$80
		tay
		;
		;		Create the FNxx( record and give it the address.
		;
		jsr 	FindVariable				; does it already exist ?
		bcs 	_CDUsed
		jsr 	CreateVariableRecord 		; create the record for it & put the data in it.
		jsr 	SetVariableRecordToCodePosition
		bra 	_CDPlaced
		;
		;		It exists. Bit 7 of the type byte says that only calls above this line made it. YX is
		;		then the alternative they wait on, and it lands here. The line is retained, because
		;		pass zero has no edge from those calls.
		;
_CDUsed:
		asl 	a
		bcc 	_CDError 					; a second DEF FN of the same name
		stx 	blockAlt
		sty 	blockAlt+1
		jsr 	SetVariableRecordToCodePosition
		jsr 	BlockAltHere
		lda 	#1
		sta 	dcRetain
_CDPlaced:
		;
		;		Get the address to update.
		;
		jsr 	GetNextNonSpace
		jsr 	GetReferenceTerm 			; get var ref, not array
		cmp 	#0
		bmi 	_CDError 	
		sta 	defType 					; save type		
		stx 	defVariable 				; save var ref 
		sty 	defVariable+1
		and 	#NSSString 					; only numbers.
		bne 	_CDError
		jsr 	CheckNextRParen 			; check )
		lda 	#C64_EQUAL
		jsr 	CheckNextA 					; check =
		;	
		;		Now generate the code.
		;
		clc 								; if this is DEF FNxx(A), read A
		jsr 	CDReadWriteVariable
		.keyword PCD_SWAP 					; old A 2nd, new A 1st
		sec
		jsr 	CDReadWriteVariable 		; A is now updated
		jsr 	CompileExpressionAt0 		; the actual body of the function.
		.keyword PCD_SWAP 					; result 2nd, old A 1st
		sec
		jsr 	CDReadWriteVariable 		; A is now reset to its old value
		.keyword PCD_RETURN 				; return as we'll call it from a subroutine
		lda 	defEnd 						; the jump over the body lands here
		sta 	blockAlt
		lda 	defEnd+1
		sta 	blockAlt+1
		jmp 	BlockAltHere

_CDError:
		.error_syntax

CDReadWriteVariable:
		ldy 	defVariable+1 				; set up YX
		ldx 	defVariable
		lda 	defType
		jsr 	GetSetVariable
		rts

defEnd: 									; the alternative that holds where the body ends
		.fill 	2
		.send code

		.section storage
defType:
		.fill 	1
defVariable:
		.fill 	2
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
