; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		clr.asm
;		Purpose:	Clear memory down
;		Created:	13th April 2023
;		Reviewed: 	No
;		Author : 	Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section 	code

; ************************************************************************************************
;
;										CLR command
;
; ************************************************************************************************

CommandClr: ;; [!CLR]
		.entercmd
		jsr 	ClearMemory
		.exitcmd

; ************************************************************************************************
;
;					Clear workspace, reset string system, reset BASIC stack
;
; ************************************************************************************************

ClearMemory:		
		;
		;		Zero workspace
		;
		lda 	storeStartHigh 							; erase the work area
		sta 	zTemp0+1
		stz 	zTemp0
		phy
		ldy 	#0
_ClearLoop1:	
		lda 	#0
		sta 	(zTemp0),y
		iny
		bne 	_ClearLoop1	
		inc 	zTemp0+1
		lda 	zTemp0+1
		cmp 	storeEndHigh
		bne 	_ClearLoop1
		;
		;		The arrays start again above the variables. A program opens with .varspace, whose
		;		operand is the size of the variables.
		;
		lda 	runtimeHigh 							; zTemp0 is still page aligned
		sta 	zTemp0+1
		ldy 	#1
		lda 	(zTemp0),y
		sta 	availableMemory
		iny
		lda 	(zTemp0),y
		clc
		adc 	variableStartPage
		sta 	availableMemory+1
		;
		;		Initialise string storage space.
		;
		;		This used to put the ceiling a QUARTER of the workspace below the top, under the
		;		comment "stack space = number of pages in total / 4". There is no stack up there.
		;		The runtime (FOR/GOSUB) stack is set up ten lines below this one, growing DOWN
		;		from storeStartHigh-1:$FF, and the compiler reserves FrameStackPages for it BELOW
		;		the workspace (see application/source/compiler/object.asm). So the top quarter
		;		was reserved for nothing -- and unreachable, because strings only ever grow down
		;		from this ceiling and arrays only ever grow up towards it. Measured on
		;		GPC-BASIC-TOOLS-SRC/FSIM16_V1: workspace $7900-$9F00, ceiling $9600, and the highest byte the
		;		program ever touched was $95FA. 2,304 of its 9,728 bytes, for nothing.
		;
		;		The ceiling is exclusive, so taking it right to the top is safe: StringConcrete
		;		subtracts the whole block size from it BEFORE writing a byte, and StringAllocTemp
		;		starts 512 below it, so the highest address either can touch is one less than
		;		this. storeEndHigh is already "the page after the last usable one" (00runtime.asm
		;		is handed $9F, and $9F00 is I/O), which is exactly what that needs.
		;
		lda 	storeEndHigh
		sta 	stringHighMemory+1
		stz 	stringHighMemory

		lda 	#2 										; temporaries start two pages below the ceiling. A
		sta 	stringTempPages 						; constant inside StringInitialise until GP.FN, which
													; raises it for the length of a call and puts it back.

		stz 	stringInitialised 						; string system not initialised
		;
		;		Initialise stack space.
		;
		jsr 	ResetRuntimeStack
		ply
		rts

; ************************************************************************************************
;
;					Put the FOR/GOSUB stack back at the top of its gap, empty
;
; ************************************************************************************************
;
;		One caller: ClearMemory, which throws the call stack away along with the variables.
;
;		The pointer is derived from storeStartHigh, so it is only ever right for the program that
;		is actually running. Build 114's frame-stack floor guard turned getting that wrong into an
;		immediate OUT OF MEMORY on the first GOSUB, which is how the old LOAD chain's inherited
;		stack pointer was caught.
;
; ************************************************************************************************

ResetRuntimeStack:
		lda 	storeStartHigh 							; the stack sits just below the workspace
		dec 	a 										; and grows DOWN through the frame-stack gap
		sta 	runtimeStackPtr+1
		lda 	#$FF
		sta 	runtimeStackPtr
		sta 	(runtimeStackPtr) 						; A is still $FF -- the duff marker that stops
		rts 									 		; StackFindFrame walking off an empty stack

		.send 	code
		
; ************************************************************************************************
;
;									Changes and Updates
;
; ************************************************************************************************
;
;		Date			Notes
;		==== 			=====
;		12/09/26		ResetRuntimeStack has one caller again; the LOAD chain no longer skips
;						ClearMemory (build 121).
;		02/08/26		Stack reset factored out as ResetRuntimeStack, so StartRuntime can do it on
;						the LOAD-chain path too -- a chained program was running on the loader's
;						stack pointer.
;		02/08/26		String ceiling moved to the top of the workspace; it was a quarter down,
;						reserving space for a stack that lives below the workspace instead.
;
; ************************************************************************************************
