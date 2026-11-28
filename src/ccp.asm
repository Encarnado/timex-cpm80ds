; =====================================================================
; CCP - DRI CP/M 2.2 Console Command Processor
; =====================================================================
;
; Standard DRI CCP, unmodified by TMX Portugal.
; Built-in commands: DIR, ERA, TYPE, SAVE, REN, USER.
; Loaded at E000h in the 20K FDD3000 CP/M system.
;
; =====================================================================

	include "cpm_equs.inc"


	org CCP_BASE

CCP_COLD:	; Cold entry: JP to ccp main (E35Ch)

; =====================================================================
; CCP - Console Command Processor (DRI CP/M 2.2)
; =====================================================================
;
; Binary:  cpm_system_tracks.bin offset 100h (2048 bytes)
; Origin:  E000h (CCP base in 20K CP/M system)
; Source:  OS2CCP.ASM (DRI, unmodified by TMX Portugal)
;
; The CCP is the user-facing shell of CP/M. It displays the drive
; prompt (A>), reads commands from the console, and either executes
; built-in commands (DIR, ERA, TYPE, SAVE, REN, USER) or loads a
; .COM file from disk into the TPA at 0100h and jumps to it.
;
; The CCP is reloaded from system tracks on every warm boot because
; transient programs overwrite it (CCP lives just above the TPA).
;
; Labels from DRI OS2CCP.ASM source (addresses are approximate --
; DRI source is 8080 mnemonics with relative labels, mapped by
; cross-referencing string positions and call patterns).
;
; =====================================================================
	jp CCP		; cold entry: jump to CCP main with SP init
	jp CCPSTART		; warm entry: skip SP init (called from GOCPM)

; BLOCK 'data_area' (start 0xe006 end 0xe08c)
data_area_first:
	defb 07fh		; max 127 chars in command buffer
COMLEN:	; Current command length (filled by BDOS func 10)
	defb 000h		; length filled by BDOS func 10 (read buffer)
COMBUF:	; Command input buffer (128 bytes)
	defm "                COPYRIGHT (C) 1979, DIGITAL RESEARCH  "	;e008
	defb 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h, 000h	;e03e  NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL, NUL
COMADDR:	; Pointer: next char to scan in COMBUF
	defb 008h, 0E0h	;e088
STADDR:	; Pointer: starting address of fillfcb request
	defb 000h	;e08a
data_area_last:
	defb 000h	;e08b
PRINTCHAR:	; BDOS func 2: print char in E
	ld e,a			; E = char to print, via BDOS func 2
	ld c,002h		; BDOS func 2: console output
	jp BDOS_VEC		;e08f
PRINTBC:	; Print string at BC until 00h terminator
	push bc			; save BC across print call (PRINTBC uses it as string ptr)
	call PRINTCHAR		;e093
	pop bc			;e096
	ret			;e097
CRLF:	; Print CR+LF
	ld a,00dh		; CR = carriage return (0Dh)
	call PRINTBC		;e09a
	ld a,00ah		; LF = line feed (0Ah)
	jp PRINTBC		;e09f
BLANK:	; Print space character
	ld a,020h		; space (20h) for column padding in DIR output
	jp PRINTBC		;e0a4
PRINT_LOOP:	; Print loop: output chars until 00h terminator
	push bc			; save BC, print CR/LF, then print NUL-terminated string
	call CRLF		;e0a8
	pop hl			;e0ab
PRINT_NEXT:	; Print: advance to next character
	ld a,(hl)		; fetch next char from string
	or a			; NUL terminator? -> return
	ret z			;e0ae
	inc hl			; advance string pointer
	push hl			;e0b0
	call PRINTCHAR		; print one char via PRINTCHAR
	pop hl			;e0b4
	jp PRINT_NEXT		;e0b5
RESETDSK:	; BDOS func 13: reset disk system
	ld c,00dh		; BDOS func 13: reset all drives (on ^C or cold start)
	jp BDOS_VEC		;e0ba
SELECT:	; BDOS func 14: select disk in E
	ld e,a			; BDOS func 14: select disk drive in E
	ld c,00eh		;e0be
	jp BDOS_VEC		;e0c0
SELECT_DISK:	; Select disk: BDOS func 14 with disk in C
	call BDOS_VEC		; LD C with disk number, call BDOS func 14 (select disk)
	ld (DIR_COLUMN_CNT),a		;e0c6
	inc a			;e0c9
	ret			;e0ca
OPEN:	; BDOS func 15: open file at DE
	ld c,00fh		; BDOS func 15: open file specified by FCB at DE
	jp SELECT_DISK		;e0cd
OPENC:	; Open command FCB (5Ch)
	xor a			; open the default command FCB at 005Ch
	ld (DIR_COUNT),a		;e0d1
	ld de,DTEFCB		;e0d4
	jp OPEN		;e0d7
CLOSE:	; BDOS func 16: close file at DE
	ld c,010h		; BDOS func 16: close file at DE
	jp SELECT_DISK		;e0dc
SEARCH:	; BDOS func 17: search first at DE
	ld c,011h		; BDOS func 17: search directory for first match at DE
	jp SELECT_DISK		;e0e1
SEARCHN:	; BDOS func 18: search next
	ld c,012h		; BDOS func 18: search for next matching directory entry
	jp SELECT_DISK		;e0e6
SEARCHCOM:	; Search for command file
	ld de,DTEFCB		; search specifically for .COM file in directory
	jp SEARCH		;e0ec
DELETE:	; BDOS func 19: delete file at DE
	ld c,013h		; BDOS func 19: delete all matching files
	jp BDOS_VEC		;e0f1
DELETE_FILE:	; Delete file: BDOS func 19 at DE
	call BDOS_VEC		;e0f4
	or a			;e0f7
	ret			;e0f8
DISKREAD_DO:	; Execute sequential read via BDOS func 20
	ld c,014h		;e0f9
	jp DELETE_FILE		;e0fb
DISKREAD:	; BDOS func 20: read sequential
	ld de,DTEFCB		; BDOS func 20: read next 128-byte sequential record
	jp DISKREAD_DO		;e101
DISKREADC:	; Read from command FCB
	ld c,015h		; read sequential from the command FCB
	jp DELETE_FILE		;e106
MAKE:	; BDOS func 22: create file at DE
	ld c,016h		; BDOS func 22: create new file at DE
	jp SELECT_DISK		;e10b
RENAME:	; BDOS func 23: rename file at DE
	ld c,017h		; BDOS func 23: rename file (old name at DE, new at DE+16)
	jp BDOS_VEC		;e110
GETUSER:	; BDOS func 32: get user code
	ld e,0ffh		; BDOS func 32, E=FFh: get current user number
SETUSER:	; BDOS func 32: set user code in E
	ld c,020h		; BDOS func 32: set user number to value in E
	jp BDOS_VEC		;e117
SAVEUSER:	; Save current user number to USESSION
	call GETUSER		; save current user number for session restore
	add a,a			;e11d
	add a,a			;e11e
	add a,a			;e11f
	add a,a			;e120
	ld hl,SAVE_PAGES		;e121
	or (hl)			;e124
	ld (CDISK),a		;e125
	ret			;e128
SETDISKA:	; Select disk A
	ld a,(SAVE_PAGES)		; select drive A (drive 0) as fallback
	ld (CDISK),a		;e12c
	ret			;e12f
TRANSLATE:	; Translate command to uppercase
	cp 061h			; translate all lowercase in command buffer to uppercase
	ret c			;e132
	cp 07bh			;e133
	ret nc			;e135
	and 05fh		;e136
	ret			;e138
READCOM:	; Read command line: BDOS func 10 into COMBUF
	ld a,(DESSION)		; BDOS func 10: read console line into COMBUF
	or a			;e13c
	jp z,READCOM_WRITE		;e13d
	ld a,(SAVE_PAGES)		;e140
	or a			;e143
	ld a,000h		;e144
	call nz,SELECT	;e146
	ld de,USESSION		;e149
	call OPEN		;e14c
	jp z,READCOM_WRITE		;e14f
	ld a,(COMFCB_NAME)		;e152
	dec a			;e155
	ld (COMREC),a		;e156
	ld de,USESSION		;e159
	call DISKREAD_DO		;e15c
	jp nz,READCOM_WRITE		;e15f
	ld de,COMLEN		;e162
	ld hl,DMA_DEFAULT		;e165
	ld b,080h		;e168
	call DIR_SEARCH		;e16a
	ld hl,COMFCB		;e16d
	ld (hl),000h		;e170
	inc hl			;e172
	dec (hl)		;e173
	ld de,USESSION		;e174
	call CLOSE		;e177
	jp z,READCOM_WRITE		;e17a
	ld a,(SAVE_PAGES)		;e17d
	or a			;e180
	call nz,SELECT	;e181
	ld hl,COMBUF		;e184
	call PRINT_NEXT		;e187
	call CSELECT		;e18a
	jp z,READCOM_SETUP		;e18d
	call DISKWRITE		;e190
	jp CCP_SET_STACK		;e193
READCOM_WRITE:	; Write submit file record during batch processing
	call DISKWRITE		;e196
	call SAVEUSER		;e199
	ld c,00ah		;e19c
	ld de,data_area_first	;e19e
	call BDOS_VEC		;e1a1
	call SETDISKA		;e1a4
READCOM_SETUP:	; Set up COMLEN/COMBUF for command input
	ld hl,COMLEN		;e1a7
	ld b,(hl)		;e1aa
READCOM_SCAN:	; Scan command buffer: skip leading spaces
	inc hl			;e1ab
	ld a,b			;e1ac
	or a			;e1ad
	jp z,READCOM_STORE		;e1ae
	ld a,(hl)		;e1b1
	call TRANSLATE		;e1b2
	ld (hl),a		;e1b5
	dec b			;e1b6
	jp READCOM_SCAN		;e1b7
READCOM_STORE:	; Store parsed character into command buffer
	ld (hl),a		;e1ba
	ld hl,COMBUF		;e1bb
	ld (COMADDR),hl		;e1be
	ret			;e1c1
CSELECT:	; Select current disk from CDISK
	ld c,00bh		; select the current disk from CDISK variable at 0004h
	call BDOS_VEC		;e1c4
	or a			;e1c7
	ret z			;e1c8
	ld c,001h		;e1c9
	call BDOS_VEC		;e1cb
	or a			;e1ce
	ret			;e1cf
GETDISK:	; BDOS func 25: get current disk
	ld c,019h		; BDOS func 25: return current disk number in A
	jp BDOS_VEC		;e1d2
SETDMABUFF:	; Set DMA to default buffer (0080h)
	ld de,DMA_DEFAULT		; set DMA to default 0080h buffer for disk reads
SETDMA:	; BDOS func 26: set DMA to DE
	ld c,01ah		; BDOS func 26: set DMA address in DE for disk I/O
	jp BDOS_VEC		;e1da
DISKWRITE:	; BDOS func 21: write sequential
	ld hl,DESSION		; BDOS func 21: write next 128-byte sequential record
	ld a,(hl)		;e1e0
	or a			;e1e1
	ret z			;e1e2
	ld (hl),000h		;e1e3
	xor a			;e1e5
	call SELECT		;e1e6
	ld de,USESSION		;e1e9
	call DELETE		;e1ec
	ld a,(SAVE_PAGES)		;e1ef
	jp SELECT		;e1f2
FILLFCB0:	; Parse filename into default FCB at 5Ch
	ld de,INTVEC		; parse command tail -> default FCB at 005Ch
	ld hl,0e800h		;e1f8
	ld b,006h		;e1fb
FILLFCB_CHAR:	; FillfCB: get next char from command tail
	ld a,(de)		;e1fd
	cp (hl)			;e1fe
	jp nz,0e3cfh		;e1ff
	inc de			;e202
	inc hl			;e203
	dec b			;e204
	jp nz,FILLFCB_CHAR		;e205
	ret			;e208
FILLFCB_NEWLINE:	; FillfCB: print CR/LF on parsing error
	call CRLF		;e209
	ld hl,(STADDR)		;e20c
FILLFCB_SCAN:	; FillfCB: scan for drive prefix (X:)
	ld a,(hl)		;e20f
	cp 020h			;e210
	jp z,FILLFCB_WILD		;e212
	or a			;e215
	jp z,FILLFCB_WILD		;e216
	push hl			;e219
	call PRINTCHAR		;e21a
	pop hl			;e21d
	inc hl			;e21e
	jp FILLFCB_SCAN		;e21f
FILLFCB_WILD:	; FillfCB: handle ? wildcard character
	ld a,03fh		;e222
	call PRINTCHAR		;e224
	call CRLF		;e227
	call DISKWRITE		;e22a
	jp CCP_SET_STACK		;e22d
FILLFCB:	; Parse filename from command tail into FCB at DE
	ld a,(de)		; parse filename from (COMADDR) into FCB at DE
	or a			;e231
	ret z			;e232
	cp 020h			;e233
	jp c,FILLFCB_NEWLINE		;e235
	ret z			;e238
	cp 03dh			;e239
	ret z			;e23b
	cp 05fh			;e23c
	ret z			;e23e
	cp 02eh			;e23f
	ret z			;e241
	cp 03ah			;e242
	ret z			;e244
	cp 03bh			;e245
	ret z			;e247
	cp 03ch			;e248
	ret z			;e24a
	cp 03eh			;e24b
	ret z			;e24d
	ret			;e24e
FILLFCB_EXT:	; FillfCB: parse filename extension
	ld a,(de)		; scan for drive prefix (A: B: etc.) in command tail
	or a			;e250
	ret z			;e251
	cp 020h			;e252
	ret nz			;e254
	inc de			;e255
	jp FILLFCB_EXT		;e256
SERIALIZE:	; DRI serial number check (copy protection)
	add a,l			;e259
	ld l,a			;e25a
	ret nc			;e25b
	inc h			;e25c
	ret			;e25d
COMERR:	; Command error: print "?" and file not found
	ld a,000h		;e25e
COMERR_PRINT:	; Print the error character
	ld hl,DTEFCB		;e260
	call SERIALIZE		;e263
	push hl			;e266
	push hl			;e267
	xor a			;e268
	ld (RESSION),a		;e269
	ld hl,(COMADDR)		;e26c
	ex de,hl		;e26f
	call FILLFCB_EXT		;e270
	ex de,hl		;e273
	ld (STADDR),hl		;e274
	ex de,hl		;e277
	pop hl			;e278
	ld a,(de)		;e279
	or a			;e27a
	jp z,SERIALIZE_CHK		;e27b
	sbc a,040h		;e27e
	ld b,a			;e280
	inc de			;e281
	ld a,(de)		;e282
	cp 03ah			;e283
	jp z,SERIALIZE_LOOP		;e285
	dec de			;e288
SERIALIZE_CHK:	; Serialize: check page count against saved value
	ld a,(SAVE_PAGES)		;e289
	ld (hl),a		;e28c
	jp FILLFCB_PAD		;e28d
SERIALIZE_LOOP:	; Serialize: comparison loop
	ld a,b			;e290
	ld (RESSION),a		;e291
	ld (hl),b		;e294
	inc de			;e295
FILLFCB_PAD:	; FillfCB: pad name with spaces (8 chars)
	ld b,008h		; pad remaining filename chars with spaces (max 8)
FILLFCB_CALL:	; FillfCB: recursive call for second filename
	call FILLFCB		; recursive call to parse second filename (for REN)
	jp z,FCB_ADVANCE		;e29b
	inc hl			;e29e
	cp 02ah			;e29f
	jp nz,FILLFCB_STORE2		;e2a1
	ld (hl),03fh		;e2a4
	jp FCB_PAD_DEC		;e2a6
FILLFCB_STORE2:	; FillfCB: store parsed char to FCB field
	ld (hl),a		; store parsed character byte into FCB field
	inc de			;e2aa
FCB_PAD_DEC:	; FillfCB: decrement pad counter
	dec b			;e2ab
	jp nz,FILLFCB_CALL		;e2ac
FCB_CALL_EXT:	; FillfCB: call extension parser
	call FILLFCB		; parse the extension (.COM, .SUB, etc.)
	jp z,FCB_EXT_LOOP		;e2b2
	inc de			;e2b5
	jp FCB_CALL_EXT		;e2b6
FCB_ADVANCE:	; FillfCB: advance source pointer
	inc hl			;e2b9
	ld (hl),020h		;e2ba
	dec b			;e2bc
	jp nz,FCB_ADVANCE		;e2bd
FCB_EXT_LOOP:	; FillfCB: extension 3-char loop
	ld b,003h		; B = 3: extension is 3 chars max
	cp 02eh			;e2c2
	jp nz,FCB_SKIP_SEP		;e2c4
	inc de			;e2c7
FCB_EXT_FILL:	; FillfCB: fill extension field
	call FILLFCB		;e2c8
	jp z,FCB_SKIP_SEP		;e2cb
	inc hl			;e2ce
	cp 02ah			;e2cf
	jp nz,FCB_STORE_BYTE		;e2d1
	ld (hl),03fh		;e2d4
	jp FCB_DEC_COUNT		;e2d6
FCB_STORE_BYTE:	; FillfCB: store one byte to FCB
	ld (hl),a		;e2d9
	inc de			;e2da
FCB_DEC_COUNT:	; FillfCB: decrement field counter
	dec b			;e2db
	jp nz,FCB_EXT_FILL		;e2dc
FCB_NEXT_CHAR:	; FillfCB: process next filename char
	call FILLFCB		; get next char from command tail for extension
	jp z,FCB_EXT_PAD		;e2e2
	inc de			;e2e5
	jp FCB_NEXT_CHAR		;e2e6
FCB_SKIP_SEP:	; FillfCB: skip separator
	inc hl			;e2e9
	ld (hl),020h		;e2ea
	dec b			;e2ec
	jp nz,FCB_SKIP_SEP		;e2ed
FCB_EXT_PAD:	; FillfCB: extension pad with spaces
	ld b,003h		; pad extension with spaces if shorter than 3 chars
FCB_EXT_ADVANCE:	; FillfCB: advance past extension
	inc hl			;e2f2
	ld (hl),000h		;e2f3
	dec b			;e2f5
	jp nz,FCB_EXT_ADVANCE		;e2f6
	ex de,hl		;e2f9
	ld (COMADDR),hl		;e2fa
	pop hl			;e2fd
	ld bc,0000bh		;e2fe
FCB_NEXT_FIELD:	; FillfCB: advance to next FCB field
	inc hl			;e301
	ld a,(hl)		;e302
	cp 03fh			;e303
	jp nz,FCB_FIELD_DEC		;e305
	inc b			;e308
FCB_FIELD_DEC:	; FillfCB: decrement field loop counter
	dec c			;e309
	jp nz,FCB_NEXT_FIELD		;e30a
	ld a,b			;e30d
	or a			;e30e
	ret			;e30f

; BLOCK 'str_and_dispatch' (start 0xe310 end 0xe358)
str_and_dispatch_first:
	defb 044h		; command names (4 chars each): DIR ERA TYPE SAVE REN USER
	defm "IR ERA TYPESAVEREN USER"	;e311
INTVEC:	; Intrinsic command dispatch vector table
	defb 08dh		; DW handler addresses: one per built-in command
	defb 016h, 013h, 000h, 0EDh, 02Fh	;e329
INTRINSIC:	; Intrinsic command scanner: match against CMDTBL
	defb 021h		; compare command against each CMDTBL entry (4-byte match)
	defb 010h, 0E3h, 00Eh, 000h, 079h	;e32f
	defb 0feh		; all 4 chars matched: dispatch to handler via PCHL
	defb 006h, 0D0h, 011h, 0CEh, 0E7h, 006h, 004h	;e335
	defb 01ah		; compare one character of command name
	defb 0BEh, 0C2h, 04Fh, 0E3h, 013h, 023h, 005h, 0C2h	;e33d
	defb 03Ch, 0E3h, 01Ah, 0FEh, 020h, 0C2h, 054h, 0E3h	;e345
	defb 079h, 0C9h	;e34d
	defb 023h		; advance to next entry in command table
	defb 005h		; exhausted table: not intrinsic, try .COM file
	defb 0C2h, 04Fh, 0E3h	;e351
	defb 00ch		; increment command table index
	defb 0C3h, 033h	;e355
str_and_dispatch_last:
	defb 0E3h	;e357
CCPSTART:	; CCP start: clear command, set up drive prompt
	xor a			; clear command length, prepare for new input
	ld (COMLEN),a		; zero out COMLEN (no command yet)
CCP:	; CCP main entry: select disk, print prompt, read cmd
	ld sp,DESSION		; set SP to top of CCP workspace (stack above CCP code)
	push bc			;e35f
	ld a,c			; C = disk+user byte from GOCPM: extract disk (low 4 bits)
	rra			; rotate right 4 times: user number -> low nibble
	rra			;e362
	rra			;e363
	rra			;e364
	and 00fh		; mask to 4 bits: user number 0-15
	ld e,a			; E = user number for BDOS func 32
	call SETUSER		; set user number via BDOS
	call RESETDSK		; reset disk system (BDOS func 13)
	ld (DESSION),a		; save current disk number to session variable
	pop bc			;e371
	ld a,c			; extract disk number (low 4 bits of original C)
	and 00fh		; mask to 4 bits: disk 0-3 = A-D
	ld (SAVE_PAGES),a		; save as current working disk
	call SELECT		; select the working disk via BDOS
	ld a,(COMLEN)		;e37b
	or a			;e37e
	jp nz,CCP_SUBMIT_DMA		;e37f
CCP_SET_STACK:	; CCP: set stack pointer to DESSION area
	ld sp,DESSION		; set CCP stack pointer for command execution
	call CRLF		;e385
	call GETDISK		; get current disk number for prompt
	add a,041h		; add "A" (41h) to convert to drive letter
	call PRINTCHAR		;e38d
	ld a,03eh		; print ">" prompt character
	call PRINTCHAR		; check if $$$.SUB batch file is active
	call READCOM		;e395
CCP_SUBMIT_DMA:	; CCP: set DMA to 0080h for submit read
	ld de,DMA_DEFAULT		; set DMA for reading submit file record
	call SETDMA		;e39b
	call GETDISK		;e39e
	ld (SAVE_PAGES),a		;e3a1
	call COMERR		;e3a4
	call nz,FILLFCB_NEWLINE		;e3a7
	ld a,(RESSION)		;e3aa
	or a			;e3ad
	jp nz,USER_SET		;e3ae
CCP_TRY_INTRIN:	; CCP: try intrinsic command match
	call INTRINSIC		; try matching command against intrinsic table
	ld hl,CCP_CLEAR_SUB		;e3b4
	ld e,a			;e3b7
	ld d,000h		;e3b8
	add hl,de		;e3ba
	add hl,de		;e3bb
	ld a,(hl)		;e3bc
	inc hl			;e3bd
	ld h,(hl)		;e3be
	ld l,a			;e3bf
	jp (hl)			;e3c0
CCP_CLEAR_SUB:	; CCP: clear submit-active flag
	ld (hl),a		; clear submit-active flag after processing
	call po,ERASE_CMD	;e3c2
	ld e,l			; empty command: return to prompt without action
	push hl			;e3c6
	xor l			;e3c7
	push hl			;e3c8
	djnz CCP_TRY_INTRIN		;e3c9
	adc a,(hl)		;e3cb
	and 0a5h		;e3cc
	and 021h		;e3ce
	di			;e3d0
	halt			;e3d1
	ld (CCP_COLD),hl		;e3d2
	ld hl,CCP_COLD		;e3d5
	jp (hl)			;e3d8
DIRECT:	; Direct command: load and execute .COM file
	ld bc,RDERR_MSG		; try to load and execute .COM file from disk
	jp PRINT_LOOP		;e3dc
RDERR_MSG:	; String: "READ ERROR"
	defm "READ ERROR"	;E3DF
	nop			;e3e9
LOADCOM:	; Load transient command: open file, read into TPA
	ld bc,NOFILE_MSG		; open .COM file, begin loading into TPA at 0100h
	jp PRINT_LOOP		;e3ed
NOFILE_MSG:	; String: "NO FILE"
	defm "NO FILE"	;E3F0
	nop			;e3f7
LOADCOM_READ:	; Read .COM file loop: sequential reads into TPA
	call COMERR		; sequential read loop: load 128-byte records
	ld a,(RESSION)		;e3fb
	or a			;e3fe
	jp nz,FILLFCB_NEWLINE		;e3ff
	ld hl,DTEFCB_NAME		;e402
	ld bc,0000bh		;e405
LOAD_CHECK_EOF:	; Load: check for end of .COM file
	ld a,(hl)		; check if file has been fully read (BDOS returns NZ at EOF)
	cp 020h			;e409
	jp z,LOAD_READ_SEC		;e40b
	inc hl			;e40e
	sub 030h		;e40f
	cp 00ah			;e411
	jp nc,FILLFCB_NEWLINE		;e413
	ld d,a			;e416
	ld a,b			;e417
	and 0e0h		;e418
	jp nz,FILLFCB_NEWLINE		;e41a
	ld a,b			;e41d
	rlca			;e41e
	rlca			;e41f
	rlca			;e420
	add a,b			;e421
	jp c,FILLFCB_NEWLINE		;e422
	add a,b			;e425
	jp c,FILLFCB_NEWLINE		;e426
	add a,d			;e429
LOAD_BAD_FCB:	; Load: bad FCB, print error
	jp c,FILLFCB_NEWLINE		; bad FCB (parsing error): print error and return to prompt
	ld b,a			;e42d
	dec c			;e42e
	jp nz,LOAD_CHECK_EOF		;e42f
	ret			;e432
LOAD_READ_SEC:	; Load: read one sector of .COM file
	ld a,(hl)		; read one sector of .COM file into TPA
	cp 020h			;e434
	jp nz,FILLFCB_NEWLINE		;e436
	inc hl			;e439
LOAD_DEC_COUNT:	; Load: decrement sector counter
	dec c			; decrement remaining sector count
	jp nz,LOAD_READ_SEC		;e43b
	ld a,b			;e43e
	ret			;e43f
DIR_CMD:	; DIR: list matching directory entries
	ld b,003h		; DIR: B=3, copy FCB filename for search
DIR_SEARCH:	; DIR: search for next matching entry
	ld a,(hl)		; search directory for first matching entry
	ld (de),a		;e443
	inc hl			;e444
	inc de			;e445
	dec b			;e446
	jp nz,DIR_SEARCH		;e447
	ret			;e44a
DIR_PRINT:	; DIR: format and print directory entry
	ld hl,DMA_DEFAULT		; found entry: extract and format it for display
	add a,c			;e44e
	call SERIALIZE		;e44f
	ld a,(hl)		;e452
	ret			;e453
DIR_COLUMN:	; DIR: handle column formatting
	xor a			; 4 columns per line: check if line is full
	ld (DTEFCB),a		;e455
	ld a,(RESSION)		;e458
	or a			;e45b
	ret z			;e45c
	dec a			;e45d
	ld hl,SAVE_PAGES		;e45e
	cp (hl)			;e461
	ret z			;e462
	jp SELECT		;e463
DIR_DONE:	; DIR: print file count summary
	ld a,(RESSION)		; no more entries: print file count
	or a			;e469
	ret z			;e46a
	dec a			;e46b
	ld hl,SAVE_PAGES		;e46c
	cp (hl)			;e46f
	ret z			;e470
	ld a,(SAVE_PAGES)		;e471
	jp SELECT		;e474
	call COMERR		;e477
	call DIR_COLUMN		;e47a
	ld hl,DTEFCB_NAME		;e47d
	ld a,(hl)		;e480
	cp 020h			;e481
	jp nz,DIR_INIT_COL		;e483
	ld b,00bh		;e486
DIR_FILL_WILD:	; DIR: fill FCB with ? (match all)
	ld (hl),03fh		; fill FCB with "?" wildcards to match all files
	inc hl			;e48a
	dec b			;e48b
	jp nz,DIR_FILL_WILD		;e48c
DIR_INIT_COL:	; DIR: init column counter to 0
	ld e,000h		; init column counter E=0 (first column)
	push de			;e491
	call SEARCHCOM		;e492
	call z,LOADCOM	;e495
DIR_CHECK_NEXT:	; DIR: check if more entries to display
	jp z,DIR_NEXT		; BDOS returned FFh? -> no more entries
	ld a,(DIR_COLUMN_CNT)		;e49b
	rrca			;e49e
	rrca			;e49f
	rrca			;e4a0
	and 060h		;e4a1
	ld c,a			;e4a3
	ld a,00ah		;e4a4
	call DIR_PRINT		;e4a6
	rla			;e4a9
	jp c,DIR_RESELECT		;e4aa
	pop de			;e4ad
	ld a,e			;e4ae
	inc e			;e4af
	push de			;e4b0
	and 003h		;e4b1
	push af			;e4b3
	jp nz,DIR_SPACE1		;e4b4
	call CRLF		;e4b7
	push bc			;e4ba
	call GETDISK		;e4bb
	pop bc			;e4be
	add a,041h		;e4bf
	call PRINTBC		;e4c1
	ld a,03ah		;e4c4
	call PRINTBC		;e4c6
	jp DIR_SPACE2		;e4c9
DIR_SPACE1:	; DIR: print space between name and ext
	call BLANK		; print space separator between name and extension
	ld a,03ah		;e4cf
	call PRINTBC		;e4d1
DIR_SPACE2:	; DIR: print space between entries
	call BLANK		; print space between column entries
	ld b,001h		;e4d7
DIR_CHECK_COL:	; DIR: check column count for line wrap
	ld a,b			; check column: 4 entries per line? -> CR/LF for new line
	call DIR_PRINT		;e4da
	and 07fh		;e4dd
	cp 020h			;e4df
	jp nz,DIR_PRINT_ENT		;e4e1
	pop af			;e4e4
	push af			;e4e5
	cp 003h			;e4e6
	jp nz,DIR_PAD_CHAR		;e4e8
	ld a,009h		;e4eb
	call DIR_PRINT		;e4ed
	and 07fh		;e4f0
	cp 020h			;e4f2
	jp z,DIR_RESTORE		;e4f4
DIR_PAD_CHAR:	; DIR: space character for padding
	ld a,020h		; pad character: space (20h) for alignment
DIR_PRINT_ENT:	; DIR: print one formatted entry
	call PRINTBC		;e4f9
	inc b			;e4fc
	ld a,b			;e4fd
	cp 00ch			;e4fe
	jp nc,DIR_RESTORE		;e500
	cp 009h			;e503
	jp nz,DIR_CHECK_COL		;e505
	call BLANK		;e508
	jp DIR_CHECK_COL		;e50b
DIR_RESTORE:	; DIR: restore state after entry print
	pop af			;e50e
DIR_RESELECT:	; DIR: reselect original disk
	call CSELECT		;e50f
	jp nz,DIR_NEXT		;e512
	call SEARCHN		;e515
	jp DIR_CHECK_NEXT		;e518
DIR_NEXT:	; DIR: advance to next directory entry
	pop de			;e51b
	jp LOAD_DONE		;e51c
ERASE_CMD:	; ERA: erase files (with "ALL (Y/N)?" confirm for *.*)
	call COMERR		; ERA: parse filename, delete matching files from directory
	cp 00bh			;e522
	jp nz,DIR_NEWLINE		;e524
	ld bc,ALLQ_MSG		;e527
	call PRINT_LOOP		;e52a
	call READCOM		;e52d
	ld hl,COMLEN		;e530
	dec (hl)		;e533
	jp nz,CCP_SET_STACK		;e534
	inc hl			;e537
	ld a,(hl)		;e538
	cp 059h			;e539
	jp nz,CCP_SET_STACK		;e53b
	inc hl			;e53e
	ld (COMADDR),hl		;e53f
DIR_NEWLINE:	; DIR: start new output line
	call DIR_COLUMN		; check if *.* (erase all) -> requires Y/N confirmation
	ld de,DTEFCB		;e545
	call DELETE		;e548
	inc a			;e54b
	call z,LOADCOM	;e54c
	jp LOAD_DONE		;e54f
ALLQ_MSG:	; String: "ALL (Y/N)?"
	defm "ALL (Y/N)?"	;E552
	nop			;e55c
	call COMERR		;e55d
	jp nz,FILLFCB_NEWLINE		;e560
	call DIR_COLUMN		;e563
	call OPENC		;e566
	jp z,TYPE_EOF_CHECK		;e569
	call CRLF		;e56c
	ld hl,TESSION		;e56f
	ld (hl),0ffh		;e572
TYPE_CMD:	; TYPE: display file contents to console
	ld hl,TESSION		; call BDOS func 19 (delete) with FCB at DE
	ld a,(hl)		; load current record position from FCB
	cp 080h			; past end of 128-byte record? -> read next from disk
	jp c,TYPE_READ_LOOP		;e57a
	push hl			;e57d
	call DISKREAD		; BDOS func 20: read next sequential record into DMA
	pop hl			;e581
	jp nz,TYPE_CHAR_LOOP		; read failed (NZ)? -> check if actual error or just EOF
	xor a			; reset record position to start of new record
	ld (hl),a		;e586
TYPE_READ_LOOP:	; TYPE: read + display loop (128-byte records)
	inc (hl)		; advance position counter within current record
	ld hl,DMA_DEFAULT		;e588
	call SERIALIZE		;e58b
	ld a,(hl)		;e58e
	cp 01ah			; fetch character from record buffer
	jp z,LOAD_DONE		;e591
	call PRINTCHAR		; print the character to console via PRINTCHAR
	call CSELECT		; check for ^C console break (user abort)
	jp nz,LOAD_DONE		; loop back to display next character
	jp TYPE_CMD		;e59d
TYPE_CHAR_LOOP:	; TYPE: output each character until end of record
	dec a			; TYPE complete: return to CCP
	jp z,LOAD_DONE		;e5a1
	call DIRECT		;e5a4
TYPE_EOF_CHECK:	; TYPE: check for Ctrl-Z (1Ah) EOF marker
	call DIR_DONE		;e5a7
	jp FILLFCB_NEWLINE		;e5aa
	call LOADCOM_READ		;e5ad
	push af			;e5b0
	call COMERR		;e5b1
	jp nz,FILLFCB_NEWLINE		;e5b4
	call DIR_COLUMN		;e5b7
	ld de,DTEFCB		;e5ba
	push de			;e5bd
	call DELETE		;e5be
	pop de			;e5c1
	call MAKE		;e5c2
	jp z,SAVE_NOSPACE		;e5c5
	xor a			;e5c8
	ld (DIR_COUNT),a		;e5c9
	pop af			;e5cc
	ld l,a			;e5cd
	ld h,000h		;e5ce
	add hl,hl		;e5d0
	ld de,00100h		;e5d1
TYPE_DONE:	; TYPE: file displayed, return
	ld a,h			;e5d4
	or l			;e5d5
	jp z,SAVE_CMD		;e5d6
	dec hl			;e5d9
	push hl			;e5da
	ld hl,DMA_DEFAULT		;e5db
	add hl,de		;e5de
	push hl			;e5df
	call SETDMA		;e5e0
	ld de,DTEFCB		;e5e3
	call DISKREADC		;e5e6
	pop de			;e5e9
	pop hl			;e5ea
	jp nz,SAVE_NOSPACE		;e5eb
	jp TYPE_DONE		;e5ee
SAVE_CMD:	; SAVE nn filename: save memory pages to disk
	ld de,DTEFCB		; SAVE nn filename: parse page count from command tail
	call CLOSE		;e5f4
	inc a			;e5f7
	jp nz,SAVE_LOOP		;e5f8
SAVE_NOSPACE:	; SAVE: no space on disk
	ld bc,NOSPACE_MSG		; BDOS func 22 (make/create): allocate directory entry
	call PRINT_LOOP		; create returned FFh? -> "NO SPACE" on disk
SAVE_LOOP:	; SAVE: write 128-byte records loop
	call SETDMABUFF		; set DMA to start of TPA (0100h) for first write
	jp LOAD_DONE		;e604
NOSPACE_MSG:	; String: "NO SPACE"
	defm "NO SPACE"	;E607
	nop			;e60f
	call COMERR		; B = page counter (256 bytes = 2 records per page)
	jp nz,FILLFCB_NEWLINE		; write inner loop: 2 sequential writes per page
	ld a,(RESSION)		;e616
	push af			;e619
	call DIR_COLUMN		;e61a
	call SEARCHCOM		;e61d
	jp nz,USER_CMD		;e620
	ld hl,DTEFCB		;e623
	ld de,SUBMIT_FCB2		;e626
	ld b,010h		;e629
	call DIR_SEARCH		;e62b
	ld hl,(COMADDR)		;e62e
	ex de,hl		;e631
	call FILLFCB_EXT		;e632
	cp 03dh			;e635
	jp z,REN_CMD		;e637
	cp 05fh			;e63a
	jp nz,REN_ERR		;e63c
REN_CMD:	; REN: rename file (new=old syntax)
	ex de,hl		; REN new=old: parse both names, copy to FCB halves
	inc hl			;e640
	ld (COMADDR),hl		;e641
	call COMERR		;e644
	jp nz,REN_ERR		;e647
	pop af			;e64a
	ld b,a			;e64b
	ld hl,RESSION		;e64c
	ld a,(hl)		;e64f
	or a			;e650
	jp z,REN_COPY		;e651
	cp b			;e654
	ld (hl),b		;e655
	jp nz,REN_ERR		;e656
REN_COPY:	; REN: copy old name into FCB second half
	ld (hl),b		;e659
	xor a			;e65a
	ld (DTEFCB),a		;e65b
REN_SEARCH:	; REN: check new name does not already exist
	call SEARCHCOM		; check that new filename doesnt already exist on disk
	jp z,REN_DO		;e661
	ld de,DTEFCB		;e664
	call RENAME		;e667
	jp LOAD_DONE		;e66a
REN_DO:	; REN: execute rename via BDOS
	call LOADCOM		; execute rename via BDOS func 23
	jp LOAD_DONE		;e670
REN_ERR:	; REN: file not found error
	call DIR_DONE		; file not found: print error
	jp FILLFCB_NEWLINE		;e676
USER_CMD:	; USER: set or display user number (0-15)
	ld bc,USER_SHOW		; USER nn: parse number, or display current if no arg
	call PRINT_LOOP		;e67c
	jp LOAD_DONE		;e67f
USER_SHOW:	; USER: display current user number
	ld b,(hl)		; no argument: display current user number as decimal
	ld c,c			;e683
	ld c,h			;e684
	ld b,l			;e685
	jr nz,LOAD_COM_OPEN		;e686
	ld e,b			;e688
	ld c,c			;e689
	ld d,e			;e68a
	ld d,h			;e68b
	ld d,e			;e68c
	nop			;e68d
	call LOADCOM_READ		;e68e
	cp 010h			;e691
	jp nc,FILLFCB_NEWLINE		;e693
	ld e,a			;e696
	ld a,(DTEFCB_NAME)		;e697
	cp 020h			;e69a
	jp z,FILLFCB_NEWLINE		;e69c
	call SETUSER		;e69f
	jp LOAD_COMERR		;e6a2
USER_SET:	; USER: parse and set new user number
	call FILLFCB0		; parse user number from command tail
	ld a,(DTEFCB_NAME)		;e6a8
	cp 020h			;e6ab
	jp nz,LOAD_COM_SETUP		;e6ad
	ld a,(RESSION)		; set new user number via BDOS func 32
	or a			;e6b3
	jp z,LOAD_COMERR		;e6b4
	dec a			;e6b7
	ld (SAVE_PAGES),a		;e6b8
	call SETDISKA		;e6bb
	call SELECT		;e6be
	jp LOAD_COMERR		;e6c1
LOAD_COM_SETUP:	; Set up FCB for .COM file loading
	ld de,SUBMIT_ACTIVE		; append ".COM" extension to filename in FCB
	ld a,(de)		;e6c7
	cp 020h			;e6c8
	jp nz,FILLFCB_NEWLINE		;e6ca
LOAD_COM_OPEN:	; Open .COM file, read into TPA
	push de			; open .COM file via BDOS func 15
	call DIR_COLUMN		;e6ce
	pop de			;e6d1
	ld hl,COM_EXT		;e6d2
	call DIR_CMD		; open failed? -> file not found
	call OPENC		;e6d8
	jp z,LOAD_COM_ERR		;e6db
	ld hl,00100h		;e6de
LOAD_COM_READ:	; Read .COM file sectors into memory
	push hl			; read loop: load 128-byte records into TPA at 0100h+
	ex de,hl		;e6e2
	call SETDMA		;e6e3
	ld de,DTEFCB		;e6e6
	call DISKREAD_DO		;e6e9
	jp nz,LOAD_COM_NEXT		;e6ec
	pop hl			;e6ef
	ld de,DMA_DEFAULT		; advance DMA by 128 for next record
	add hl,de		;e6f3
	ld de,CCP_COLD		;e6f4
	ld a,l			;e6f7
	sub e			;e6f8
	ld a,h			;e6f9
	sbc a,d			;e6fa
	jp nc,LOAD_BADLOAD		;e6fb
	jp LOAD_COM_READ		;e6fe
LOAD_COM_NEXT:	; Advance DMA, read next sector
	pop hl			; check if DMA overflowed past BDOS (file too large)
	dec a			;e702
	jp nz,LOAD_BADLOAD		;e703
	call DIR_DONE		;e706
	call COMERR		;e709
	ld hl,RESSION		;e70c
	push hl			;e70f
	ld a,(hl)		; all records loaded: prepare to execute the program
	ld (DTEFCB),a		;e711
	ld a,010h		;e714
	call COMERR_PRINT		;e716
	pop hl			;e719
	ld a,(hl)		;e71a
	ld (SUBMIT_FCB2),a		;e71b
	xor a			;e71e
	ld (DIR_COUNT),a		;e71f
	ld de,FCB		;e722
	ld hl,DTEFCB		;e725
	ld b,021h		;e728
	call DIR_SEARCH		;e72a
	ld hl,COMBUF		;e72d
LOAD_COM_EXEC:	; File loaded: set up and execute
	ld a,(hl)		; set DMA back to default 0080h before running .COM
	or a			;e731
	jp z,LOAD_COM_RUN		;e732
	cp 020h			;e735
	jp z,LOAD_COM_RUN		;e737
	inc hl			;e73a
	jp LOAD_COM_EXEC		;e73b
LOAD_COM_RUN:	; JP to 0100h (run loaded .COM)
	ld b,000h		; JP 0100h: transfer control to the loaded program
	ld de,00081h		;e740
LOAD_COM_USER:	; Check user number for loaded command
	ld a,(hl)		; check user number matches for the loaded command
	ld (de),a		;e744
	or a			;e745
	jp z,LOAD_COM_FAIL		;e746
	inc b			;e749
	inc hl			;e74a
	inc de			;e74b
	jp LOAD_COM_USER		;e74c
LOAD_COM_FAIL:	; Load failed: file not found
	ld a,b			; .COM not found: print "?" error and return
	ld (DMA_DEFAULT),a		;e750
	call CRLF		;e753
	call SETDMABUFF		;e756
	call SAVEUSER		;e759
	call 00100h		;e75c
	ld sp,DESSION		;e75f
	call SETDISKA		;e762
	call SELECT		;e765
	jp CCP_SET_STACK		;e768
LOAD_COM_ERR:	; Print error, return to CCP
	call DIR_DONE		;e76b
	jp FILLFCB_NEWLINE		;e76e
LOAD_BADLOAD:	; Print "BAD LOAD" error message
	ld bc,BADLOAD_MSG		; "BAD LOAD" error: file corrupted or read error
	call PRINT_LOOP		;e774
	jp LOAD_DONE		;e777
BADLOAD_MSG:	; String: "BAD LOAD"
	defm "BAD LOAD"	;E77A
	nop			;e782
COM_EXT:	; Filename extension: "COM"
	defm "COM"	;E783
LOAD_DONE:	; Load complete, return to CCP prompt
	call DIR_DONE		;e786
LOAD_COMERR:	; Command error on load
	call COMERR		; command parse error: print "?" and retry
	ld a,(DTEFCB_NAME)		;e78c
	sub 020h		;e78f
	ld hl,RESSION		;e791
	or (hl)			;e794
	jp nz,FILLFCB_NEWLINE		;e795
	jp CCP_SET_STACK		;e798
	nop			;e79b
	nop			;e79c
	nop			;e79d
	nop			;e79e
	nop			;e79f
	nop			;e7a0
	nop			;e7a1
	nop			;e7a2
	nop			;e7a3
	nop			;e7a4
	nop			;e7a5
	nop			;e7a6
	nop			;e7a7
	nop			;e7a8
	nop			;e7a9
	nop			;e7aa
DESSION:	; Default drive (saved on CCP entry)
	nop			;e7ab
USESSION:	; User number session save
	nop			;e7ac
	inc h			;e7ad
	inc h			;e7ae
	inc h			;e7af
	jr nz,DTEFCB_EX		;e7b0
	jr nz,DTEFCB_CR		;e7b2
	jr nz,$+85		;e7b4
	ld d,l			;e7b6
	ld b,d			;e7b7
	nop			;e7b8
	nop			;e7b9
COMFCB:	; Command FCB (36 bytes)
	nop			;e7ba
COMFCB_NAME:	; Command FCB filename field
	nop			;e7bb
	nop			;e7bc
	nop			;e7bd
	nop			;e7be
	nop			;e7bf
	nop			;e7c0
	nop			;e7c1
	nop			;e7c2
	nop			;e7c3
	nop			;e7c4
	nop			;e7c5
	nop			;e7c6
	nop			;e7c7
	nop			;e7c8
	nop			;e7c9
	nop			;e7ca
COMFCB_CR:	; Command FCB current record
	nop			;e7cb
COMREC:	; Record counter for command read
	nop			;e7cc
DTEFCB:	; Destination FCB for REN/SAVE
	nop			;e7cd
DTEFCB_NAME:	; Destination FCB filename field
	nop			;e7ce
	nop			;e7cf
	nop			;e7d0
	nop			;e7d1
DTEFCB_EX:	; Destination FCB extent
	nop			;e7d2
	nop			;e7d3
DTEFCB_CR:	; Destination FCB current record
	nop			;e7d4
	nop			;e7d5
SUBMIT_ACTIVE:	; Submit file active flag
	nop			;e7d6
	nop			;e7d7
	nop			;e7d8
	nop			;e7d9
	nop			;e7da
	nop			;e7db
	nop			;e7dc
SUBMIT_FCB2:	; Submit FCB work area
	nop			;e7dd
	nop			;e7de
	nop			;e7df
	nop			;e7e0
	nop			;e7e1
	nop			;e7e2
	nop			;e7e3
	nop			;e7e4
	nop			;e7e5
	nop			;e7e6
	nop			;e7e7
	nop			;e7e8
	nop			;e7e9
	nop			;e7ea
	nop			;e7eb
	nop			;e7ec
DIR_COUNT:	; DIR command: file count
	nop			;e7ed
DIR_COLUMN_CNT:	; DIR command: column counter
	nop			;e7ee
SAVE_PAGES:	; SAVE command: page counter
	nop			;e7ef
RESSION:	; Return address session save
	nop			;e7f0
TESSION:	; Temporary session save
	nop			;e7f1
	nop			;e7f2
	nop			;e7f3
	nop			;e7f4
	nop			;e7f5
	nop			;e7f6
	nop			;e7f7
	nop			;e7f8
	nop			;e7f9
	nop			;e7fa
	nop			;e7fb
	nop			;e7fc
	nop			;e7fd
	nop			;e7fe
	nop			;e7ff
