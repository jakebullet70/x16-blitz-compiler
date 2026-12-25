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
		bpl 	_CDBadName
		;
		txa 								; convert to a function reference - bit 7:0 clear bit 7:1 set
		and 	#$7F
		tax
		tya
		ora 	#$80
		tay
		;
		;		Find the FNxx( record, or create it. YX is its first cell and A the number of DEF FN
		;		lines read so far, see FNOpen. $80 says that only calls above this line made the
		;		record. The line is then retained, because pass zero has no edge from those calls.
		;
		jsr 	FindVariable				; does it already exist ?
		bcs 	_CDUsed
		jsr 	FNOpen
		bra 	_CDNamed
_CDBadName:
		.error_syntax
_CDUsed:
		cmp 	#$80
		bne 	_CDNamed
		inc 	dcRetain
_CDNamed:
		stx 	defCells
		sty 	defCells+1
		inc 	a 							; the number of this one, from 1
		and 	#$7F
		beq 	_CDBadName
		sta 	defNumber
		lda 	zTemp0
		sta 	defRecord
		lda 	zTemp0+1
		sta 	defRecord+1
		lda 	objPtr 						; where the body starts
		sta 	defBody
		lda 	objPtr+1
		sta 	defBody+1
		dec 	defNumber 					; the calls go straight to the body of the first
		bne 	_CDPlaced
		jsr 	CDEntryHere
_CDPlaced:
		inc 	defNumber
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
		ldx 	defNumber
		dex
		bne 	_CDAgain
		;
		;		The first DEF FN of the name. A second one moves its jump, so write down which
		;		alternative that is and where it goes now.
		;
		lda 	#FNC_END
		jsr 	CDCellHere
		lda 	defEnd
		sta 	blockValue
		sta 	blockAlt
		lda 	defEnd+1
		sta 	blockValue+1
		sta 	blockAlt+1
		lda 	#FNC_JUMP
		jsr 	CDCellWrite
		jsr 	CDAltHere
		jmp 	_CDCount

_CDError:
		.error_syntax

_CDBank:
		jsr 	CallErrorHandler
		.text 	"DEF FN AGAIN IN ANOTHER BANK", 0
		;
		;		Another DEF FN of the same name. The one that ran last is the one that counts, and a
		;		hidden integer variable, the selector, holds its number, or 0 for the first. The
		;		statement compiles as
		;
		;				goto SET
		;		BODY	the body, return
		;		ENTRY	if selector = number goto BODY else goto the ENTRY before this one
		;		FIRST	selector = 0, goto the end of the first DEF FN 		(second DEF FN only)
		;		SET 	selector = number
		;
		;		The calls go to the last ENTRY, and the jump of the first DEF FN goes to FIRST. A
		;		function with one DEF FN has none of this.
		;
_CDAgain:
		lda 	#FNC_PREVIOUS
		jsr 	CDCellTarget
		lda 	branchTarget
		sta 	defPrevious
		lda 	branchTarget+1
		sta 	defPrevious+1
		lda 	#PCD_CMD_FNGOSUB 			; a goto cannot select a bank, so both have to be in
		sta 	branchOpcode 				; the same one
		jsr 	GPBankAddressCall
		lda 	branchOpcode
		cmp 	#PCD_CMD_FNGOSUB
		bne 	_CDBank
		;
		jsr 	CDEntryHere
		ldx 	defNumber
		cpx 	#2
		bne 	_CDSelector
		lda 	freeVariableMemory 			; the second makes the selector
		sta 	blockValue
		lda 	freeVariableMemory+1
		sta 	blockValue+1
		lda 	#FNC_SELECTOR
		jsr 	CDCellWrite
		lda 	#NSSIInt16
		jsr 	AllocateBytesForType
_CDSelector:
		lda 	#FNC_SELECTOR
		jsr 	CDCellRead
		lda 	blockValue
		sta 	defVariable
		lda 	blockValue+1
		sta 	defVariable+1
		lda 	#NSSIInt16
		sta 	defType
		;
		clc 								; ENTRY
		jsr 	CDReadWriteVariable
		lda 	defNumber
		jsr 	PushIntegerA
		.keyword PCD_FCMD_CMP 				; 0 when they are equal
		lda 	defBody
		sta 	branchTarget
		lda 	defBody+1
		sta 	branchTarget+1
		lda 	#PCD_CMD_GOTOCMD_Z
		jsr 	WriteBranchToAddress
		lda 	defPrevious
		sta 	branchTarget
		lda 	defPrevious+1
		sta 	branchTarget+1
		lda 	#PCD_CMD_GOTO
		jsr 	WriteBranchToAddress
		;
		ldx 	defNumber
		cpx 	#2
		bne 	_CDSet
		lda 	#FNC_JUMP 					; FIRST
		jsr 	CDCellRead
		lda 	blockValue
		sta 	blockAlt
		lda 	blockValue+1
		sta 	blockAlt+1
		jsr 	CDAltHere
		lda 	#0
		jsr 	CDSetSelector
		lda 	#FNC_END
		jsr 	CDCellTarget
		lda 	#PCD_CMD_GOTO
		jsr 	WriteBranchToAddress
_CDSet:
		lda 	defEnd 						; SET
		sta 	blockAlt
		lda 	defEnd+1
		sta 	blockAlt+1
		jsr 	BlockAltHere
		lda 	defNumber
		jsr 	CDSetSelector
_CDCount:
		lda 	defRecord 					; one more DEF FN of this name
		sta 	zTemp0
		lda 	defRecord+1
		sta 	zTemp0+1
		.varstore_access
		ldy 	#5
		lda 	defNumber
		sta 	(zTemp0),y
		.varstore_release
		rts

CDSetSelector: 								; the selector = A
		jsr 	PushIntegerA
		sec

CDReadWriteVariable:
		ldy 	defVariable+1 				; set up YX
		ldx 	defVariable
		lda 	defType
		jsr 	GetSetVariable
		rts

;
;		The alternative in blockAlt lands here. Pass two does not compare it, as BlockAltHere does,
;		because a second DEF FN moves the one of the first.
;
CDAltHere:
		lda 	passNumber
		bne 	_CDAHExit
		jmp 	BlockAltHere
_CDAHExit:
		rts

;
;		The calls go to the code position. Pass two reads where they end up, so only pass one writes
;		that cell.
;
CDEntryHere:
		lda 	#FNC_PREVIOUS
		jsr 	CDCellHere
		lda 	passNumber
		bne 	_CDEHExit
		lda 	#FNC_ENTRY
		bra 	CDCellHere
_CDEHExit:
		rts

;
;		Cell A of this function: written from the code position, written from blockValue, read to
;		blockValue, and read to branchTarget. A position is kept one short, as in every alternative.
;
CDCellHere:
		pha
		sec
		lda 	objPtr
		sbc 	#1
		sta 	blockValue
		lda 	objPtr+1
		sbc 	#0
		sta 	blockValue+1
		pla
CDCellWrite:
		jsr 	CDCellIndex
		jmp 	BlockAltWrite

CDCellTarget:
		jsr 	CDCellRead
		jmp 	BlockPlusOne

CDCellRead:
		jsr 	CDCellIndex
		jmp 	BlockAltFetch

CDCellIndex:
		clc
		adc 	defCells
		sta 	blockIndex
		lda 	defCells+1
		adc 	#0
		sta 	blockIndex+1
		rts

defEnd: 									; the alternative that holds where the body ends
		.fill 	2
defCells: 									; the first cell of the function
		.fill 	2
defNumber: 									; 1 for the first DEF FN of the name, then 2, 3...
		.fill 	1
defRecord: 									; its variable record
		.fill 	2
defBody: 									; where the body starts
		.fill 	2
defPrevious: 								; where the calls went before this DEF FN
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
