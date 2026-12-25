; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		data.asm
;		Purpose:	Compile DATA Statements
;		Created:	21st April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;										Compile a Data Block
;
; ************************************************************************************************

CommandDATA:
		jsr 	BufferClear 				; copy it to the buffer
		stz 	dataInQuotes
		jsr 	LookNextNonSpace
_CTDataLoop:
		jsr 	LookNext 					; reached EOL
		beq 	_CTDataDone
		cmp 	#'"'
		beq 	_CTDataQuote
		cmp 	#":" 						; a colon outside quotes ends the statement
		bne 	_CTDataWrite
		ldx 	dataInQuotes
		beq 	_CTDataDone
_CTDataWrite:
		jsr 	BufferWrite 				; write and consume
		jsr 	GetNext
		bra 	_CTDataLoop
_CTDataQuote:
		tax 								; keep the quote
		lda 	dataInQuotes
		eor 	#1
		sta 	dataInQuotes
		txa
		bra 	_CTDataWrite
_CTDataDone:
		lda 	#PCD_CMD_DATA 				; output command and buffer
		jsr 	WriteCodeByte
		jsr 	BufferOutput
		rts		

dataInQuotes: 								; 1 between an opening and a closing quote
		.fill 	1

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
