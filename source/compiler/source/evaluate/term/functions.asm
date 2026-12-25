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
		pha 								; bit 7: YX is an alternative, not an address
		;
		;		FindVariable returns the FN body's ABSOLUTE code position in X (low) and Y (high),
		;		as stored by SetVariableRecordToCodePosition, or the alternative that stands for it
		;		when bit 7 of A is set, see FNOpen. Emit an address verbatim as the operand of a
		;		.fngosub -- its own opcode, so the branch writer turns this absolute address into an
		;		offset (like any branch) instead of mistaking it for a source line number. Push
		;		high then low so, after the argument is compiled, the low byte is written first.
		;
		phy 								; abs HIGH
		phx 								; abs LOW  (top of stack)
		;
		;		Handle <expression>)
		;
		jsr 	CompileExpressionAt0
		jsr 	CheckNextRParen
		;
		;		Compile the call : .fngosub <lo> <hi>. Pass one only counts the three bytes;
		;		pass two writes the offset. The body is BEHIND the call here, so the address is
		;		already final. Either way the operand goes through the branch writer, which knows
		;		what to correct when one end is inside a GP.BANKED region.
		;
		pla 								; abs LOW
		sta 	branchTarget
		pla 								; abs HIGH
		sta 	branchTarget+1
		pla
		bmi 	_FNAbove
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
		lda 	branchTarget
		sta 	blockIndex
		lda 	branchTarget+1
		sta 	blockIndex+1
		jsr 	BlockAltFetch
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
;		The first call of a function whose DEF FN is further down. Creates its record with an
;		alternative in place of the address and bit 7 set in the type byte. CommandDEF places the
;		alternative. Name in YX on entry; the record's YX and A on exit, as FindVariable gives them.
;
; ************************************************************************************************

FNOpen:
		jsr 	CreateVariableRecord
		jsr 	BlockAltOpen
		inc 	dcStartAlts 				; not a structure, as in CommandDEF
		.varstore_access
		ldy 	#3
		lda 	blockAlt
		sta 	(zTemp0),y
		iny
		lda 	blockAlt+1
		sta 	(zTemp0),y
		iny
		lda 	#$80
		sta 	(zTemp0),y
		.varstore_release
		lda 	passNumber
		bne 	_FNOExit
		lda 	blockAlt 					; not placed yet. Zero is no body's address, and
		sta 	blockIndex 					; GPBankAdjust leaves it alone
		lda 	blockAlt+1
		sta 	blockIndex+1
		stz 	blockValue
		stz 	blockValue+1
		jsr 	BlockAltWrite
_FNOExit:
		ldx 	blockAlt
		ldy 	blockAlt+1
		lda 	#$80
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
