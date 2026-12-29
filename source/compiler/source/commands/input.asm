; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		input.asm
;		Purpose:	INPUT command
;		Created:	1st May 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;											INPUT
;
; ************************************************************************************************

CommandINPUT:
		jsr 	LookNextNonSpace 			; check for "
		cmp 	#'"'
		bne 	CommandINPUTStream
		.keyword PCD_INPUTCMD_START 		; before the prompt, which ?REDO FROM START prints again
		jsr 	CompileExpressionAt0
		.keyword PCD_PRINTCMD_S
		jsr 	GetNextNonSpace 			; followed by ; or ,
		cmp 	#","
		beq 	CommandINPUTItems
		cmp 	#";"
		beq 	CommandINPUTItems
		.error_syntax
		
CommandINPUTStream:
		.keyword PCD_INPUTCMD_START 		; new INPUT.
CommandINPUTItems:
		ldx 	#PCD_INPUT 					; do READ with Data from INPUT
		ldy 	#PCD_INPUTDOLLAR
		jmp 	CommandReadInputCommon

		.send code

; ************************************************************************************************
;
;		Notes:
;			INPUT has an optional prompt ; INPUT# skips this code <string> print.s
;			Do the actual input.
;			A blank line reads as "" or 0. The ROM keeps the variable's old value instead.
;			Text for a number starts the statement again, and in INPUT# it is an error.
; 			Behaves like READ in that it will grab data read , store keep going until have
; 			everything, use of , and "" etc.
;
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
