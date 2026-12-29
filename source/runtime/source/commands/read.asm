; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		read.asm
;		Purpose:	Data extraction functions
;		Created:	22nd April 2023
;		Reviewed: 	No
;		Author : 	Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section 	code

; ************************************************************************************************
;
;						Extracts from Data as a string/number
;
; ************************************************************************************************

CommandXRead: ;; [read]
		.entercmd
		phy 								; save Y
		jsr 	ReadStringToBuffer 			; read element into buffer
		jsr 	ValReadBuffer 				; make it a number
		bcs 	_CRError 					; not a number
		ply 								; restore Y
		.exitcmd

_CRError:
		ldy 	zTemp1 						; report the DATA line, as ROM BASIC does. The error
		stz 	codePtr 					; address is codePtr+Y.
		lda 	zTemp1+1
		sta 	codePtr+1
		.error_syntax

CommandReadString: ;; [read$]
		.entercmd
		phy 								; save Y
		jsr 	ReadStringToBuffer 			; read text
		inx 								; make space on stack
		jsr 	LinputResult 				; the buffer as a string
		ply 								; restore Y
		.exitcmd

; ************************************************************************************************
;
;									Get string into buffer
;
; ************************************************************************************************

ReadStringToBuffer:
		.set16 	ReadBumpNextVec,ReadBumpNext
		.set16 	ReadLookNextVec,ReadLookNext
GetStringToBuffer:		
		jsr		GetLookNext 				; skip all leading spaces.
		beq 	_RBError 					; end of data
		bcs 	GetStringToBuffer 			; switched to new data line.
		cmp 	#' '+1 						; non space got something. Compare against ' '+1 so
		bcs 	_RBNoSpace 					; that a space itself falls through and is consumed;
											; cmp #' ' sets carry on a space, so the loop below
											; only ever skipped the control characters.
		jsr 	GetBumpNext 				; consume space and loop round.
		bra 	GetStringToBuffer
_RBNoSpace:
		ldy 	objPtr 						; where the item starts, for the error in READ
		sty 	zTemp1
		ldy 	objPtr+1
		sty 	zTemp1+1
		stz 	ReadBufferSize 				; empty the buffer.
		cmp 	#'"' 						; is it a '"'
		bne 	_RBCommaSep
		sta 	ReadSep 					; use as a seperator
		jsr 	GetBumpNext 				; consume the '"'
		bra 	_RBGetText
_RBCommaSep:	
		lda 	#","						; get till comma 		
		sta 	ReadSep
		;
		;		Main loop
		;
_RBGetText:		
		jsr 	GetLookNext 				; what follows
		bcs 	_RBEndGet 					; if new DATA line, the end without consumption
		jsr 	GetBumpNext 				; consume it whatever
		cmp 	ReadSep 					; if found the seperator.
		beq 	_RBEndGet 					; exit after consumption
		phx
		ldx 	ReadBufferSize 				; copy into buffer.
		inc 	ReadBufferSize
		sta 	ReadBuffer,x
		stz 	ReadBuffer+1,x 				; make ASCIIZ as well.
		plx
		bra 	_RBGetText
_RBEndGet: 									; value is in the read buffer,
		cmp 	#'"' 						; a closing quote may be followed by a comma
		bne 	_RBNotQuote 				; separator: DATA "a","b" or INPUT "a","b".
		jsr 	GetLookNext 				; but ONLY skip it if a comma is really there.
		cmp 	#',' 						; the old code consumed a byte unconditionally,
		bne 	_RBNotQuote 				; which ran past the end of a DATA statement whose
		jsr 	GetBumpNext 				; last value was quoted -- corrupting objPtr and
_RBNotQuote:								; dataRemaining, so the *next* READ found garbage
		rts 								; and hit OUT OF DATA (every quoted-DATA program).

_RBError:
		pla 								; drop the return address, uncovering the Y that READ
		pla 								; saved. The error report prints codePtr+Y.
		ply
		.error_data

GetBumpNext:
		jmp 	(ReadBumpNextVec)
GetLookNext:
		jmp 	(ReadLookNextVec)

; ************************************************************************************************
;
;		Look at the next data element - return CS if we have changed lines, forces an end.
;		$00 if end of data.
;
; ************************************************************************************************

ReadLookNext:
		lda 	dataRemaining 				; any data remaining
		beq 	_RLNFindData
		lda 	(objPtr) 					; return that object.
		clc
		rts
_RLNFindData:
		lda 	(objPtr) 					; see where we are
		cmp 	#$FF 						; if at $FF then end, error.
		beq 	_RLNNoData
		cmp 	#PCD_CMD_DATA 				; Found DATA
		beq 	_RLNHaveData
_RLNNext:		
		jsr 	MoveObjectForward			; else scan forward.
		bra 	_RLNFindData
		;
_RLNHaveData:
		ldy 	#1 							; get length
		lda 	(objPtr),y		
		beq 	_RLNNext 					; skip if DATA alone
		jsr 	ReadBumpNext 				; advance by two
		jsr 	ReadBumpNext
		sta 	dataRemaining 				; set data left count.
		sec
		rts
_RLNNoData: 								; out of data.
		lda 	#0
		sec
		rts		

; ************************************************************************************************
;
;								Consume 1 data character
;
; ************************************************************************************************

ReadBumpNext:
		inc 	objPtr
		bne 	_RBNSkip
		inc 	objPtr+1
_RBNSkip:		
		dec 	dataRemaining
		rts		
		.send code
		
		.section storage 				
ReadSep:									; read seperator.
		.fill 	1
ReadBufferSize: 							; buffer for read.
		.fill 	1		
ReadBuffer:
		.fill 	255		
ReadBumpNextVec: 							; data vectors
		.fill 	2		
ReadLookNextVec:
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
