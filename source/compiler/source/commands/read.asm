; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		read.asm
;		Purpose:	Compile READ Statements
;		Created:	22nd April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;										Compile a READ
;
; ************************************************************************************************

CommandREAD:
		ldx 	#PCD_READ
		ldy 	#PCD_READDOLLAR
;
;		Code shared by READ, INPUT and GET. X is the p-code that gives a number, Y the one that gives a
;		string. GET has no p-code for a number: X is VAL, and GET is written before it.
;
CommandReadInputCommon:
		stx 	numberPCode
		sty 	stringPCode
_CRLoop:				
		jsr 	GetNextNonSpace 			; first char of identifier
		jsr 	CharIsNameStart
		bcc 	_CRSyntax
		jsr 	GetReferenceTerm 			; get the variable.
		pha 								; save type.

		and 	#NSSTypeMask 				; is it a string ?
		cmp 	#NSSString
		beq 	_CRString
		lda 	stringPCode
		cmp 	#PCD_GET 					; GET gets the character for VAL
		bne 	_CRNumber
		jsr 	WriteCodeByte
_CRNumber:
		lda 	numberPCode 				; output read/input/val
		bra 	_CRHaveType
_CRString:		
		lda 	stringPCode					; output read$/input$/get
_CRHaveType:		
		jsr 	WriteCodeByte 				; so we have one typed data item.
		pla 								; restore type
		sec  								; write update code.
		jsr 	GetSetVariable
		jsr 	LookNextNonSpace 			; , follows ?
		cmp 	#","
		bne 	_CRExit 					; if not, end of READ.
		jsr 	GetNext 					; consume comma
		bra 	_CRLoop 					; keep going
_CRExit:		
		rts		
_CRSyntax:
		.error_syntax

		.send code

		.section storage
numberPCode:	
		.fill 	1
stringPCode:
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
