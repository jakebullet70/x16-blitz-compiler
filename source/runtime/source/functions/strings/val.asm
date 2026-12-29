; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		val.asm
;		Purpose:	String to Integer/Float#
;		Created:	11th April 2023
;		Reviewed: 	No
;		Author : 	Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section	code

; ************************************************************************************************
;
; 											Val(String)
;
; ************************************************************************************************

ValUnary: ;; [val]
		.entercmd 							; restore stack pos
		lda 	NSMantissa0,x
		sta 	zTemp0
		lda 	NSMantissa1,x
		sta 	zTemp0+1
		jsr 	ValEvaluateZTemp0 			; the carry is of no interest to VAL
		.exitcmd

; ************************************************************************************************
;
;		Make the text in the read buffer a number in a new stack slot. READ and INPUT.
;
; ************************************************************************************************

ValReadBuffer:
		inx 								; space on stack
		.set16 	zTemp0,ReadBufferSize 		; and on into ValEvaluateZTemp0

; ************************************************************************************************
;
;		Evaluate the string at zTemp0 into S[X]. Carry set: something in it is not part of the number, and
;		A is the first such character.
;
;		The value is that of the leading numeric part, or 0 when there is none, as VAL gives in ROM
;		BASIC: VAL("")=0, VAL("AB")=0, VAL("12AB")=12. READ and INPUT look at the carry, VAL does not.
;
;		Spaces count for nothing, inside a number too: "- 1 2" is -12.
;
; ************************************************************************************************

ValEvaluateZTemp0:
		phy
		lda 	#"0" 						; a 0 in front starts the number. "", "-" and "E5"
		jsr 	FloatEncodeStart 			; are 0 that way, as in ROM BASIC.
		ldy 	#0 							; start position
		jsr 	_VMCGetChar
		pha 								; save first character (for the sign test)
		cmp 	#"+" 						; is it + or - ?
		beq 	_VMCSign
		cmp 	#"-"
		bne 	_VMCStart
_VMCSign:
		jsr 	_VMCGetChar 				; skip over the sign.
_VMCStart:
		cmp 	#"$" 						; $hhhh hexadecimal constant ?
		beq 	_VMCHex
		cmp 	#"%" 						; %bbbb binary constant ?
		beq 	_VMCBinary
_VMCNext:
		jsr 	FloatEncodeContinue 		; send it to the number-builder
		bcc 	_VMCStopped 				; not part of a number: stop, it is already finalised.
		jsr 	_VMCGetChar
		bra 	_VMCNext

_VMCStopped:
		pla 								; if it was -ve
		cmp 	#"-"
		bne 	_VMCReturn
		jsr		FloatNegate 				; negate it.
_VMCReturn:
		lda 	(zTemp0),y
		cpy 	#1 							; Y is 0 when the whole string was used
		ply
		rts

;
;		The next character that is not a space, in A, with its position in Y. At the end of the string
;		A and Y are 0. The number-builder and the digit test both stop at a 0.
;
_VMCGetChar:
		tya
		cmp 	(zTemp0)
		bcs 	_VMCGCEnd
		iny
		lda 	(zTemp0),y
		cmp 	#" "
		beq 	_VMCGetChar
		rts
_VMCGCEnd:
		ldy 	#0
		tya
		rts

; ************************************************************************************************
;
;		$hhhh hexadecimal / %bbbb binary. Y points at the '$' or '%'. Interpreted X16 BASIC
;		accepts these bases wherever it reads a number, including READ of a DATA item -- but VAL
;		here only knew decimal (FloatEncode), so READ of a hex DATA value (e.g. TILEDEMO's palette
;		table, DATA $44,$04,...) silently returned 0 and the tiles went black instead of grey.
;
;		The result slot S[X] is already zero and an integer (exponent 0), so just accumulate the digits
;		into its mantissa: shift left 4 (hex) or 1 (binary) and OR each digit in, mirroring the
;		compiler's InlineNonDecimal. Stop at the first character that is not a valid digit for the
;		base, as the decimal path does. The leading-sign handling above still applies: '-' was saved
;		on the stack for _VMCStopped.
;
; ************************************************************************************************

_VMCHex:
		lda 	#16 						; hex: digit value must be < 16
		bra 	_VMCBase
_VMCBinary:
		lda 	#2 							; binary: digit value must be < 2
_VMCBase:
		sta 	valBase
_VMCBaseLoop:
		jsr 	_VMCGetChar
		jsr 	_VMCHexDigit 				; -> 0..15, CS if a valid hex digit
		bcc 	_VMCStopped 				; not a digit at all: stop here.
		cmp 	valBase 					; in range for this base ? (e.g. '2' under %binary is not)
		bcs 	_VMCStopped 				; no: stop here.
		pha 								; save digit while shifting.
		jsr 	FloatShiftLeft 				; mantissa x 2
		lda 	valBase 					; binary shifts once; hex needs three more (x16 total).
		cmp 	#2
		beq 	_VMCBaseOr
		jsr 	FloatShiftLeft 				; x4
		jsr 	FloatShiftLeft 				; x8
		jsr 	FloatShiftLeft 				; x16
_VMCBaseOr:
		pla 								; OR the digit into the low byte.
		ora 	NSMantissa0,x
		sta 	NSMantissa0,x
		bra 	_VMCBaseLoop

;
;		Char in A -> value 0..15 in A with CS, or CC if it is not a hex digit. A only; X/Y kept.
;
_VMCHexDigit:
		cmp 	#"0"
		bcc 	_VMCHDBad
		cmp 	#"9"+1
		bcc 	_VMCHDDigit 				; '0'-'9'
		and 	#$DF 						; fold 'a'-'f' down to 'A'-'F'
		cmp 	#"A"
		bcc 	_VMCHDBad
		cmp 	#"F"+1
		bcs 	_VMCHDBad
		sec
		sbc 	#"A"-10 					; 'A' -> 10 .. 'F' -> 15
		rts 								; (carry left set: A-F are all >= "A"-10)
_VMCHDDigit:
		and 	#$0F
		sec
		rts
_VMCHDBad:
		clc
		rts

		.send	code

		.section storage
valBase: 									; radix limit for a $/% constant (16 or 2)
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
