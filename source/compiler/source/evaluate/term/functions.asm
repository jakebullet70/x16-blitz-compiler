; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		functions.asm
;		Purpose:	FNx code
;		Created:	1st May 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;										FN handler
;
; ************************************************************************************************

FNCompile:
		;
		;		Identify FNxx(
		;
		jsr 	GetNextNonSpace				; get variable name w/type must be array e.g. DEF FNx(a)
		jsr 	ExtractVariableName 
		cpx 	#0
		bpl 	_FNError
		;
		txa 								; convert to a function reference - bit 7:0 clear bit 7:1 set
		and 	#$7F
		tax
		tya
		ora 	#$80
		tay
		;
		;		Check to see if it is defined.
		;
		jsr 	FindVariable				; does it already exist ?
		bcs 	_FNKnown
		jsr 	FNOpen 						; no -- its DEF FN is further down
_FNKnown:
		pha 								; bit 7: no DEF FN has been read yet
		;
		;		FindVariable returns the function's first cell in YX, see FNOpen. It holds the
		;		ABSOLUTE code position the calls go to. That is the operand of a .fngosub -- its own
		;		opcode, so the branch writer turns this absolute address into an offset (like any
		;		branch) instead of mistaking it for a source line number.
		;
		phy
		phx
		;
		;		Handle <expression>)
		;
		jsr 	CompileExpressionAt0
		jsr 	CheckNextRParen
		;
		;		Compile the call : .fngosub <lo> <hi>. Pass one only counts the three bytes;
		;		pass two writes the offset. The address is final in pass two, also when another
		;		DEF FN of the name is further down. Either way the operand goes through the branch
		;		writer, which knows what to correct when one end is inside a GP.BANKED region.
		;
		pla
		sta 	blockIndex
		pla
		sta 	blockIndex+1
		jsr 	BlockAltFetch
		pla
		bmi 	_FNAbove
		jsr 	BlockPlusOne
		lda 	#PCD_CMD_FNGOSUB
		jsr 	WriteBranchToAddress

		clc
		rts
		;
		;		The call is above its DEF FN. Passes zero and one count the three bytes. Pass two
		;		reads where the body starts.
		;
_FNAbove:
		lda 	#PCD_CMD_FNGOSUB
		ldx 	passNumber
		bne 	_FNResolve
		jsr 	WriteCodeByte
		jmp 	IfWritePlaceholder

_FNResolve:
		sta 	branchOpcode
		lda 	blockValue 					; still zero: no DEF FN placed it
		ora 	blockValue+1
		beq 	_FNError
		jsr 	BlockPlusOne
		jsr 	GPBankAddressCall 			; pass one counted a .fngosub, so the body has to be in
		lda 	branchOpcode 				; the caller's own bank
		cmp 	#PCD_CMD_FNGOSUB
		bne 	_FNBank
		jsr 	WriteBranchResolve
		clc
		rts

_FNError:
		.error_value

_FNBank:
		jsr 	CallErrorHandler
		.text 	"FN ABOVE ITS DEF FN IN ANOTHER BANK", 0

; ************************************************************************************************
;
;		The first call or the first DEF FN of a function. Creates its record. Name in YX on entry;
;		the record's YX and A on exit, as FindVariable gives them.
;
;		A function keeps what it needs in FN_CELLS alternatives in a row. The record holds the first
;		of them in place of an address, and the number of DEF FN lines read in place of a type, or
;		$80 while there is none. FNC_ENTRY and the jump of the first DEF FN carry pass one's answer
;		over to pass two. The other cells are written again before pass two reads them.
;
; ************************************************************************************************

FNC_ENTRY = 0 								; where the calls go. 0: no DEF FN yet
FNC_JUMP = 1 								; the alternative the first DEF FN jumps by
FNC_END = 2 								; the end of the first DEF FN
FNC_PREVIOUS = 3 							; FNC_ENTRY as it stands at this line
FNC_SELECTOR = 4 							; the variable that holds which DEF FN ran last
FN_CELLS = 5

FNOpen:
		phy
		phx
		jsr 	BlockAltOpen
		lda 	blockAlt
		sta 	blockIndex
		pha
		lda 	blockAlt+1
		sta 	blockIndex+1
		pha
		ldx 	#FN_CELLS-1
_FNOCell:
		jsr 	BlockAltOpen
		dex
		bne 	_FNOCell
		clc 								; not a structure, as in CommandDEF
		lda 	dcStartAlts
		adc 	#FN_CELLS
		sta 	dcStartAlts
		lda 	passNumber
		bne 	_FNORecord
		stz 	blockValue 					; not placed yet. Zero is no body's address, and
		stz 	blockValue+1 				; GPBankAdjust leaves it alone
		jsr 	BlockAltWrite
_FNORecord:
		ply 								; the first cell, in blockAlt while the name is in YX
		sty 	blockAlt+1
		ply
		sty 	blockAlt
		plx
		ply
		jsr 	CreateVariableRecord
		.varstore_access
		ldy 	#3
		lda 	blockAlt
		tax
		sta 	(zTemp0),y
		iny
		lda 	blockAlt+1
		sta 	(zTemp0),y
		iny
		lda 	#$80
		sta 	(zTemp0),y
		.varstore_release
		ldy 	blockAlt+1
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
