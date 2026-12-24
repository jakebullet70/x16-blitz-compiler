; ************************************************************************************************
; ************************************************************************************************
;
;		Name:		00compiler.asm
;		Purpose:	Compiler main
;		Created:	15th April 2023
;		Reviewed: 	No
;		Author:		Paul Robson (paul@robsons.org.uk)
;
; ************************************************************************************************
; ************************************************************************************************

		.section code

; ************************************************************************************************
;
;						On entry YX points to API.  On Exit CC if okay.
;
; ************************************************************************************************

StartCompiler:
		stx 	zTemp0 						; access API
		sty 	zTemp0+1

		ldy 	#CompilerErrorHandler >> 8 	; set error handler to compiler one.
		ldx 	#CompilerErrorHandler & $FF
		jsr 	SetErrorHandler
		;
		ldy 	#1 							; copy API vector		
		lda 	(zTemp0)	
		sta 	APIVector
		lda 	(zTemp0),y
		sta 	APIVector+1

		iny 								; copy data area range.
		lda 	(zTemp0),y 					
		sta 	compilerStartHigh
		iny
		lda 	(zTemp0),y 					
		sta 	compilerEndHigh

		tsx 								; save stack pointer
		stx 	compilerSP

		stz 	passNumber 					; the first of the two
		stz 	pass1VarSpace 				; nothing known yet, so pass one emits zeroes into the
		stz 	pass1VarSpace+1 			; _variable.space operand and pass two emits the answer
		lda 	dcEnabled 					; and pass zero ahead of them both, unless NOSTRIP
		sta 	dcPass 						; keeps the dead code
		stz 	dcSkip 						; and nothing is left out until pass zero says so
		jsr 	GPBankScanLines 			; the lines each GP.BANKED region holds, before any
											; pass decides how long a GOSUB into one is

; ************************************************************************************************
;
;		THE WHOLE SOURCE IS COMPILED TWICE, and the two passes produce exactly the same object.
;
;		Pass one exists to answer the questions a single forward pass cannot: where every line
;		ends up, how much space the variables need, where each block's forward branches land.
;		Pass two then compiles the same source again knowing all of it, so nothing has to be
;		written down and gone back to.
;
;		WITH DEAD-CODE REMOVAL ON IT IS COMPILED THREE TIMES. Pass zero is pass one with dcPass
;		set: passNumber is 0, so every generator does what it does in pass one, and the pass
;		ends in SaveCodeAndExit before anything is placed. It works out which lines nothing
;		reaches, and passes one and two then compile the program without them. See
;		docs/blitz/DEAD-CODE-ELIMINATION.PLAN.md.
;
;
;		THE TWO PASSES AGREEING IS A LOAD-BEARING ASSUMPTION and nothing in the structure
;		enforces it -- so it is checked rather than trusted. It used to be checked by summing
;		both objects and comparing, and there is only one object now: pass one lays none out at
;		all. What the two passes still both produce is the tables the second one resolves out
;		of, so those are what is checked, each where it is read --
;
;			every line's address 		storage/mark_line.asm
;			every block end 			commands/goto.asm
;			every alternative 			commands/goto.asm
;			the GP.ASM pool's base 		commands/gpasmcode.asm
;			the length, and the variable space, at the end of this file
;
;		-- and a disagreement is a compiler bug that says so. It is never a silently wrong
;		object, which is the one failure this must not have.
;
;		Everything a compile accumulates has to be back at its starting value for pass two, which
;		is what ResetPassState is for. Anything missed from it shows up as a checksum mismatch on
;		the first program that touches it, rather than as a corrupt object months later.
;
; ************************************************************************************************

CompilePass:
		jsr 	ResetPassState 				; every counter and table this pass will fill
		jsr 	PrintPassHeader 			; "PASS 1"/"PASS 2", then a dot per 64 lines

		lda 	#BLC_OPENIN					; reset data input
		jsr 	CallAPIHandler

		lda 	#BLC_RESETOUT 				; reset data output.
		jsr 	CallAPIHandler
		;
		;		_variable.space -- how much room the variables need. It sits at the very top of
		;		the program and the answer is only known at the very bottom, which is exactly the
		;		shape of problem the second pass exists to solve: pass one emits nothing useful
		;		here and finishes with the total, pass two writes that total straight in.
		;
		;		This used to be patched in place after the whole object was laid out, which is why
		;		the opcode was here in the first place -- it was a one-pass compiler with one
		;		two-pass-shaped hole in it.
		;
		lda 	#PCD_CMD_VARSPACE
		jsr 	WriteCodeByte
		lda 	#2 							; the one place the two objects differ on purpose, so
		ldy 	#0 							; the sum steps over it
		jsr 	SumSkipYA
		lda 	pass1VarSpace 				; zero in pass one, the real figure in pass two
		jsr 	WriteCodeByte
		lda 	pass1VarSpace+1
		jsr 	WriteCodeByte
		;
		;		Emit the jump to the implicit-DIM prologue. The prologue lives at line $FFFF
		;		(emitted at the end); it dimensions every undimensioned array and then jumps to
		;		the first real line. It is emitted whether or not any arrays need it -- with none
		;		it is just a jump straight back -- because we don't yet know if the program has
		;		any. VARSPACE has already run, so the array allocator (availableMemory) is set up
		;		by the time the prologue executes.
		;
		lda 	#$FF 						; -> line $FFFF (the prologue)
		sta 	branchTarget
		sta 	branchTarget+1
		lda 	#PCD_CMD_GOTO
		jsr 	WriteBranchTo
		;
		;		Main compilation loop
		;
MainCompileLoop:
		jsr 	DCLineBoundary 				; pass zero: close the line just compiled
		jsr 	ReadSourceLine 				; read next line into the buffer.
		bcs 	_MCLLineRead
		jmp 	SaveCodeAndExit 			; end of source -- out of branch range since the
_MCLLineRead: 								; dead-code hooks went in
		jsr 	ShowProgress 				; X and Y carry the line address, so this preserves both
		jsr 	ProcessNewLine 				; set up pointer and line number.
		lda 	gpcDebugOpen 				; a debug line, for the debugging features to come
		sta 	gpcDebugLine
		;
		jsr 	GetLineNumber 				; get line # (=> A low, Y high)
		;
		ldx 	implicitDimFirstSet 		; remember the first real line: the implicit-DIM prologue
		bne 	_MCLHaveFirst 				; jumps back here when it has finished. (A/Y untouched.)
		inc 	implicitDimFirstSet
		sta 	implicitDimFirst
		sty 	implicitDimFirst+1
_MCLHaveFirst:
		jsr 	DCSkipLine 					; passes one and two: a line pass zero found nothing
		bcc 	_MCLKeepLine 				; reaches is read past, with the lines it swallowed,
		jmp 	MainCompileLoop 			; before it is marked
_MCLKeepLine:
		jsr 	RegionSwitch 				; pass two: if this line opens or closes a GP.BANKED
											; region, move the write cursor BEFORE the line is
											; marked, so the marker and its table entry land on
											; the side the line belongs to
		jsr 	STRMarkLine 				; remember the code position and number of this line.
		lda 	objPtr 						; ...and where its marker byte goes, which is what
		sta 	lineMarkerAt 				; GP.BANKED means by "alone on its line"
		lda 	objPtr+1
		sta 	lineMarkerAt+1
		lda 	#PCD_NEWCMD_LINE 			; generate new command line
		jsr 	WriteCodeByte

_MCLSameLine:
		jsr 	GetNextNonSpace 			; get the first character.
		beq 	MainCompileLoop 			; end of line, get next line.
		cmp 	#":"						; if : then loop back.
		beq 	_MCLSameLine
		cmp 	#";" 						; a stray ; between statements (e.g. GOSUB 970;) is
		beq 	_MCLSameLine 				; tolerated by BASIC, so skip it like a colon.
		jsr 	DCStatement 				; pass zero: what the statement starts with
		cmp 	#C64_REM 					; anything but a REM ends the head of the program,
		beq 	_MCLNotCode 				; where the program-wide #GPC words go
		sta 	gpcCodeSeen
_MCLNotCode:

		;
		;		A real statement follows. Checkpoint it for defer-to-runtime: remember the
		;		object write cursor and the compile-loop stack level, and arm SYNTAX-error
		;		deferral. If it then fails to compile with a SYNTAX error, CompilerErrorHandler
		;		rolls back to here and drops a runtime throw-stub in its place (see
		;		DeferStatementToRuntime) instead of aborting. Preserve A (the first character).
		;
		pha
		lda 	objPtr
		sta 	stmtRecoverObj
		lda 	objPtr+1
		sta 	stmtRecoverObj+1
		lda 	#1
		sta 	deferErrors
		pla
		tsx
		stx 	stmtRecoverSP
		;
		cmp 	#0 							; if ASCII then check for implied LET.
		bpl 	_MCLCheckAssignment

		ldx 	#CommandTables & $FF 		; do command tables.
		ldy 	#CommandTables >> 8
		jsr 	GeneratorProcess
		bcc 	_MCLNoHandler 				; a TOKEN the command tables do not know
		stz 	deferErrors 				; compiled OK -> disarm the deferral
		bra 	_MCLSameLine 				; keep trying to compile the line.

		;
		;		A RETIRED KEYWORD MUST NOT DEFER. Getting here means the first character was a
		;		TOKEN (>= $80, so the tokeniser knew the word) and no generator claimed it --
		;		which is a fact about the program, not a typo, because a misspelling arrives as
		;		ASCII and goes to _MCLCheckAssignment instead. Deferring it wrote a runtime
		;		throw-stub and said OK LOW CODE, so a source file left calling GP.STASH or GP.SORT
		;		after they moved to GP.ASM modules compiled clean and threw SYNTAX ERROR at an
		;		address, whenever it was first reached. That cost two hours on 01/09/26 and it
		;		was two separate files, one broken since 15d90eb with nobody noticing.
		;
		;		NOT IMPLEMENTED rather than SYNTAX, for the reason UnsupportedCompile already
		;		gives (gensupport.asm): the word is valid BASIC, so blaming the spelling sends
		;		the reader looking in the wrong place. Only ErrorV_syntax is deferrable, so
		;		naming a different error is what makes this abort -- see errorhandler.asm.
		;
_MCLNoHandler:
		.error_unimplemented

_MCLSyntax: 								; syntax error.
		.error_syntax
		;
		;		Implied assignment ?
		;
_MCLCheckAssignment:
		jsr 	CharIsNameStart 			; if no name starts here then syntax error
		bcc 	_MCLSyntax
		jsr 	CommandLETHaveFirst  		; LET first character, do assign
		stz 	deferErrors 				; assignment compiled OK -> disarm the deferral
		bra		_MCLSameLine 				; loop back.
		;
		;		End of compile, fix up GOTO/GOSUB etc., save it and exit.
		;
; ************************************************************************************************
;
;		Reached from CompilerErrorHandler when a statement failed to compile with a SYNTAX error
;		while deferral was armed. The stack is already unwound to stmtRecoverSP and the object
;		cursor rolled back to stmtRecoverObj, so just drop a single throw-stub in the statement's
;		place (raises SYNTAX ERROR at runtime, but only if reached) and carry on at the next
;		line -- the remainder of this line sits after the stub, so it can never run.
;
; ************************************************************************************************

DeferStatementToRuntime:
		jsr 	RecordDeferredLine 			; which line lost a statement, for the report above OK
		stz 	dcLastToken 				; a throw-stub falls through, whatever it replaced
		lda 	#PCD_CMD_DEFERROR
		jsr 	WriteCodeByte
		jmp 	MainCompileLoop 			; drop the rest of this source line: everything after the
										; stub is unreachable (it throws first), so read the next line.

; ************************************************************************************************
;
;		Note the BASIC line a statement has just been dropped from, so PrintDeferredLines can say
;		so above the OK banner (application/compiler/memreport.asm). deferLines holds the first
;		DEFER_MAX of them; deferCount counts every one, so a longer list stops and the count does
;		not.
;
;		ONE ENTRY A SOURCE LINE AT MOST. The caller drops the rest of the line and reads the next,
;		so a line cannot arrive here twice.
;
;		Safe to call: the stack is already unwound to stmtRecoverSP, which is statement-dispatch
;		level, and GetLineNumber leaves X alone (helpers/api.asm).
;
; ************************************************************************************************

RecordDeferredLine:
		lda 	deferCount
		cmp 	#DEFER_MAX
		bcs 	_RDLCount 					; table full: keep counting, stop listing
		asl 	a 							; two bytes an entry
		tax
		jsr 	GetLineNumber 				; YA = currentLineNumber
		sta 	deferLines,x
		tya
		sta 	deferLines+1,x
_RDLCount:
		inc 	deferCount
		bne 	_RDLExit
		dec 	deferCount 					; saturate rather than wrap back to none
_RDLExit:
		rts

SaveCodeAndExit:
		lda 	#13 						; end the line of dots this pass drew
		jsr 	PrintCharacter
		lda 	#BLC_CLOSEIN				; finish input.
		jsr 	CallAPIHandler
		;
		;		A BLOCK LEFT OPEN AT THE END OF THE SOURCE. FixBranches used to find this: it
		;		scanned forward for the closing token and ran off the end of the object. Nothing
		;		scans now, so the three stacks are asked directly -- which is a better answer
		;		anyway, since it costs a compare rather than a walk.
		;
		lda 	blockDepth 					; GP.DO
		ora 	ifDepth 					; GP.IF
		ora 	SelectDepth 				; GP.SELECT
		ora 	gpcDebugOpen 				; #GPC DEBUG_ON
		beq 	_SCEClosed
		.error_structure
_SCEClosed:

		lda 	#$00 						; end-of-program line = $FE00 for forward THEN / goto-past-end.
		ldy 	#$FE 						; Deliberately NOT $FFxx: STRFindLine treats any entry whose
		jsr 	STRMarkLine 				; line-number high byte is $FF as the end-of-table sentinel,
		lda 	#PCD_CMD_SHIFT 			; so only the $FFFF prologue line (the last entry) may use it.
		jsr 	WriteCodeByte 				; ($FE00 is above every real line and forward-THEN target.)
		lda 	#PCD_END & $FF 			; END is two bytes. PCD_EXIT stops the emulator.
		jsr 	WriteCodeByte
		;
		;		The implicit-DIM prologue. Unreachable by fall-through (the END above stops first);
		;		entered only by the GOTO $FFFF that StartCompiler emitted at the very top. It
		;		dimensions every undimensioned array, then jumps back to the first real line.
		;
		lda 	#$FF 						; prologue line = $FFFF (the largest line, marked last, so it
		ldy 	#$FF 						; is also the $FF end-of-table sentinel STRFindLine expects)
		jsr 	STRMarkLine
		jsr 	EmitImplicitDims
		lda 	implicitDimFirst 			; return to the first real line (or to the END marker
		sta 	branchTarget 				; at $FE00 if the program has none)
		lda 	implicitDimFirst+1
		sta 	branchTarget+1
		lda 	#PCD_CMD_GOTO
		jsr 	WriteBranchTo
		;
		lda 	#$FF 						; add end marker
		jsr 	WriteCodeByte
		;
		;		END OF A PASS. Both passes lay the object out -- the pool goes on, the regions are
		;		moved into place, the branches are resolved -- and then the finished object is
		;		checksummed. Pass one stops there and goes round again; everything below the
		;		comparison runs once.
		;
		jsr 	AsmFlushPool 				; append the GP.ASM blob pool AFTER the $FF end marker,
											; where nothing walks -- see commands/gpasmcode.asm
		lda 	dcPass 						; pass zero ends here, before anything is placed or
		bne 	_SCEPassZero 				; measured against the runtime
		lda 	passNumber
		bne 	_SCEPlaced
		jsr 	DCMeasure 					; pass one: how much shorter it came out than pass zero
		jsr 	GPBankRelocate 				; PASS ONE ONLY. It lifts each region out to the end
											; of the object and works out where they all go; pass
											; two is handed that and writes them there directly
		;
		;		AND THE TEXT GOES ON BEFORE THE LAYOUT IS SAVED, which is not an ordering nicety:
		;		each text bank is a REGION, in a bank of its own, with its own layout slot, and
		;		the layout is how pass two and ObjStreamClose find them. Written as low code, its
		;		bytes stream through the low buffer at an objPtr above everything the buffer has
		;		reached, and the streamer pads forward across the whole span the GP.BANKED regions
		;		occupy -- 65,535 bytes of filler in a 22K program, invisible to every check here
		;		because both passes do it identically. See commands/gpbstrflush.asm.
		;
		jsr 	BStrFlush
		jsr 	SaveLayout
		bra 	_SCEResolve
_SCEPlaced:
		jsr 	ClaimRegionTop 				; the layout itself was restored before this pass began
_SCEBankedText:
		;
		;		GP.BANKEDSTR's text goes on LAST, above every GP.BANKED region, as one more entry
		;		in the same table -- see commands/gpbstrflush.asm. Both passes write it and both
		;		must come out the same length, which is why it is here on both paths and not
		;		inside the pass-one branch above.
		;
		jsr 	BStrFlush
		;
		;		NEITHER PASS HAS AN OBJECT ANY MORE. Pass one only counts -- it works out where
		;		every line, block and region lands, and how long the whole thing is -- and pass
		;		two writes the answer straight into the file, resolving every branch where it
		;		writes it. FixBranches, which resolved them afterwards by walking the finished
		;		p-code, has nothing left to walk and is gone.
		;
		;		SO IS THE CHECKSUM, which compared the two objects. What the two passes still
		;		both produce is the tables the second one resolves out of, and those are checked
		;		instead: every line's address in STRMarkLine, every block end and alternative in
		;		commands/goto.asm, the GP.ASM pool's base in AsmFlushPool, and the length and
		;		variable space below.
		;
_SCEResolve:
		lda 	passNumber
		bne 	_SCEPassTwo
		;
		;		THE LENGTH IS THE LAST THING PASS ONE HAD TO FIND OUT, so this is where the
		;		application settles what follows from it -- how much of the runtime this program
		;		needs, where its object code lands, where its workspace starts. PROGRAM TOO BIG
		;		is that test, and it is here now rather than after the whole compile: a program
		;		with no room to run is refused before pass two writes a byte of it.
		;
		;		AND PASS TWO COMPILES AGAINST THEM: a GP.ASM blob's address is worked out from
		;		where the object will run, so the answers have to be in before it starts.
		;
		lda 	#BLC_ENDPASS1
		jsr 	CallAPIHandler
		bcc 	_SCEPassOne
		sec 								; too big, and it has already said so
		jmp 	ExitCompiler
		;
		;		Pass two: whatever the application still has in hand goes out, and then the two
		;		passes are compared.
		;
_SCEPassTwo:
		lda 	#BLC_ENDPASS2
		jsr 	CallAPIHandler
		bra 	_SCECompare

_SCEPassOne:
		lda 	passSum 					; what pass two now has to reproduce, exactly
		sta 	pass1Sum
		lda 	passSum+1
		sta 	pass1Sum+1
		lda 	objPtr
		sta 	pass1Len
		lda 	objPtr+1
		sta 	pass1Len+1
		lda 	freeVariableMemory 			; ...and the answer pass two writes into the operand
		sta 	pass1VarSpace 				; at the top of the program. STRReset zeroes the
		lda 	freeVariableMemory+1 		; original, so it has to be kept here.
		sta 	pass1VarSpace+1
		inc 	passNumber
		jmp 	CompilePass

		;
		;		Pass zero. It opened no object and was never measured against the runtime, so
		;		nothing it laid out is kept: pass one starts again from ResetPassState, and the
		;		application clears the GP usage marks pass zero made.
		;
_SCEPassZero:
		jsr 	DCSolve 					; which lines nothing reaches
		stz 	dcPass
		lda 	#BLC_ENDPASS0
		jsr 	CallAPIHandler
		jmp 	CompilePass

		;
		;		Pass two. The line table, the block tables and the pool base were checked where
		;		they were read, so by here they already agree; what is left is the length, the
		;		sum of what was emitted, and the variable space.
		;
_SCECompare:
		lda 	objPtr
		cmp 	pass1Len
		bne 	_SCEDiverged
		lda 	objPtr+1
		cmp 	pass1Len+1
		bne 	_SCEDiverged
		lda 	passSum 					; ...and every byte either pass emitted, bar the ones
		cmp 	pass1Sum 					; pass two alone could work out
		bne 	_SCEDiverged
		lda 	passSum+1
		cmp 	pass1Sum+1
		bne 	_SCEDiverged
		;
		;		And the variable space, which pass two wrote into the program before it had
		;		recomputed it -- the one figure that is not a byte of the object.
		;
		lda 	freeVariableMemory
		cmp 	pass1VarSpace
		bne 	_SCEDiverged
		lda 	freeVariableMemory+1
		cmp 	pass1VarSpace+1
		beq 	_SCEAgreed
		;
		;		The passes disagree, so some piece of compile state was carried from one into the
		;		other -- ResetPassState is missing something. The object is already on disk, and
		;		it is taken away again on the way out (ObjStreamAbort): an object built from two
		;		different compiles of the same source is exactly what this check exists to stop
		;		anyone running.
		;
_SCEDiverged:
		jsr 	CallErrorHandler
		.text 	"INTERNAL ERROR PASS COMPARE", 0

_SCEAgreed:
		lda 	#BLC_CLOSEOUT 				; close output store, which is already resolved
		jsr 	CallAPIHandler
		clc 								; CC = success

ExitCompiler:
		ldx 	compilerSP 					; reload SP and exit.
		txs
		rts

; ************************************************************************************************
;
;		Put every piece of state a compile accumulates back to where it started, so the next pass
;		sees exactly what the last one saw. Called once per pass, before a byte is read or
;		written.
;
;		THE STORAGE SECTION IS UNINITIALISED RAM (a .dsection at $0400, below the loaded file --
;		see common.inc), so most of this was already needed for the FIRST pass. What the second
;		pass adds is the two GP.ASM counters below, which live in the code section and so used to
;		arrive zeroed by the loader and never needed clearing again.
;
; ************************************************************************************************

ResetPassState:
		jsr 	STRReset 					; line number table, variable list, free variable memory
		jsr 	DCResetPass 				; the dead-code counts, and in pass zero its tables

		stz 	passSum 					; the sum of what this pass emits, and how many bytes
		stz 	passSum+1 					; of it are being stepped over
		stz 	sumSkip
		stz 	sumSkip+1
		stz 	SelectDepth 				; open GP.SELECTs, for the selector-variable stack
		stz 	blockDepth 					; GP.DO nesting -- a non-zero start makes every GOTO
											; emit an .unwind it does not need
		stz 	blockCount 					; ...and the ordinals handed to the blocks themselves,
		stz 	blockCount+1 				; which BOTH passes count out and must agree on
		stz 	altCount
		stz 	altCount+1
		stz 	ifDepth 					; no GP.IF open
		stz 	gpBankState 				; no GP.BANKED region seen yet, and nothing relocated.
		stz 	gpBankActive
		stz 	gpBankCount 				; MUST start at zero: it is the length of every region
											; table, so a stale byte walks all of them off the end.
		stz 	gpBankNumber 				; The last two are read unconditionally by the bootstrap
		stz 	gpBankRunBase 				; patch table, and gpBankRunBase derives from FreeMemory,
											; so left stale it writes a dead byte into a non-banked
											; object that MOVES when the compiler's own size changes.
		stz 	implicitDimCount
		stz 	implicitDimFirstSet
		stz 	clrCheckpoint 				; no CLR compiled yet -> no array is re-DIMmable
		stz 	clrCheckpoint+1
		stz 	deferErrors 				; not deferring compile errors until a statement arms it
		stz 	gpcCodeSeen 				; no statement yet but REMs
		stz 	gpcDebugOpen 				; no debug region open
		stz 	deferCount 					; and the report is this pass's, because dead-code removal
											; can leave a deferred line out of the final program
		lda 	#$00 						; default return target $FE00 (the END marker) so an
		sta 	implicitDimFirst 			; empty program's prologue just exits cleanly.
		lda 	#$FE
		sta 	implicitDimFirst+1
		;
		;		GP.ASM. The blob pool is rebuilt from scratch by each pass, and only pass two's
		;		reaches the object -- pass one's is stepped over in the checksum, which is what
		;		lets pass one leave every reference in it unresolved.
		;
		stz 	AsmPoolLen
		stz 	AsmPoolLen+1
		stz 	AsmRgnLen 					; ...and the banked blobs of the region open, if any
		stz 	AsmRgnLen+1
		;
		;		GP.BANKEDSTR, the same way: the group tables and the string pool are rebuilt from
		;		scratch by each pass and must come out identical, because the constants pass one
		;		pushed for every GP.BSTR are what pass two has to push again.
		;
		stz 	bstrGroupCount
		stz 	bstrStringCount
		stz 	bstrStringCount+1
		stz 	bstrPoolLen
		stz 	bstrPoolLen+1
		stz 	bstrState 					; no GP.BANKEDSTR block open
		jsr 	BStrResetPass 				; ...and every text bank's own counters, back to slot 0
											; THE SLOT -> BANK LIST IS NOT CLEARED HERE: the bootstrap
											; extension page carries it and goes out before pass two
											; reads a block
		;
		stz 	nextRegion 					; ...and pass two's place in the region layout
		stz 	regionOpen
		;
		;		PASS TWO STARTS WITH PASS ONE'S REGION LAYOUT ALREADY IN PLACE, because it needs
		;		it while it compiles and not merely afterwards: a branch that crosses into or out
		;		of a region is out by the difference between where the region sits and the $A000
		;		it runs at, and GPBankMakeOffset cannot correct that without the table. The lines
		;		above have just cleared the two fields that say a layout exists, so this goes last.
		;
		lda 	passNumber
		bne 	_RPSPassTwo
		stz 	bstrPages 					; PASS ONE STARTS WITH NO BANKED TEXT. The slot -> bank
		jsr 	BStrResetBankList 			; list is cleared HERE and not with the rest above,
											; because pass two has to inherit pass one's answer:
											; the bootstrap extension page carries the list and
											; goes out before pass two reads a block.
											;
											; It matters even to a program with no GP.BANKEDSTR
											; at all -- object.asm pokes the whole list into
											; every bootstrap, so left uninitialised it puts
											; different stale bytes in each build and two
											; compiles of one source stop matching.
		rts
_RPSPassTwo:
		;
		;		THE BANKED-TEXT REGION COMES BACK WITH THE REST OF THE LAYOUT, and it has to be
		;		here rather than at the end of the pass: the bootstrap extension page carries the
		;		region table and is written before pass two compiles anything, so a region entered
		;		at the end of pass two is entered after the table describing it has gone to disk.
		;		The program then loads with nothing copied to $A000 and dies at run time, having
		;		compiled clean. See commands/gpbstrflush.asm.
		;
		jsr 	RestoreLayout
		rts

; ************************************************************************************************
;
;		PASS TWO WRITES EACH GP.BANKED REGION STRAIGHT INTO ITS FINAL PLACE.
;
;		Pass one compiles a region where it appears and GPBankRelocate rotates it out to the end
;		of the object afterwards -- see the diagram in commands/gpbank.asm. So pass one has
;		already worked out where every region lands, and pass two is handed the answer: reaching
;		the GP.BANKED line it drops the entry bridge in low memory and moves the write cursor to
;		the region's address, and reaching the GP.ENDBANKED line it writes the exit bridge and
;		the region's end marker and moves the cursor back. Nothing is rotated.
;
;		THE SWITCH HAPPENS BEFORE THE LINE IS MARKED, which is why this is called from the main
;		loop and not from the GP.BANKED generator. A region begins ON the GP.BANKED line's marker
;		byte, so by the time the generator runs the marker has already been written -- into low
;		memory, where it does not belong.
;
;		Regions cannot nest and are placed in source order, so which one is next is an index
;		rather than a search.
;
; ************************************************************************************************

RegionSwitch:
		pha 								; STRMarkLine IS CALLED WITH THE LINE NUMBER IN YA --
		phx 								; GetLineNumber loaded it before the main loop reached
		phy 								; here -- so this has to hand A, X and Y back untouched
		jsr 	RegionSwitchWork
		ply
		plx
		pla
		rts

RegionSwitchWork:
		lda 	passNumber 					; pass one compiles inline and relocates afterwards,
		beq 	_RSDone 					; exactly as it always did
		lda 	regionOpen
		bne 	_RSClosing
		;
		;		Outside a region. Does this line open the next one ? gpBankLinesIn still holds
		;		pass one's answer at this point: pass two writes its own copy in the generator,
		;		which runs after this, and writes the same value.
		;
		lda 	nextRegion
		cmp 	layoutCount
		bcs 	_RSDone 					; every region is placed already
		asl 	a
		tax
		lda 	currentLineNumber
		cmp 	gpBankLinesIn,x
		bne 	_RSDone
		lda 	currentLineNumber+1
		cmp 	gpBankLinesIn+1,x
		bne 	_RSDone
		;
		;		It does. The entry bridge stays behind in low memory, where the region used to
		;		be, and the cursor moves to where the region goes.
		;
		phx 								; X IS THE REGION, and the bridge now resolves its own
		jsr 	_RSBridge 					; target -- which goes through GPBankMakeOffset, and
		plx 								; that works through X
		lda 	objPtr
		sta 	lowResume
		lda 	objPtr+1
		sta 	lowResume+1
		lda 	layoutStart,x
		sta 	objPtr
		lda 	layoutStart+1,x
		sta 	objPtr+1
		inc 	regionOpen
		lda 	#BLC_REGIONOPEN 			; the shared scratch bank belongs to this region now, and
		jsr 	CallAPIHandler 				; starts out as the page padding above its end marker
_RSDone:
		rts
		;
		;		Inside a region. Does this line close it ? The GP.ENDBANKED line's marker belongs
		;		in LOW memory -- it is the first byte of what follows the region, not the last
		;		byte of it -- so the region has to be finished off before that marker is written.
		;
_RSClosing:
		lda 	nextRegion
		asl 	a
		tax
		lda 	currentLineNumber
		cmp 	gpBankLinesOut,x
		bne 	_RSDone
		lda 	currentLineNumber+1
		cmp 	gpBankLinesOut+1,x
		bne 	_RSDone

		jsr 	_RSBridge
		lda 	#1 							; the region's own end marker, which pass one counts
		ldy 	#0 							; rather than writes
		jsr 	SumSkipYA
		lda 	#$FF
		jsr 	WriteCodeByte
		lda 	lowResume
		sta 	objPtr
		lda 	lowResume+1
		sta 	objPtr+1
		stz 	regionOpen
		lda 	#BLC_REGIONDONE 			; out to its own overlay while the bank still holds it, so
		jsr 	CallAPIHandler 				; the next region can have the bank
		inc 	nextRegion
		rts
;
;		Both bridges are GOTO THIS LINE, and that is the whole trick -- a region begins and ends
;		on a line marker, so both lines have a table entry pointing exactly at a boundary and
;		pass two resolves the bridges by the path it resolves every other branch. No new
;		opcode and no absolute operand. See the header in commands/gpbank.asm.
;
_RSBridge:
		lda 	#1 							; PASS TWO'S ALONE. Pass one writes no bridge at all --
		ldy 	#0 							; it counts the same three bytes in GPBankRelocate --
		jsr 	SumSkipYA 					; so neither the opcode nor its operand is summed
		lda 	currentLineNumber 			; both bridges go to the line the switch happens on:
		sta 	branchTarget 				; the entry one into the region, the exit one back out
		lda 	currentLineNumber+1
		sta 	branchTarget+1
		lda 	#PCD_CMD_GOTO
		jmp 	WriteBranchTo

; ************************************************************************************************
;
;		The layout pass one worked out, kept across the reset and handed back to pass two.
;
;		A BULK COPY RATHER THAN A SECOND CALCULATION. Pass two records region bounds of its own
;		as it compiles -- it has to, the generators are the same code -- but they describe where
;		it PUT things, which for gpBankEnds is not what the relocator means by the same name.
;		Overwriting the lot afterwards is shorter than teaching the generators the difference,
;		and it is pass one's figures that pass two and the bootstrap patcher want.
;
;
;		THE ALIGNMENT PADDING IS PASS TWO'S. It writes the gaps itself, on its way out of
;		ObjStreamClose, because there is no buffer left holding what pass one put there.
;
; ************************************************************************************************

SaveLayout:
		lda 	gpBankCount
		sta 	layoutCount
		beq 	_SLDone 					; no regions, nothing to keep
		asl 	a 							; the two-byte tables want the count doubled
		tax
_SLLoop:
		dex
		lda 	gpBankStarts,x
		sta 	layoutStart,x
		lda 	gpBankEnds,x
		sta 	layoutEnd,x
		txa
		bne 	_SLLoop

		ldx 	layoutCount
_SLByteLoop:
		dex
		lda 	gpBankPageCounts,x
		sta 	layoutPages,x
		lda 	gpBankCrossings,x
		sta 	layoutCross,x
		txa
		bne 	_SLByteLoop

		lda 	gpBankRunBase
		sta 	layoutRunBase
_SLDone:
		rts

RestoreLayout:
		lda 	layoutCount
		beq 	_RLDone 					; no regions, and nothing pass two did needs undoing
		sta 	gpBankCount
		asl 	a
		tax
_RLLoop:
		dex
		lda 	layoutStart,x
		sta 	gpBankStarts,x
		lda 	layoutEnd,x
		sta 	gpBankEnds,x
		txa
		bne 	_RLLoop

		ldx 	layoutCount
_RLByteLoop:
		dex
		lda 	layoutPages,x
		sta 	gpBankPageCounts,x
		lda 	layoutCross,x
		sta 	gpBankCrossings,x
		txa
		bne 	_RLByteLoop

		lda 	layoutRunBase
		sta 	gpBankRunBase
		lda 	#1 							; the layout is in place, which is what gpBankActive
		sta 	gpBankActive 				; says to everything that corrects an address
_RLDone:
		rts

; ************************************************************************************************
;
;		The object reaches the top of the LAST region, and pass two's write cursor came to rest
;		at the end of the low code -- the regions are above it and it did not write them last.
;		Pass one's length is that top, so take it back, or WriteObjectCode would stream the low
;		code and stop.
;
;		UNLESS THERE IS BANKED TEXT, because then pass one's length is one region FURTHER on --
;		or several. BStrFlush appends a region per text bank above every GP.BANKED one, so
;		pass1Len is the top of the LAST of them, not the top of the regions, and the FIRST of them
;		is the very next thing pass two writes.
;		Claiming the text's own top left BStrFlush winding the cursor BACKWARDS over its own
;		region, and the object stream answers a backward move by padding forward to it: 65,535
;		bytes of filler in a 22K program, with the length check none the wiser because both
;		passes did exactly the same thing. bstrStart is where pass one began the text, which is
;		the top of the regions, which is where pass two has to start it.
;
; ************************************************************************************************

ClaimRegionTop:
		lda 	bstrBankCount 				; a program has as many text regions as it names banks
		bne 	_CRTBankedText
		lda 	layoutCount
		beq 	_CRTDone 					; no regions, so the cursor is already the top
		lda 	pass1Len
		sta 	objPtr
		lda 	pass1Len+1
		sta 	objPtr+1
_CRTDone:
		rts
_CRTBankedText:
		lda 	bstrStart
		sta 	objPtr
		lda 	bstrStart+1
		sta 	objPtr+1
		rts

; ************************************************************************************************
;
;										Call API Functions
;
; ************************************************************************************************

CallAPIHandler:
		jmp 	(APIVector)

; ************************************************************************************************
;
;									Showing that it is working
;
;		A compile is minutes of silence otherwise, and the two passes look identical from the
;		outside, so each one names itself and then draws a dot every 64 source lines.
;
;		PRINTED THROUGH PrintCharacter, NEVER THROUGH CHROUT. During pass two the object file
;		is the selected output channel, so a bare $FFD2 would write these dots into the program
;		being compiled. BLC_PRINTCHAR selects the screen first -- see file-io/read.asm.
;
; ************************************************************************************************

PrintPassHeader:
		stz 	progressTick 				; each pass counts its own lines
		ldx 	#0
_PPHText:
		lda 	PassText,x
		beq 	_PPHNumber
		jsr 	PrintCharacter
		inx
		bra 	_PPHText
_PPHNumber:
		lda 	#'0' 						; pass zero, when dead code is being removed
		ldx 	dcPass
		bne 	_PPHShow
		lda 	passNumber 					; 0 and 1 on the inside, 1 and 2 on the screen
		clc
		adc 	#'1'
_PPHShow:
		jsr 	PrintCharacter
		lda 	#' '
		jmp 	PrintCharacter

; ************************************************************************************************
;
;		One dot per 64 source lines. A 4,000 line program draws 62 of them, which is a line and
;		a half in 40 columns -- often enough to look alive, rare enough not to fill the screen
;		or to cost anything measurable against compiling the line itself.
;
;		PRESERVES X AND Y. They hold the address of the line just read, which the caller hands
;		straight to ProcessNewLine.
;
; ************************************************************************************************

ShowProgress:
		inc 	progressTick
		lda 	progressTick
		and 	#63
		bne 	_SPDone
		lda 	#'.'
		jmp 	PrintCharacter
_SPDone:
		rts

PassText:									; no CR in front: the banner and the previous pass both
		.text 	'PASS ',0 					; leave the cursor at column 0

; ************************************************************************************************
;
;		Emit the runtime code that dimensions every registered undimensioned array to bound 10
;		(11 elements, 0..10) in each dimension -- exactly what interpreted BASIC does on first
;		use. Emitted once, into the prologue. Each list entry is 4 bytes: slot addr lo, slot addr
;		hi, element type, dimension count. The emitted sequence per array mirrors CommandDIM:
;		push the bound once per dimension, push the dimension count, push the type, DIM (which
;		builds the array and leaves its offset on the stack), then store that offset into the
;		array variable's slot.
;
; ************************************************************************************************

EmitImplicitDims:
		lda 	implicitDimCount
		bne 	_EIDGo
		rts 								; nothing undimensioned -> emit nothing.
_EIDGo:
		sta 	implicitDimEntries
		stz 	implicitDimIdx
_EIDLoop:
		ldx 	implicitDimIdx 				; dimension count for this array (registered >= 1)
		lda 	implicitDimList+3,x
		beq 	_EIDSkip 					; 0 = tombstoned: an explicit DIM took this array over,
		sta 	implicitDimN 				; so it dimensions it for real -- emit nothing here.
		sta 	implicitDimRem
_EIDPushBound:								; push the bound 10 once per dimension
		lda 	implicitDimRem
		beq 	_EIDPushed
		lda 	#10
		jsr 	PushIntegerA
		dec 	implicitDimRem
		bra 	_EIDPushBound
_EIDPushed:
		lda 	implicitDimN 				; push the dimension count
		jsr 	PushIntegerA
		ldx 	implicitDimIdx 				; push the element type
		lda 	implicitDimList+2,x
		jsr 	PushIntegerA
		.keyword PCD_DIM 					; build the array, leaving its offset on the stack
		ldx 	implicitDimIdx 				; store that offset into the array variable's slot
		lda 	implicitDimList+0,x
		ldy 	implicitDimList+1,x
		tax 								; X = addr lo, Y = addr hi
		lda 	#NSSIFloat+NSSIInt16 		; pretend int16, exactly as CommandDIM stores it
		sec
		jsr 	GetSetVariable
_EIDSkip:
		lda 	implicitDimIdx 				; advance to the next entry
		clc
		adc 	#4
		sta 	implicitDimIdx
		dec 	implicitDimEntries
		bne 	_EIDLoop
		rts

		.send code

		.section storage
compilerSP:									; stack pointer 6502 on entry.
		.fill 	1
APIVector: 									; call API here
		.fill 	2
compilerStartHigh:							; MSB of workspace start address
		.fill 	1
compilerEndHigh:							; MSB of workspace end address
		.fill 	1
;
;		The two passes. passNumber is 0 while the first is running and 1 for the second, and it
;		is the only thing that tells them apart -- everything else about a pass is identical, by
;		construction and by the checks listed at the head of this file.
;
passNumber:								; 0 = first pass, 1 = second
		.fill 	1
;
;		The progress dots. One goes to the screen every 64 source lines, so a pass that runs
;		for minutes shows that it is still moving rather than sitting there. Reset at the top
;		of each pass, and only the low six bits are ever looked at.
;
progressTick:								; source lines this pass has read
		.fill 	1
lineMarkerAt: 								; where the current line's PCD_NEWCMD_LINE byte went
		.fill 	2
passSum: 									; Fletcher-16 over what this pass emitted
		.fill 	2
sumSkip: 									; ...and how many bytes it is stepping over
		.fill 	2
		.send storage

;
;		The GP.BANKED layout, carried from pass one into pass two. The tables mirror the ones in
;		commands/gpbank.asm they are copied from, and they are in the CODE section for the same
;		reason: 6 bytes a region here and 13 there is 2,413 at 127 regions, and storage is a 1K
;		hole holding everything else besides. The code section is the compiler's own image and
;		is thrown away when the object is written, so a compiled program pays nothing for them.
;		The region table in commands/gpbank.asm carries the whole of the reasoning.
;
		.section code
layoutCount:								; regions pass one found and placed
		.fill 	1
layoutStart:								; where each one ended up
		.fill 	2*GPBANK_MAXREGIONS
layoutEnd:									; and one past where each one ends
		.fill 	2*GPBANK_MAXREGIONS
layoutPages:								; pages of each, for the bootstrap's table
		.fill 	GPBANK_MAXREGIONS
layoutCross:								; what a branch crossing into each one is out by
		.fill 	GPBANK_MAXREGIONS
layoutRunBase:								; the page the whole run of them starts at
		.fill 	1
;
;		Dead-code removal, in the code section for the same reason.
;
dcEnabled:									; nonzero unless NOSTRIP is set. Set by CompileCode,
		.fill 	1 							; like gpBankShared
dcPass:										; nonzero while pass zero runs: pass one's work, with
		.fill 	1 							; recording on
		.send code

		.section storage
nextRegion:									; which region pass two is looking for next
		.fill 	1
regionOpen:									; nonzero while pass two is writing into one
		.fill 	1
lowResume:									; where the low code left off, across a region
		.fill 	2
pass1Sum:									; what pass one came to, kept for the compare
		.fill 	2
pass1Len:									; pass one's object length, compared the same way
		.fill 	2
pass1VarSpace:								; what the variables came to -- zero while pass one is
		.fill 	2							; running, which is what it emits into _variable.space
;
;		Implicit array dimensioning. Interpreted BASIC auto-creates an array (0..10 per
;		dimension) the first time it is used without a DIM. We can't do that lazily -- this VM
;		has no branch that targets a point inside a line, so there is nowhere to put a per-access
;		"dimension it if it isn't yet" test. Instead every undimensioned array is registered here
;		as it is discovered, and a prologue at the very start of the program (jumped to before any
;		user code) dimensions them all once. See EmitImplicitDims and _GRTArray.
;
implicitDimCount:							; number of undimensioned arrays registered
		.fill 	1
implicitDimFirst:							; first real line number = where the prologue returns to
		.fill 	2
implicitDimFirstSet:						; nonzero once implicitDimFirst has been captured
		.fill 	1
implicitDimIdx:								; scratch: byte offset into the list while emitting
		.fill 	1
implicitDimEntries:							; scratch: entries left to emit
		.fill 	1
implicitDimN:								; scratch: dimension count of the array being emitted
		.fill 	1
implicitDimRem:								; scratch: bounds left to push for this array
		.fill 	1
implicitDimAddr:							; scratch: a variable slot address
		.fill 	2
implicitDimType:							; scratch: element type bits
		.fill 	1
implicitDimList:							; per entry: slot addr lo, slot addr hi, type, dim count
		.fill 	4*32 						; capacity 32 -- more than that falls back to the old error
deferErrors: 								; nonzero while a statement is compiling whose SYNTAX errors
		.fill 	1 							; should defer to a runtime throw-stub, not abort the compile
stmtRecoverSP: 							; 6502 stack level to unwind to when deferring a statement
		.fill 	1
stmtRecoverObj: 						; object write cursor to roll back to (discards partial code)
		.fill 	2

DEFER_MAX = 16 							; line numbers the report lists; the count is not capped

deferCount: 								; statements this pass lost to a deferred SYNTAX error,
		.fill 	1 							; saturating at 255
deferLines: 								; the BASIC line each of the first DEFER_MAX was on
		.fill 	2*DEFER_MAX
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
