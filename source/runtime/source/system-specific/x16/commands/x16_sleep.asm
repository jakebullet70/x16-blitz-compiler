; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		x16_sleep.asm
;		Purpose:	Sleep for n+1 ticks
;		Created:	9th May 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;									Sleep for N+1 ticks.
;
;		As in ROM BASIC, SLEEP 0 waits for the next tick of the 60 Hz clock. Each pass of the loop waits
;		for the clock to change and takes one off the count in stack slot 0. Ctrl+C stops the program
;		inside the wait.
;
; ************************************************************************************************

XCommandSleep: ;; [!sleep]
		.entercmd
		phy
		.floatinteger 						; make everything integer
		jsr 	XReadClock 					; read clock to YXA
_XCNext:
		sta 	zTemp0 						; the tick now running

_XCWait:
		ply 								; XCheckStop reports the command at Y. Y is past
		phy 								; SLEEP here, so step back one.
		dey
		jsr 	XCheckStop
		jsr 	XReadClock 					; wait for the next tick
		cmp 	zTemp0
		beq 	_XCWait
		;
		ldy 	NSMantissa0 				; count down, and leave when it was zero. A holds
		bne 	_XCLow 						; the new tick for _XCNext.
		ldy 	NSMantissa1
		beq 	_XCDone
		dec 	NSMantissa1
_XCLow:
		dec 	NSMantissa0
		bra 	_XCNext

_XCDone:
		ldx 	#$FF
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
