; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		print.asm
;		Purpose:	Print Indirection Control etc.
;		Created:	19th April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;								Set Channel from stack
;
; ************************************************************************************************

;
;		The compiler emits this before and after every statement that names a channel, so each
;		one ends with the channel released, as PRINT# and INPUT# do in ROM BASIC. A disk command
;		runs when its channel is released, not when its last character arrives. The channel after the
;		statement is 0, so the statement ends CMD.
;
;		currentChannel is where PRINT goes. inputChannel is where a read comes from: the channel of the
;		statement, and 0, the keyboard, everywhere else. CMD sets currentChannel only.
;
;		In front of the statement the file has to be open: a read from a file that is not open
;		takes its bytes from the keyboard. X is 0 there, because the channel to go back to is on
;		the float stack. After the statement, and in CMD, X is $FF and there is no check. LKUPLA
;		clears ST, and the program reads ST after the statement.
;
SetChannel: ;; [setchannel]
		.entercmd
		jsr 	FloatIntegerPart
		lda 	NSMantissa0,x
		sta 	currentChannel
		stz 	inputChannel
		dex
		phx 								; the float stack
		phy 								; the instruction pointer
		jsr 	X16_CLRCHN
		ply
		plx
		bmi 	_SCExit
		lda 	currentChannel
		sta 	inputChannel
		beq 	_SCExit 					; the keyboard and the screen
		phx
		phy
		jsr 	X16_LKUPLA 					; carry set: not open
		ply
		plx
		bcc 	_SCExit
		.error_channel
_SCExit:
		.exitcmd

SetDefaultChannel:
		stz 	currentChannel
		stz 	inputChannel
		rts

; ************************************************************************************************
;
;						  				Print Character
;
; ************************************************************************************************

VectorPrintCharacter:
		phx
		ldx 	currentChannel

;
;		Check we're sending it to the correct channel.
;
;		pha
;		txa
;		ora 	#48
;		jsr 	XPrintCharacterToChannel
;		pla

		jsr 	XPrintCharacterToChannel
		plx
		rts

; ************************************************************************************************
;
;						  				Get Character
;
; ************************************************************************************************

VectorGetCharacter:
		phx
		ldx 	inputChannel
		jsr 	XGetCharacterFromChannel
		plx
		rts

		.send code

		.section storage
currentChannel:
		.fill 	1
inputChannel:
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
