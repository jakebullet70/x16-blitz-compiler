; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		linput.asm
;		Purpose:	LINPUT, LINPUT# and BINPUT#
;		Created:	14th July 2026
;		Reviewed: 	No
;
; ************************************************************************************************
; ************************************************************************************************
;
;		Two P-codes serve all three keywords, because the CHANNEL is not their business: the "#"
;		forms are compiled with the C: (channel execute) prefix, which sets inputChannel around
;		the command and sets it to 0 afterwards. That is exactly how INPUT and INPUT# already
;		share one runtime. So:
;
;			[linput]	S[X] = a delimiter	->	S[X] = everything up to it
;			[binput]	S[X] = a count		->	S[X] = that many bytes
;
;		LINPUT (no #) is simply [linput] on channel 0 with a delimiter of 13, and channel 0 is the
;		KERNAL's screen editor -- CHRIN hands back the logical line a character at a time as the
;		user types it, with every editor key working. That is what LINPUT is FOR, and it is also
;		why the manual warns that an empty line comes back as a single space and trailing spaces
;		are lost: that is the editor's doing, not ours, and we inherit it for free.
;
;		END OF FILE is checked BEFORE each read, never after. The KERNAL sets ST when it hands
;		over the LAST byte, so that byte is real and must be kept; it is the NEXT read that has
;		nothing to give. Testing first keeps the last byte and still stops. See st.asm -- without
;		ST a program could not tell EOF from a blank line, and a read loop could never end.
;
; ************************************************************************************************

		.section 	code

; ************************************************************************************************
;
;					LINPUT <var$>  /  LINPUT# <n>,<var$>[,<delimiter>]
;
; ************************************************************************************************

CommandXLinput: ;; [!linput]
		.entercmd 							; S[X] is the delimiter
		phy
		jsr 	GetInteger8Bit
		sta 	liDelimiter
		phx 								; the KERNAL calls below are free to trash X, so park
											; the float stack pointer and use X as the index
		jsr 	LinputOpenChannel
		stz 	ReadBufferSize
_CLILoop:
		jsr 	LinputAtEndOfFile
		bne 	_CLIDone
		jsr 	X16_CHRIN
		cmp 	liDelimiter
		beq 	_CLIDone 					; the delimiter is consumed, but never stored
		ldx 	ReadBufferSize
		cpx 	#255 						; ReadBuffer is 255 bytes. A full one takes no more, but
		beq 	_CLILoop 					; still runs on to the delimiter, so that the next read
											; starts at the beginning of a line rather than mid-way
		sta 	ReadBuffer,x
		inc 	ReadBufferSize
		bra 	_CLILoop
_CLIDone:
		jsr 	LinputCloseChannel
		jsr 	LinputEchoNewLine 			; the keyboard's line ends by moving down a line
		plx
		jsr 	LinputResult
		ply
		.exitcmd

; ************************************************************************************************
;
;							BINPUT# <n>,<var$>,<len>
;
; ************************************************************************************************

CommandXBinput: ;; [!binput]
		.entercmd 							; S[X] is how many bytes are wanted
		phy
		jsr 	GetInteger8Bit
		sta 	liCount
		phx
		jsr 	LinputOpenChannel
		stz 	ReadBufferSize
_CBILoop:
		lda 	ReadBufferSize 				; got them all ?
		cmp 	liCount
		beq 	_CBIDone
		jsr 	LinputAtEndOfFile 			; "if there are fewer than <len> bytes available to
		bne 	_CBIDone 					; be read, fewer bytes will be stored"
		jsr 	X16_CHRIN
		ldx 	ReadBufferSize
		sta 	ReadBuffer,x
		inc 	ReadBufferSize
		bra 	_CBILoop
_CBIDone:
		jsr 	LinputCloseChannel
		plx
		jsr 	LinputResult
		ply
		.exitcmd

; ************************************************************************************************
;
;		Z clear when the channel has run out. Bit 6 of the KERNAL status is end of file.
;
;		Channel 0 is the screen editor and it NEVER runs out -- the user can always type another
;		line. READST is no help there either: the KERNAL does not update it for keyboard input, so
;		it still holds whatever the last SERIAL operation left, and a LOAD leaves bit 6 SET. Every
;		compiled program has just been LOADed, so ST is 64 before the program's first statement --
;		and testing it made the very first LINPUT report end of file and hand back an empty string
;		WITHOUT WAITING. The MD5 program printed "ENTER FILENAME:" and then hashed nothing at all.
;
;		So only ask the KERNAL about real files, and take channel 0 as never at end of file.
;
; ************************************************************************************************

LinputAtEndOfFile:
		lda 	inputChannel
		beq 	_LAEOFOpen 					; channel 0 : the keyboard, never at end of file
		jsr 	X16_READST
		and 	#$40
		rts
_LAEOFOpen:
		lda 	#0 							; Z set = still open, carry on reading
		rts

; ************************************************************************************************
;
;		Point the KERNAL's input at inputChannel, and afterwards put it back. Channel 0
;		means the keyboard, which is CLRCHN's default, not a file to CHKIN. GET uses LinputOpenChannel too.
;
; ************************************************************************************************

LinputOpenChannel:
		ldx 	inputChannel
		beq 	LinputCloseChannel
		jmp 	X16_CHKIN

LinputCloseChannel:
		jmp 	X16_CLRCHN

; ************************************************************************************************
;
;		A typed line ends by moving to the next one, and it is the KERNAL's own line input that
;		echoes that -- CHRIN alone does not, it only hands the characters back. So reading a line
;		with CHRIN leaves the cursor sitting where the typing stopped, and whatever the program
;		printed next ran on to the same line. Stock BASIC against ours, same program:
;
;			ENTER FILENAME: MD5                            stock: the hash goes on the next line
;			ENTER FILENAME: MD5 24E34541087ABC81D25...     ours: run together
;
;		Channel 0 only. A file read must not have a stray CR pushed at it, and there is no cursor
;		out there to move.
;
; ************************************************************************************************

LinputEchoNewLine:
		lda 	inputChannel
		bne 	_LENLExit 					; a real file: nothing to echo
		stz 	currentChannel 				; LINPUT ends CMD, as in ROM BASIC
		lda 	#13
		jmp 	X16_CHROUT
_LENLExit:
		rts

; ************************************************************************************************
;
;		Leave the buffer in S[X] as a string. ReadBufferSize is the length byte and ReadBuffer
;		follows it, which IS Blitz's string layout, so the buffer's own address is the string.
;		This overwrites the parameter that was in S[X], so the stack comes out level and the
;		store the compiler emits next pops the result straight into the variable.
;
; ************************************************************************************************

LinputResult:
		jsr 	FloatSetZero
		lda 	#ReadBufferSize & $FF
		sta 	NSMantissa0,x
		lda 	#ReadBufferSize >> 8
		sta 	NSMantissa1,x
		lda 	#NSSString
		sta 	NSStatus,x
		rts

		.send 	code

		.section storage
liDelimiter:
		.fill 	1
liCount:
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
