; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		get.asm
;		Purpose:	Get 1 character from input stream
;		Created:	21st April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

; ************************************************************************************************
;
;								GET char to stack as string
;
;		GETIN, not CHRIN: on the keyboard it takes one key, or gives 0 when no key is waiting. CHRIN waits
;		for a typed line, also on a file opened on device 0. On every other device the two are the same.
;
; ************************************************************************************************

		.section code

CommandXGet: ;; [get]
		.entercmd
		inx
		lda 	#1 							; 1 character space
		jsr 	StringAllocTemp 	

		phy
		phx
		jsr 	LinputOpenChannel 			; the KERNAL reads from inputChannel
		jsr 	X16_GETIN
		plx
		stz 	currentChannel 				; GET ends CMD, as in ROM BASIC. INPUT does not
		cmp 	#0
		beq 	_CGNone

		ldy 	#1 							; store char
		sta 	(zsTemp),y
		tya 								; store length.
		sta 	(zsTemp)
_CGNone:		
		ply
		.exitcmd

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
