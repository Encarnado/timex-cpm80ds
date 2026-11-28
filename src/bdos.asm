; =====================================================================
; BDOS - DRI CP/M 2.2 Basic Disk Operating System
; =====================================================================
;
; Standard DRI BDOS, unmodified by TMX Portugal.
; 41 system call functions (0-40) via CALL 0005h.
; Loaded at E800h in the 20K FDD3000 CP/M system.
;
; =====================================================================

	include "cpm_equs.inc"


	org 0e800h


; =====================================================================
; BDOS - Basic Disk Operating System (DRI CP/M 2.2)
; =====================================================================
;
; Binary:  cpm_system_tracks.bin offset 900h (3584 bytes)
; Origin:  E800h (BDOS base = CCP + 806h)
; Source:  OS3BDOS.ASM (DRI, unmodified by TMX Portugal)
;
; The BDOS implements CP/M's file system and provides the 41 system
; call functions (0-40) accessed via CALL 0005h with function number
; in register C. It manages the directory, allocation bitmap, file
; control blocks, and sequential/random disk access.
;
; The BDOS calls into the CBIOS (via the JP table at the BIOS base)
; for all physical disk and console I/O. It has no knowledge of the
; FDD3000 hardware -- all hardware abstraction is in the CBIOS.
;
; Error vectors at E800h-E805h point to the permanent error, select
; error, and R/O disk error handlers. The actual BDOS entry is at
; E806h (JP to the function dispatcher).
;
; Labels are approximate positions derived from OS3BDOS.ASM structure
; and cross-referenced against known string locations in the binary.
;
; =====================================================================
	adc a,l			;e800
	ld d,013h		;e801
	nop			;e803
	defb 0edh ;next byte illegal after ed	;e804
	cpl			;e805
	jp BDOS_DISPATCH		; BDOS entry: JP to dispatcher (saves regs, indexes func table)
ROFERR:	; DW: read-only file error handler address
	sbc a,c			;e809
	ret pe			;e80a
RODFLG:	; Byte: R/O error return mode flag
	and l			;e80b
	ret pe			;e80c
FUNCTAB_ODD:	; Function table: odd entry XOR/offset computation
	xor e			;e80d
	ret pe			;e80e
FUNCTAB_EXEC:	; Function table: execute dispatched function
	or c			;e80f
	ret pe			;e810
BDOS_DISPATCH:	; BDOS dispatch: save regs, index func C into FUNCTAB
	ex de,hl		; save DE (user FCB pointer) to INFO variable
	ld (INFO),hl		;e812
	ex de,hl		;e815
	ld a,e			;e816
	ld (LASTDSK),a		;e817
	ld hl,WBOOT_VEC		;e81a
	ld (ESSION),hl		;e81d
	add hl,sp		;e820
	ld (ENTSP_HI),hl		;e821
	ld sp,BDOS_STACK		;e824
	xor a			;e827
	ld (DCNT_HI),a		;e828
	ld (DIRTYFLAG),a		;e82b
	ld hl,RESETDRV_DIRTY		;e82e
	push hl			;e831
	ld a,c			;e832
	cp 029h			;e833
	ret nc			;e835
	ld c,e			;e836
	ld hl,PERSUB		;e837
	ld e,a			;e83a
	ld d,000h		;e83b
	add hl,de		;e83d
	add hl,de		;e83e
	ld e,(hl)		;e83f
	inc hl			;e840
	ld d,(hl)		;e841
	ld hl,(INFO)		;e842
	ex de,hl		;e845
	jp (hl)			;e846
PERSUB:	; Permanent error: print drive + error msg, warm boot
	inc bc			; function table: 41 x DW entries (func 0 at first word)
	or 0c8h			;e848
	jp pe,CTLOUT_CHAR		;e84a
	adc a,0eah		;e84d
	ld (de),a		;e84f
	or 00fh			;e850
	or 0d4h			;e852
	jp pe,IOBYTE_CHECK		;e854
	di			;e857
	jp pe,IOBYTE_ROUTE		;e858
	pop hl			;e85b
	jp (hl)			;e85c
	cp 0eah			;e85d
	ld a,(hl)		;e85f
	call p,RESETDSK	;e860
	ld b,l			;e863
	call p,SELDSK	;e864
	and l			;e867
	call p,SETATTR	;e868
	ret z			;e86b
	call p,GETROV	;e86c
	ret po			;e86f
	call p,WRRNDZ	;e870
	call pe,BDOS_VARS	;e873
	call p,RESETDRV	;e876
	inc b			;e879
	push af			;e87a
	ld a,(bc)		;e87b
	push af			;e87c
	ld de,02cf5h		;e87d
	defb 0edh ;next byte illegal after ed	;e880
	rla			;e881
	push af			;e882
	dec e			;e883
	push af			;e884
	ld h,0f5h		;e885
	dec l			;e887
	push af			;e888
	ld b,c			;e889
	push af			;e88a
	ld b,a			;e88b
	push af			;e88c
	ld c,l			;e88d
	push af			;e88e
	ld c,0f4h		;e88f
	ld d,e			;e891
	push af			;e892
	inc b			;e893
	ex de,hl		;e894
	inc b			;e895
	ex de,hl		;e896
	sbc a,e			;e897
	push af			;e898
	ld hl,DSKERR		;e899
	call ERRFLG		;e89c
	cp 003h			;e89f
	jp z,WBOOT_VEC		;e8a1
	ret			;e8a4
	ld hl,PERMSG		;e8a5
	jp SELSUB		;e8a8
	ld hl,0e8e1h		;e8ab
	jp SELSUB		;e8ae
	ld hl,SELMSG		;e8b1
SELSUB:	; Select error: print "Select" error
	call ERRFLG		; print "Bdos Err On " + drive letter + error type
	jp WBOOT_VEC		;e8b7
DSKMSG:	; String: "Bdos Err On "
	ld b,d			; "Bdos Err On " (12 chars)
	ld h,h			;e8bb
	ld l,a			;e8bc
	ld (hl),e		;e8bd
	jr nz,$+71		;e8be
	ld (hl),d		;e8c0
	ld (hl),d		;e8c1
	jr nz,CHKCHAR_RET		;e8c2
	ld l,(hl)		;e8c4
	jr nz,$+34		;e8c5
	ld a,(02420h)		;e8c7
DSKERR:	; String: " : $"
	ld b,d			; " : $" (separator after drive letter)
	ld h,c			;e8cb
	ld h,h			;e8cc
	jr nz,CONBRK_RET		;e8cd
	ld h,l			;e8cf
	ld h,e			;e8d0
	ld (hl),h		;e8d1
	ld l,a			;e8d2
	ld (hl),d		;e8d3
	inc h			;e8d4
PERMSG:	; String: "Bad Sector$"
	ld d,e			; "Bad Sector$" (CRC or RNF error)
	ld h,l			;e8d6
	ld l,h			;e8d7
	ld h,l			;e8d8
	ld h,e			;e8d9
	ld (hl),h		;e8da
	inc h			;e8db
SELMSG:	; String: "Select$"
	ld b,(hl)		; "Select$" (drive not ready)
	ld l,c			;e8dd
	ld l,h			;e8de
	ld h,l			;e8df
	jr nz,$+84		;e8e0
	cpl			;e8e2
	ld c,a			;e8e3
	inc h			;e8e4
ERRFLG:	; Print error flag: drive letter + ": " via BIOS
	push hl			; print drive letter + ": " for error message prefix
	call CRLF		;e8e6
	ld a,(CURDSK)		;e8e9
	add a,041h		;e8ec
	ld (0e8c6h),a		;e8ee
	ld bc,DSKMSG		;e8f1
	call PRINT		;e8f4
	pop bc			;e8f7
	call PRINT		;e8f8
STATEFN:	; State function: check/clear console ready flag
	ld hl,KBCHAR		; check console-ready flag, return cached char if available
	ld a,(hl)		;e8fe
	ld (hl),000h		;e8ff
	or a			;e901
	ret nz			;e902
	jp 0f609h		;e903
CONECH:	; Console echo: input char + echo to output
	call STATEFN		; get char from BIOS, echo back to output
	call CHKCHAR		;e909
	ret c			;e90c
	push af			;e90d
	ld c,a			;e90e
	call CTLOUT_CHAR		;e90f
	pop af			;e912
CHKCHAR_RET:	; Character check: return (is CR/LF/TAB)
	ret			;e913
CHKCHAR:	; Check char type: CR/LF/TAB/printable
	cp 00dh			; classify: CR/LF/TAB/printable for echo handling
	ret z			;e916
	cp 00ah			;e917
	ret z			;e919
	cp 009h			;e91a
	ret z			;e91c
	cp 008h			;e91d
	ret z			;e91f
	cp 020h			;e920
CONBRK_RET:	; Console break: return (no ^C pending)
	ret			;e922
CONBRK:	; Console break: poll BIOS CONST, check for ^C
	ld a,(KBCHAR)		; poll BIOS CONST, check for ^C (warm boot on break)
	or a			;e926
	jp nz,CONBRK_FLAG		;e927
	call 0f606h		;e92a
	and 001h		;e92d
	ret z			;e92f
	call 0f609h		;e930
	cp 013h			;e933
	jp nz,CONBRK_SAVE		;e935
	call 0f609h		;e938
	cp 003h			;e93b
	jp z,WBOOT_VEC		;e93d
	xor a			;e940
	ret			;e941
CONBRK_SAVE:	; Save type-ahead char to KBCHAR buffer
	ld (KBCHAR),a		; save type-ahead char to buffer for later retrieval
CONBRK_FLAG:	; Set console-ready flag
	ld a,001h		;e945
	ret			;e947
CONOUT:	; Console output: send char via BIOS CONOUT
	ld a,(ENTSP_FLAG)		; output char in C via BIOS CONOUT
	or a			;e94b
	jp nz,CONOUT_DIRECT		;e94c
	push bc			;e94f
	call CONBRK		;e950
	pop bc			;e953
	push bc			;e954
	call 0f60ch		;e955
	pop bc			;e958
	push bc			;e959
	ld a,(ENTSP)		;e95a
	or a			;e95d
	call nz,0f60fh		;e95e
	pop bc			;e961
CONOUT_DIRECT:	; Direct output: skip flow control checks
	ld a,c			;e962
	ld hl,STRTCOL		;e963
	cp 07fh			;e966
	ret z			;e968
	inc (hl)		;e969
	cp 020h			;e96a
	ret nc			;e96c
	dec (hl)		;e96d
	ld a,(hl)		;e96e
	or a			;e96f
	ret z			;e970
	ld a,c			;e971
	cp 008h			;e972
	jp nz,CTLOUT_LF		;e974
	dec (hl)		;e977
	ret			;e978
CTLOUT_LF:	; Check for LF (0Ah) in control output
	cp 00ah			;e979
	ret nz			;e97b
	ld (hl),000h		;e97c
	ret			;e97e
CTLOUT:	; Control char output: print ^X notation for control chars
	ld a,c			; print ^X notation for control chars (caret prefix)
	call CHKCHAR		;e980
	jp nc,CTLOUT_CHAR		;e983
	push af			;e986
	ld c,05eh		;e987
	call CONOUT		;e989
	pop af			;e98c
	or 040h			;e98d
	ld c,a			;e98f
CTLOUT_CHAR:	; Output actual char (after ^X prefix)
	ld a,c			;e990
	cp 009h			;e991
	jp nz,CONOUT		;e993
CTLOUT_SPACE:	; Output space padding for control char
	ld c,020h		;e996
	call CONOUT		;e998
	ld a,(STRTCOL)		;e99b
	and 007h		;e99e
	jp nz,CTLOUT_SPACE		;e9a0
	ret			;e9a3
TABOUT:	; Tab output: expand to next 8-column stop
	call FUNC1		; tab expansion: output spaces to next 8-column stop
	ld c,020h		;e9a7
	call 0f60ch		;e9a9
FUNC1:	; BDOS func 1: console input (call BIOS, echo char)
	ld c,008h		; func 1: BIOS console input with echo
	jp 0f60ch		;e9ae
FUNC3:	; BDOS func 3: auxiliary input (reader via BIOS)
	ld c,023h		; func 3: auxiliary input via BIOS reader device
	call CONOUT		;e9b3
	call CRLF		;e9b6
FUNC3_STATUS:	; Aux input: check status byte
	ld a,(STRTCOL)		;e9b9
	ld hl,CURDSK_SAVED		;e9bc
	cp (hl)			;e9bf
	ret nc			;e9c0
	ld c,020h		;e9c1
	call CONOUT		;e9c3
	jp FUNC3_STATUS		;e9c6
CRLF:	; Print CR+LF via CONOUT
	ld c,00dh		; output CR+LF via CONOUT calls
	call CONOUT		;e9cb
	ld c,00ah		;e9ce
	jp CONOUT		;e9d0
PRINT:	; BDOS func 9: print $-terminated string at DE
	ld a,(bc)		; func 9: print $-terminated string byte by byte
	cp 024h			;e9d4
	ret z			;e9d6
	inc bc			;e9d7
	push bc			;e9d8
	ld c,a			;e9d9
	call CTLOUT_CHAR		;e9da
	pop bc			;e9dd
	jp PRINT		;e9de
FUNC6_STATUS:	; Direct I/O: check status for output mode
	ld a,(STRTCOL)		;e9e1
	ld (CURDSK_SAVED),a		;e9e4
	ld hl,(INFO)		;e9e7
	ld c,(hl)		;e9ea
	inc hl			;e9eb
	push hl			;e9ec
	ld b,000h		;e9ed
FUNC10_SETUP:	; Read buffer: push BC, begin input loop
	push bc			; func 10: full line editor with ^C/^E/^P/^X/^U/^R/DEL
	push hl			;e9f0
FUNC10_GETCHAR:	; Read buffer: call STATEFN, get next char
	call STATEFN		;e9f1
	and 07fh		;e9f4
	pop hl			;e9f6
	pop bc			;e9f7
	cp 00dh			;e9f8
	jp z,READBUF_DONE		;e9fa
	cp 00ah			;e9fd
	jp z,READBUF_DONE		;e9ff
	cp 008h			;ea02
	jp nz,READBUF_DEL		;ea04
	ld a,b			;ea07
	or a			;ea08
	jp z,FUNC10_SETUP		;ea09
	dec b			;ea0c
	ld a,(STRTCOL)		;ea0d
	ld (ENTSP_FLAG),a		;ea10
	jp READBUF_ECHO		;ea13
READBUF_DEL:	; Read buffer: handle DEL (7Fh) = backspace
	cp 07fh			; DEL (7Fh): backspace one character
	jp nz,READBUF_CTLE		;ea18
	ld a,b			;ea1b
	or a			;ea1c
	jp z,FUNC10_SETUP		;ea1d
	ld a,(hl)		;ea20
	dec b			;ea21
	dec hl			;ea22
	jp READBUF_STORE		;ea23
READBUF_CTLE:	; Read buffer: handle ^E = physical end of line
	cp 005h			; ^E: physical end of line (insert CR/LF, continue input)
	jp nz,READBUF_CTLP		;ea28
	push bc			;ea2b
	push hl			;ea2c
	call CRLF		;ea2d
	xor a			;ea30
	ld (CURDSK_SAVED),a		;ea31
	jp FUNC10_GETCHAR		;ea34
READBUF_CTLP:	; Read buffer: handle ^P = printer echo toggle
	cp 010h			; ^P: toggle printer echo
	jp nz,READBUF_CTLX		;ea39
	push hl			;ea3c
	ld hl,ENTSP		;ea3d
	ld a,001h		;ea40
	sub (hl)		;ea42
	ld (hl),a		;ea43
	pop hl			;ea44
	jp FUNC10_SETUP		;ea45
READBUF_CTLX:	; Read buffer: handle ^X = delete entire line
	cp 018h			; ^X: delete entire line (erase all typed chars)
	jp nz,READBUF_CTLU		;ea4a
	pop hl			;ea4d
READBUF_CTLC:	; Read buffer: handle ^C = warm boot
	ld a,(CURDSK_SAVED)		; ^C: warm boot (abort command)
	ld hl,STRTCOL		;ea51
	cp (hl)			;ea54
	jp nc,FUNC6_STATUS		;ea55
	dec (hl)		;ea58
	call TABOUT		;ea59
	jp READBUF_CTLC		;ea5c
READBUF_CTLU:	; Read buffer: handle ^U = delete line (alternate)
	cp 015h			; ^U: retype line from scratch
	jp nz,READBUF_CTLR		;ea61
	call FUNC3		;ea64
	pop hl			;ea67
	jp FUNC6_STATUS		;ea68
READBUF_CTLR:	; Read buffer: handle ^R = retype line
	cp 012h			; ^R: retype line (redisplay current buffer)
	jp nz,READBUF_ADVANCE		;ea6d
READBUF_ECHO:	; Read buffer: echo character, check overflow
	push bc			;ea70
	call FUNC3		;ea71
	pop bc			;ea74
	pop hl			;ea75
	push hl			;ea76
	push bc			;ea77
READBUF_CHECK:	; Read buffer: check buffer full
	ld a,b			;ea78
	or a			;ea79
	jp z,READBUF_BACK		;ea7a
	inc hl			;ea7d
	ld c,(hl)		;ea7e
	dec b			;ea7f
	push bc			;ea80
	push hl			;ea81
	call CTLOUT		;ea82
	pop hl			;ea85
	pop bc			;ea86
	jp READBUF_CHECK		;ea87
READBUF_BACK:	; Read buffer: backspace processing
	push hl			;ea8a
	ld a,(ENTSP_FLAG)		;ea8b
	or a			;ea8e
	jp z,FUNC10_GETCHAR		;ea8f
	ld hl,STRTCOL		;ea92
	sub (hl)		;ea95
	ld (ENTSP_FLAG),a		;ea96
READBUF_TABCHK:	; Read buffer: tab expansion check
	call TABOUT		;ea99
	ld hl,ENTSP_FLAG		;ea9c
	dec (hl)		;ea9f
	jp nz,READBUF_TABCHK		;eaa0
	jp FUNC10_GETCHAR		;eaa3
READBUF_ADVANCE:	; Read buffer: advance pointer
	inc hl			;eaa6
	ld (hl),a		;eaa7
	inc b			;eaa8
READBUF_STORE:	; Read buffer: store char, loop back
	push bc			;eaa9
	push hl			;eaaa
	ld c,a			;eaab
	call CTLOUT		;eaac
	pop hl			;eaaf
	pop bc			;eab0
	ld a,(hl)		;eab1
	cp 003h			;eab2
	ld a,b			;eab4
	jp nz,READBUF_ENDCHK		;eab5
	cp 001h			;eab8
	jp z,WBOOT_VEC		;eaba
READBUF_ENDCHK:	; Read buffer: end of line check
	cp c			;eabd
	jp c,FUNC10_SETUP		;eabe
READBUF_DONE:	; Read buffer: input complete, clean up
	pop hl			;eac1
	ld (hl),b		;eac2
	ld c,00dh		;eac3
	jp CONOUT		;eac5
	call CONECH		;eac8
	jp FUNC12_SET		;eacb
	call 0f615h		;eace
	jp FUNC12_SET		;ead1
	ld a,c			;ead4
	inc a			;ead5
	jp z,IOBYTE_CONST		;ead6
	inc a			;ead9
	jp z,0f606h		;eada
	jp 0f60ch		;eadd
IOBYTE_CONST:	; I/O byte: call BIOS CONST for status
	call 0f606h		;eae0
	or a			;eae3
	jp z,WRRNDZ_ENTSP		;eae4
	call 0f609h		;eae7
	jp FUNC12_SET		;eaea
IOBYTE_CHECK:	; I/O byte: check IOBYTE for device routing
	ld a,(IOBYTE)		;eaed
	jp FUNC12_SET		;eaf0
	ld hl,IOBYTE		;eaf3
	ld (hl),c		;eaf6
	ret			;eaf7
IOBYTE_ROUTE:	; I/O byte: route to physical device
	ex de,hl		;eaf8
	ld c,l			;eaf9
	ld b,h			;eafa
	jp PRINT		;eafb
	call CONBRK		;eafe
FUNC12_SET:	; Func 12: set version in return register
	ld (ESSION),a		;eb01
	ret			;eb04
FUNC12:	; BDOS func 12: get CP/M version (return 0022h)
	ld a,001h		; func 12: return 0022h (CP/M version 2.2)
	jp FUNC12_SET		;eb07
ENTSP_FLAG:	; Console input ready flag
	nop			;eb0a
CURDSK_SAVED:	; Saved current disk number
	nop			;eb0b
STRTCOL:	; Starting column position (after read)
	nop			;eb0c
ENTSP:	; Entry stack pointer (2 bytes)
	nop			;eb0d
KBCHAR:	; Keyboard char buffer (for type-ahead)
	nop			;eb0e
ENTSP_HI:	; Entry stack pointer high byte
	nop			;eb0f
	nop			;eb10
	nop			;eb11
	nop			;eb12
	nop			;eb13
	nop			;eb14
	nop			;eb15
	nop			;eb16
	nop			;eb17
	nop			;eb18
	nop			;eb19
	nop			;eb1a
	nop			;eb1b
	nop			;eb1c
	nop			;eb1d
	nop			;eb1e
	nop			;eb1f
	nop			;eb20
	nop			;eb21
	nop			;eb22
	nop			;eb23
	nop			;eb24
	nop			;eb25
	nop			;eb26
	nop			;eb27
	nop			;eb28
	nop			;eb29
	nop			;eb2a
	nop			;eb2b
	nop			;eb2c
	nop			;eb2d
	nop			;eb2e
	nop			;eb2f
	nop			;eb30
	nop			;eb31
	nop			;eb32
	nop			;eb33
	nop			;eb34
	nop			;eb35
	nop			;eb36
	nop			;eb37
	nop			;eb38
	nop			;eb39
	nop			;eb3a
	nop			;eb3b
	nop			;eb3c
	nop			;eb3d
	nop			;eb3e
	nop			;eb3f
	nop			;eb40
BDOS_STACK:	; BDOS internal stack top
	nop			;eb41
CURDSK:	; Current disk number (0-3)
	nop			;eb42
INFO:	; Pointer to user FCB (DE on BDOS entry)
	nop			;eb43
	nop			;eb44
ESSION:	; Entry session flags
	nop			;eb45
	nop			;eb46
SELECTDISK:	; Select disk: call BIOS SELDSK, read DPH, log in
	ld hl,RODFLG		; select disk: call BIOS SELDSK, read DPH, log in if needed
SELECTDISK_GET:	; Select disk: get DPH pointer from table
	ld e,(hl)		;eb4a
	inc hl			;eb4b
	ld d,(hl)		;eb4c
	ex de,hl		;eb4d
	jp (hl)			;eb4e
LOGINDSK:	; Log in: read allocation vector from DPH
	inc c			; log in: build allocation bitmap from directory scan
LOGIN_SCAN:	; Log in: scan allocation vector entries
	dec c			;eb50
	ret z			;eb51
	ld a,(de)		;eb52
	ld (hl),a		;eb53
	inc de			;eb54
	inc hl			;eb55
	jp LOGIN_SCAN		;eb56
SEEKDIR:	; Seek to directory: set track/sector for dir access
	ld a,(CURDSK)		; seek to directory: position head at directory track
	ld c,a			;eb5c
	call 0f61bh		;eb5d
	ld a,h			;eb60
	or l			;eb61
	ret z			;eb62
	ld e,(hl)		;eb63
	inc hl			;eb64
	ld d,(hl)		;eb65
	inc hl			;eb66
	ld (MAXSEC),hl		;eb67
	inc hl			;eb6a
	inc hl			;eb6b
	ld (HTRACK),hl		;eb6c
	inc hl			;eb6f
	inc hl			;eb70
	ld (TRANSTBL),hl		;eb71
	inc hl			;eb74
	inc hl			;eb75
	ex de,hl		;eb76
	ld (OFF_VAL),hl		;eb77
	ld hl,ALLOCVEC		;eb7a
	ld c,008h		;eb7d
	call LOGINDSK		;eb7f
	ld hl,(DPBADDR)		;eb82
	ex de,hl		;eb85
	ld hl,EXM_VAL		;eb86
	ld c,00fh		;eb89
	call LOGINDSK		;eb8b
	ld hl,(DSM_VAL)		;eb8e
	ld a,h			;eb91
	ld hl,WRTFLAG		;eb92
	ld (hl),0ffh		;eb95
	or a			;eb97
	jp z,SEEKDIR_ERR		;eb98
	ld (hl),000h		;eb9b
SEEKDIR_ERR:	; Seek directory: error return (FFh)
	ld a,0ffh		;eb9d
	or a			;eb9f
	ret			;eba0
HOME:	; Call BIOS HOME: seek track 0, clear position
	call 0f618h		; call BIOS HOME (F618h): seek to track 0, clear position
	xor a			;eba4
	ld hl,(HTRACK)		;eba5
	ld (hl),a		;eba8
	inc hl			;eba9
	ld (hl),a		;ebaa
	ld hl,(TRANSTBL)		;ebab
	ld (hl),a		;ebae
	inc hl			;ebaf
	ld (hl),a		;ebb0
	ret			;ebb1
RDSEC:	; Call BIOS READ: read one sector
	call 0f627h		; call BIOS READ (F627h): read one sector into DMA buffer
	jp IOCHECK		;ebb5
WRSEC:	; Call BIOS WRITE: write one sector
	call 0f62ah		; call BIOS WRITE (F62Ah): write one sector from DMA buffer
IOCHECK:	; I/O check: test BIOS return, call error if NZ
	or a			; check BIOS return: 0=OK, NZ=error -> call error handler
	ret z			;ebbc
	ld hl,ROFERR		;ebbd
	jp SELECTDISK_GET		;ebc0
SETTRK:	; Set track: translate + call BIOS SETTRK
	ld hl,(CURSEC)		; compute track from sequential sector number, call BIOS SETTRK
	ld c,002h		;ebc6
	call SCANDIR		;ebc8
	ld (APTS),hl		;ebcb
	ld (MAXBLK),hl		;ebce
SETSEC:	; Set sector: call BIOS SETSEC via SECTRAN
	ld hl,APTS		; compute physical sector via SECTRAN, call BIOS SETSEC
	ld c,(hl)		;ebd4
	inc hl			;ebd5
	ld b,(hl)		;ebd6
	ld hl,(TRANSTBL)		;ebd7
	ld e,(hl)		;ebda
	inc hl			;ebdb
	ld d,(hl)		;ebdc
	ld hl,(HTRACK)		;ebdd
	ld a,(hl)		;ebe0
	inc hl			;ebe1
	ld h,(hl)		;ebe2
	ld l,a			;ebe3
SETSEC_XLATE:	; Set sector: translate logical to physical
	ld a,c			;ebe4
	sub e			;ebe5
	ld a,b			;ebe6
	sbc a,d			;ebe7
	jp nc,SETSEC_SPLIT		;ebe8
	push hl			;ebeb
	ld hl,(EXM_VAL)		;ebec
	ld a,e			;ebef
	sub l			;ebf0
	ld e,a			;ebf1
	ld a,d			;ebf2
	sbc a,h			;ebf3
	ld d,a			;ebf4
	pop hl			;ebf5
	dec hl			;ebf6
	jp SETSEC_XLATE		;ebf7
SETSEC_SPLIT:	; Set sector: split into track + sector-in-track
	push hl			;ebfa
	ld hl,(EXM_VAL)		;ebfb
	add hl,de		;ebfe
	jp c,COMPEXT_POP		;ebff
	ld a,c			;ec02
	sub l			;ec03
	ld a,b			;ec04
	sbc a,h			;ec05
	jp c,COMPEXT_POP		;ec06
	ex de,hl		;ec09
	pop hl			;ec0a
	inc hl			;ec0b
	jp SETSEC_SPLIT		;ec0c
COMPEXT_POP:	; Compare extent: restore HL, return
	pop hl			;ec0f
	push bc			;ec10
	push de			;ec11
	push hl			;ec12
	ex de,hl		;ec13
	ld hl,(CKS_VAL)		;ec14
	add hl,de		;ec17
	ld b,h			;ec18
	ld c,l			;ec19
	call 0f61eh		;ec1a
	pop de			;ec1d
	ld hl,(HTRACK)		;ec1e
	ld (hl),e		;ec21
	inc hl			;ec22
	ld (hl),d		;ec23
	pop de			;ec24
	ld hl,(TRANSTBL)		;ec25
	ld (hl),e		;ec28
	inc hl			;ec29
	ld (hl),d		;ec2a
	pop bc			;ec2b
	ld a,c			;ec2c
	sub e			;ec2d
	ld c,a			;ec2e
	ld a,b			;ec2f
	sbc a,d			;ec30
	ld b,a			;ec31
	ld hl,(OFF_VAL)		;ec32
	ex de,hl		;ec35
	call 0f630h		;ec36
	ld c,l			;ec39
	ld b,h			;ec3a
	jp 0f621h		;ec3b
COMPEXT:	; Compare extent numbers for FCB matching
	ld hl,CSVEC		; compare extent numbers: match FCB against directory entry
	ld c,(hl)		;ec41
	ld a,(EXTNUM)		;ec42
COMPEXT_CHK:	; Compare extent: check match result
	or a			;ec45
	rra			;ec46
	dec c			;ec47
	jp nz,COMPEXT_CHK		;ec48
	ld b,a			;ec4b
	ld a,008h		;ec4c
	sub (hl)		;ec4e
	ld c,a			;ec4f
	ld a,(SEARCHL)		;ec50
COMPEXT_DEC:	; Compare extent: decrement loop counter
	dec c			;ec53
	jp z,SETFCB_ADD		;ec54
	or a			;ec57
	rla			;ec58
	jp COMPEXT_DEC		;ec59
SETFCB_ADD:	; Set FCB: add offset to base
	add a,b			;ec5c
	ret			;ec5d
SETFCB:	; Set up FCB: copy name from user FCB to dir FCB
	ld hl,(INFO)		; copy filename from user FCB to search template
	ld de,00010h		;ec61
	add hl,de		;ec64
	add hl,bc		;ec65
	ld a,(WRTFLAG)		;ec66
	or a			;ec69
	jp z,SETFCB_COPY		;ec6a
	ld l,(hl)		;ec6d
	ld h,000h		;ec6e
	ret			;ec70
SETFCB_COPY:	; Set FCB: copy name bytes to match area
	add hl,bc		;ec71
	ld e,(hl)		;ec72
	inc hl			;ec73
	ld d,(hl)		;ec74
	ex de,hl		;ec75
	ret			;ec76
SEARCH:	; Search directory: scan for matching FCB entry
	call COMPEXT		; search directory: scan all entries for matching FCB
	ld c,a			;ec7a
	ld b,000h		;ec7b
	call SETFCB		;ec7d
	ld (APTS),hl		;ec80
	ret			;ec83
SEARCHN:	; Search next: continue from last directory position
	ld hl,(APTS)		; search next: continue from last directory position
	ld a,l			;ec87
	or h			;ec88
	ret			;ec89
GETBLOCK:	; Get allocation block number from extent map
	ld a,(CSVEC)		; extract allocation block number from extent map
	ld hl,(APTS)		;ec8d
GETBLOCK_SHIFT:	; Get block: shift HL left for block number
	add hl,hl		;ec90
	dec a			;ec91
	jp nz,GETBLOCK_SHIFT		;ec92
	ld (MAXENT),hl		;ec95
	ld a,(NBLOCKS)		;ec98
	ld c,a			;ec9b
	ld a,(EXTNUM)		;ec9c
	and c			;ec9f
	or l			;eca0
	ld l,a			;eca1
	ld (APTS),hl		;eca2
	ret			;eca5
GETEXTENT:	; Get extent byte from FCB (offset 12)
	ld hl,(INFO)		; read extent number (byte 12) from FCB
	ld de,0000ch		;eca9
	add hl,de		;ecac
	ret			;ecad
GETRECORD:	; Get record count from FCB (offset 15)
	ld hl,(INFO)		; read record count (byte 15) from FCB
	ld de,0000fh		;ecb1
	add hl,de		;ecb4
	ex de,hl		;ecb5
	ld hl,00011h		;ecb6
	add hl,de		;ecb9
	ret			;ecba
READDIR:	; Read directory sector into DIRBUF
	call GETRECORD		; read directory sector into DIRBUF via BIOS
	ld a,(hl)		;ecbe
	ld (EXTNUM),a		;ecbf
	ex de,hl		;ecc2
	ld a,(hl)		;ecc3
	ld (SEARCHA),a		;ecc4
	call GETEXTENT		;ecc7
	ld a,(ALCMASK)		;ecca
	and (hl)		;eccd
	ld (SEARCHL),a		;ecce
	ret			;ecd1
READDIR_REC:	; Read directory: get record from GETRECORD
	call GETRECORD		;ecd2
	ld a,(ESSION2)		;ecd5
	cp 002h			;ecd8
	jp nz,READDIR_SETC		;ecda
	xor a			;ecdd
READDIR_SETC:	; Read directory: set C from accumulator
	ld c,a			;ecde
	ld a,(EXTNUM)		;ecdf
	add a,c			;ece2
	ld (hl),a		;ece3
	ex de,hl		;ece4
	ld a,(SEARCHA)		;ece5
	ld (hl),a		;ece8
	ret			;ece9
SCANDIR:	; Scan DIRBUF for matching entry (4 per sector)
	inc c			; scan DIRBUF: 4 directory entries per 128-byte sector
SCANDIR_DEC:	; Scan directory: decrement entry counter
	dec c			;eceb
	ret z			;ecec
	ld a,h			;eced
	or a			;ecee
	rra			;ecef
	ld h,a			;ecf0
	ld a,l			;ecf1
	rra			;ecf2
	ld l,a			;ecf3
	jp SCANDIR_DEC		;ecf4
CHECKSUM:	; Compute directory checksum (sum of 128 bytes)
	ld c,080h		; compute checksum: sum all 128 bytes of directory sector
	ld hl,(ALLOCVEC)		;ecf9
	xor a			;ecfc
CHECKSUM_ADD:	; Checksum: add next byte to accumulator
	add a,(hl)		;ecfd
	inc hl			;ecfe
	dec c			;ecff
	jp nz,CHECKSUM_ADD		;ed00
	ret			;ed03
SHIFTHL:	; Shift HL left C times (multiply by 2^C)
	inc c			; shift HL left C times (multiply by 2^C for block size)
SHIFTHL_DEC:	; Shift HL: decrement count, loop
	dec c			;ed05
	ret z			;ed06
	add hl,hl		;ed07
	jp SHIFTHL_DEC		;ed08
GETDPB:	; Get DPB: load disk parameters into workspace
	push bc			;ed0b
	ld a,(CURDSK)		;ed0c
	ld c,a			;ed0f
	ld hl,WBOOT_VEC+1		;ed10
	call SHIFTHL		;ed13
	pop bc			;ed16
	ld a,c			;ed17
	or l			;ed18
	ld l,a			;ed19
	ld a,b			;ed1a
	or h			;ed1b
	ld h,a			;ed1c
	ret			;ed1d
GETALLOC:	; Get allocation vector: compute block pointer
	ld hl,(DESSION)		; get allocation vector: compute block pointer from DPB
	ld a,(CURDSK)		;ed21
	ld c,a			;ed24
	call SCANDIR		;ed25
	ld a,l			;ed28
	and 001h		;ed29
	ret			;ed2b
SETALLOC:	; Set allocation vector entry
	ld hl,DESSION		; set allocation bit: mark block as used in alloc vector
	ld c,(hl)		;ed2f
	inc hl			;ed30
	ld b,(hl)		;ed31
	call GETDPB		;ed32
	ld (DESSION),hl		;ed35
	ld hl,(ALCBLK)		;ed38
	inc hl			;ed3b
	ex de,hl		;ed3c
	ld hl,(MAXSEC)		;ed3d
	ld (hl),e		;ed40
	inc hl			;ed41
	ld (hl),d		;ed42
	ret			;ed43
CHKRO:	; Check read-only status of file
	call GETDMADDR		; check read-only: test S2 attribute bit in FCB
GETEXATTR:	; Get extent attribute byte (offset 9)
	ld de,00009h		;ed47
	add hl,de		;ed4a
	ld a,(hl)		;ed4b
	rla			;ed4c
	ret nc			;ed4d
	ld hl,FUNCTAB_EXEC		;ed4e
	jp SELECTDISK_GET		;ed51
DIOCOMP:	; Disk I/O complete: check errors, call error handler
	call GETALLOC		; disk I/O complete: check error flag, report if non-zero
	ret z			;ed57
	ld hl,FUNCTAB_ODD		;ed58
	jp SELECTDISK_GET		;ed5b
GETDMADDR:	; Get DMA address from workspace
	ld hl,(ALLOCVEC)		; get DMA address from workspace for data transfer
	ld a,(DIROFF)		;ed61
ADDTOHL:	; Add A to HL (16-bit add)
	add a,l			;ed64
	ld l,a			;ed65
	ret nc			;ed66
	inc h			;ed67
	ret			;ed68
GETFCBEX:	; Get FCB extent byte (offset 14 = S2)
	ld hl,(INFO)		; get S2 (extent high byte, offset 14) from FCB
	ld de,0000eh		;ed6c
	add hl,de		;ed6f
	ld a,(hl)		;ed70
	ret			;ed71
CLRFCBEX:	; Clear FCB extent byte (set S2 to 0)
	call GETFCBEX		; clear S2 byte (set to 0): new extent starts clean
	ld (hl),000h		;ed75
	ret			;ed77
SETFCBEX:	; Set FCB extent byte (OR with 80h = dirty flag)
	call GETFCBEX		; set S2 dirty flag: OR 80h into FCB byte 14
	or 080h			;ed7b
	ld (hl),a		;ed7d
	ret			;ed7e
COMPSEC:	; Compare sector: check if within track bounds
	ld hl,(CURSEC)		; compare current sector against track boundary
	ex de,hl		;ed82
	ld hl,(MAXSEC)		;ed83
	ld a,e			;ed86
	sub (hl)		;ed87
	inc hl			;ed88
	ld a,d			;ed89
	sbc a,(hl)		;ed8a
	ret			;ed8b
ALCSEC:	; Allocate sector: find next free sector on track
	call COMPSEC		; allocate next free sector on current track
	ret c			;ed8f
	inc de			;ed90
	ld (hl),d		;ed91
	dec hl			;ed92
	ld (hl),e		;ed93
	ret			;ed94
SUBLHDE:	; Subtract: HL = HL - DE (16-bit)
	ld a,e			;ed95
	sub l			;ed96
	ld l,a			;ed97
	ld a,d			;ed98
	sbc a,h			;ed99
	ld h,a			;ed9a
	ret			;ed9b
SEEKRD:	; Seek + read: position head then read sector
	ld c,0ffh		; seek to sector + read: position head and read data
SEEKRD_SCAN:	; Seek+read: scan allocation vector for block
	ld hl,(MAXBLK)		;ed9e
	ex de,hl		;eda1
	ld hl,(AL01_VAL)		;eda2
	call SUBLHDE		;eda5
	ret nc			;eda8
	push bc			;eda9
	call CHECKSUM		;edaa
	ld hl,(SPT_VAL)		;edad
	ex de,hl		;edb0
	ld hl,(MAXBLK)		;edb1
	add hl,de		;edb4
	pop bc			;edb5
	inc c			;edb6
	jp z,SEEKWR_STORE		;edb7
	cp (hl)			;edba
	ret z			;edbb
	call COMPSEC		;edbc
	ret nc			;edbf
	call SETALLOC		;edc0
	ret			;edc3
SEEKWR_STORE:	; Seek+write: store sector to buffer
	ld (hl),a		;edc4
	ret			;edc5
SEEKWR:	; Seek + write: position head then write sector
	call SEEKRD		; seek to sector + write: position head and write data
	call SETSECTRK		;edc9
	ld c,001h		;edcc
	call WRSEC		;edce
	jp READDATA_SET		;edd1
READDATA:	; Read data sector: set DMA, call BIOS READ
	call SETSECTRK		; read data sector: set DMA to user buffer, call BIOS READ
	call RDSEC		;edd7
READDATA_SET:	; Read data: set sector+track workspace
	ld hl,DIRSEC		;edda
	jp SETSECTRK_GET		;eddd
SETSECTRK:	; Set sector+track from workspace vars
	ld hl,ALLOCVEC		; load sector+track values from workspace into BIOS
SETSECTRK_GET:	; Set sec/trk: get values from workspace
	ld c,(hl)		;ede3
	inc hl			;ede4
	ld b,(hl)		;ede5
	jp 0f624h		;ede6
SETSECTRK_ALLOC:	; Set sec/trk: load allocation vector pointer
	ld hl,(ALLOCVEC)		;ede9
	ex de,hl		;edec
	ld hl,(DIRSEC)		;eded
	ld c,080h		;edf0
	jp LOGINDSK		;edf2
CHECKNEW:	; Check if new extent needed (crossed extent boundary)
	ld hl,CURSEC		; check if extent boundary crossed: need to open new extent?
	ld a,(hl)		;edf8
	inc hl			;edf9
	cp (hl)			;edfa
	ret nz			;edfb
	inc a			;edfc
	ret			;edfd
CHECKNEW_FAIL:	; Check new extent: allocation failed (FFFFh)
	ld hl,0ffffh		;edfe
	ld (CURSEC),hl		;ee01
	ret			;ee04
CHECKBLK:	; Check block allocation: is block allocated?
	ld hl,(ALCBLK)		; check if block is allocated in the allocation vector
	ex de,hl		;ee08
	ld hl,(CURSEC)		;ee09
	inc hl			;ee0c
	ld (CURSEC),hl		;ee0d
	call SUBLHDE		;ee10
	jp nc,CHECKBLK_SEC		;ee13
	jp CHECKNEW_FAIL		;ee16
CHECKBLK_SEC:	; Check block: get current sector
	ld a,(CURSEC)		;ee19
	and 003h		;ee1c
	ld b,005h		;ee1e
CHECKBLK_SHIFT:	; Check block: shift for sector offset
	add a,a			;ee20
	dec b			;ee21
	jp nz,CHECKBLK_SHIFT		;ee22
	ld (DIROFF),a		;ee25
	or a			;ee28
	ret nz			;ee29
	push bc			;ee2a
	call SETTRK		;ee2b
	call READDATA		;ee2e
	pop bc			;ee31
	jp SEEKRD_SCAN		;ee32
GETBLKSHIFT:	; Get block shift: compute sector offset within block
	ld a,c			; compute sector offset within allocation block (BSH shift)
	and 007h		;ee36
	inc a			;ee38
	ld e,a			;ee39
	ld d,a			;ee3a
	ld a,c			;ee3b
	rrca			;ee3c
	rrca			;ee3d
	rrca			;ee3e
	and 01fh		;ee3f
	ld c,a			;ee41
	ld a,b			;ee42
	add a,a			;ee43
	add a,a			;ee44
	add a,a			;ee45
	add a,a			;ee46
	add a,a			;ee47
	or c			;ee48
	ld c,a			;ee49
	ld a,b			;ee4a
	rrca			;ee4b
	rrca			;ee4c
	rrca			;ee4d
	and 01fh		;ee4e
	ld b,a			;ee50
	ld hl,(BSH_VAL)		;ee51
	add hl,bc		;ee54
	ld a,(hl)		;ee55
MERGEBLK_RLCA:	; Merge block: rotate left for bit position
	rlca			;ee56
	dec e			;ee57
	jp nz,MERGEBLK_RLCA		;ee58
	ret			;ee5b
MERGEBLK:	; Merge block bits: combine allocation info
	push de			; merge allocation bits for multi-sector blocks
	call GETBLKSHIFT		;ee5d
	and 0feh		;ee60
	pop bc			;ee62
	or c			;ee63
MERGEBLK_RRCA:	; Merge block: rotate right for alignment
	rrca			;ee64
	dec d			;ee65
	jp nz,MERGEBLK_RRCA		;ee66
	ld (hl),a		;ee69
	ret			;ee6a
GETALLOCMAP:	; Get allocation map from FCB (16 block entries)
	call GETDMADDR		; read 16 allocation block entries from FCB extent map
	ld de,00010h		;ee6e
	add hl,de		;ee71
	push bc			;ee72
	ld c,011h		;ee73
GETALLOCMAP_POP:	; Get alloc map: pop DE, return
	pop de			;ee75
	dec c			;ee76
	ret z			;ee77
	push de			;ee78
	ld a,(WRTFLAG)		;ee79
	or a			;ee7c
	jp z,GETALLOCMAP_DEC		;ee7d
	push bc			;ee80
	push hl			;ee81
	ld c,(hl)		;ee82
	ld b,000h		;ee83
	jp GETALLOCMAP_A		;ee85
GETALLOCMAP_DEC:	; Get alloc map: decrement block counter
	dec c			;ee88
	push bc			;ee89
	ld c,(hl)		;ee8a
	inc hl			;ee8b
	ld b,(hl)		;ee8c
	push hl			;ee8d
GETALLOCMAP_A:	; Get alloc map: load accumulator
	ld a,c			;ee8e
	or b			;ee8f
	jp z,GETALLOCMAP_HL		;ee90
	ld hl,(DSM_VAL)		;ee93
	ld a,l			;ee96
	sub c			;ee97
	ld a,h			;ee98
	sbc a,b			;ee99
	call nc,MERGEBLK	;ee9a
GETALLOCMAP_HL:	; Get alloc map: restore HL pointer
	pop hl			;ee9d
	inc hl			;ee9e
	pop bc			;ee9f
	jp GETALLOCMAP_POP		;eea0
GETALLOCMAP_BLK:	; Get alloc map: load block count
	ld hl,(DSM_VAL)		;eea3
	ld c,003h		;eea6
	call SCANDIR		;eea8
	inc hl			;eeab
	ld b,h			;eeac
	ld c,l			;eead
	ld hl,(BSH_VAL)		;eeae
WRDIR_CLEAR:	; Write dir: clear entry (mark deleted)
	ld (hl),000h		;eeb1
	inc hl			;eeb3
	dec bc			;eeb4
	ld a,b			;eeb5
	or c			;eeb6
	jp nz,WRDIR_CLEAR		;eeb7
	ld hl,(DRM_VAL)		;eeba
	ex de,hl		;eebd
	ld hl,(BSH_VAL)		;eebe
	ld (hl),e		;eec1
	inc hl			;eec2
	ld (hl),d		;eec3
	call HOME		;eec4
	ld hl,(MAXSEC)		;eec7
	ld (hl),003h		;eeca
	inc hl			;eecc
	ld (hl),000h		;eecd
	call CHECKNEW_FAIL		;eecf
WRDIR_SETFN:	; Write dir: set function code for write
	ld c,0ffh		;eed2
	call CHECKBLK		;eed4
	call CHECKNEW		;eed7
	ret z			;eeda
	call GETDMADDR		;eedb
	ld a,0e5h		;eede
	cp (hl)			;eee0
	jp z,WRDIR_SETFN		;eee1
	ld a,(BDOS_STACK)		;eee4
	cp (hl)			;eee7
	jp nz,WRDIR_WRSEC		;eee8
	inc hl			;eeeb
	ld a,(hl)		;eeec
	sub 024h		;eeed
	jp nz,WRDIR_WRSEC		;eeef
	dec a			;eef2
	ld (ESSION),a		;eef3
WRDIR_WRSEC:	; Write dir: write directory sector
	ld c,001h		;eef6
	call GETALLOCMAP		;eef8
	call ALCSEC		;eefb
	jp WRDIR_SETFN		;eefe
OPEN_RETURN:	; Open: return result to caller
	ld a,(SEESSION)		;ef01
	jp FUNC12_SET		;ef04
WRDIR:	; Write directory: flush dir sector to disk
	push bc			; write directory: flush modified dir sector to disk
	push af			;ef08
	ld a,(ALCMASK)		;ef09
	cpl			;ef0c
	ld b,a			;ef0d
	ld a,c			;ef0e
	and b			;ef0f
	ld c,a			;ef10
	pop af			;ef11
	and b			;ef12
	sub c			;ef13
	and 01fh		;ef14
	pop bc			;ef16
	ret			;ef17
SETFN:	; Set FCB filename fields for search
	ld a,0ffh		; set filename fields in search template FCB
	ld (SEESSION),a		;ef1a
	ld hl,SEARCHFN		;ef1d
	ld (hl),c		;ef20
	ld hl,(INFO)		;ef21
	ld (SEARCHMOD),hl		;ef24
	call CHECKNEW_FAIL		;ef27
	call HOME		;ef2a
SETFN_CLR:	; Set filename: clear search fields
	ld c,000h		;ef2d
	call CHECKBLK		;ef2f
	call CHECKNEW		;ef32
	jp z,CLOSE_CHECK		;ef35
	ld hl,(SEARCHMOD)		;ef38
	ex de,hl		;ef3b
	ld a,(de)		;ef3c
	cp 0e5h			;ef3d
	jp z,OPEN_GETDMA		;ef3f
	push de			;ef42
	call COMPSEC		;ef43
	pop de			;ef46
	jp nc,CLOSE_CHECK		;ef47
OPEN_GETDMA:	; Open: get DMA address for data transfer
	call GETDMADDR		;ef4a
	ld a,(SEARCHFN)		;ef4d
	ld c,a			;ef50
	ld b,000h		;ef51
OPEN_CHECKA:	; Open: check accumulator for open status
	ld a,c			;ef53
	or a			;ef54
	jp z,CLOSE_CURSEC		;ef55
	ld a,(de)		;ef58
	cp 03fh			;ef59
	jp z,CLOSE_NEXT		;ef5b
	ld a,b			;ef5e
	cp 00dh			;ef5f
	jp z,CLOSE_NEXT		;ef61
	cp 00ch			;ef64
	ld a,(de)		;ef66
	jp z,CLOSE_PUSH		;ef67
	sub (hl)		;ef6a
	and 07fh		;ef6b
	jp nz,SETFN_CLR		;ef6d
	jp CLOSE_NEXT		;ef70
CLOSE_PUSH:	; Close: push BC, begin close sequence
	push bc			;ef73
	ld c,(hl)		;ef74
	call WRDIR		;ef75
	pop bc			;ef78
	jp nz,SETFN_CLR		;ef79
CLOSE_NEXT:	; Close: advance to next extent
	inc de			;ef7c
	inc hl			;ef7d
	inc b			;ef7e
	dec c			;ef7f
	jp OPEN_CHECKA		;ef80
CLOSE_CURSEC:	; Close: get current sector from workspace
	ld a,(CURSEC)		;ef83
	and 003h		;ef86
	ld (ESSION),a		;ef88
	ld hl,SEESSION		;ef8b
	ld a,(hl)		;ef8e
	rla			;ef8f
	ret nc			;ef90
	xor a			;ef91
	ld (hl),a		;ef92
	ret			;ef93
CLOSE_CHECK:	; Close: check extent allocation
	call CHECKNEW_FAIL		;ef94
	ld a,0ffh		;ef97
	jp FUNC12_SET		;ef99
OPEN:	; BDOS func 15: open file
	call DIOCOMP		; func 15 (OPEN): find file in directory, load FCB
	ld c,00ch		;ef9f
	call SETFN		;efa1
OPEN_CHECKNEW:	; Open: check if new extent needed
	call CHECKNEW		;efa4
	ret z			;efa7
	call CHKRO		;efa8
	call GETDMADDR		;efab
	ld (hl),0e5h		;efae
	ld c,000h		;efb0
	call GETALLOCMAP		;efb2
	call SEEKWR		;efb5
	call SETFN_CLR		;efb8
	jp OPEN_CHECKNEW		;efbb
CLOSE:	; BDOS func 16: close file
	ld d,b			; func 16 (CLOSE): update directory with FCB changes
	ld e,c			;efbf
CLOSE_SCAN:	; Close: scan extent for dirty blocks
	ld a,c			;efc0
	or b			;efc1
	jp z,CLOSE_GETBLK		;efc2
	dec bc			;efc5
	push de			;efc6
	push bc			;efc7
	call GETBLKSHIFT		;efc8
	rra			;efcb
	jp nc,MAKE_ROTATE		;efcc
	pop bc			;efcf
	pop de			;efd0
CLOSE_GETBLK:	; Close: get block allocation count
	ld hl,(DSM_VAL)		;efd1
	ld a,e			;efd4
	sub l			;efd5
	ld a,d			;efd6
	sbc a,h			;efd7
	jp nc,MAKE_CHECK		;efd8
	inc de			;efdb
	push bc			;efdc
	push de			;efdd
	ld b,d			;efde
	ld c,e			;efdf
	call GETBLKSHIFT		;efe0
	rra			;efe3
	jp nc,MAKE_ROTATE		;efe4
	pop de			;efe7
	pop bc			;efe8
	jp CLOSE_SCAN		;efe9
MAKE_ROTATE:	; Make: rotate allocation bits
	rla			;efec
	inc a			;efed
	call MERGEBLK_RRCA		;efee
	pop hl			;eff1
	pop de			;eff2
	ret			;eff3
MAKE_CHECK:	; Make: check allocation result
	ld a,c			;eff4
	or b			;eff5
	jp nz,CLOSE_SCAN		;eff6
	ld hl,WBOOT_VEC		;eff9
	ret			;effc
MAKE:	; BDOS func 22: create new file
	ld c,000h		; func 22 (MAKE): create new file, allocate dir entry
	ld e,020h		;efff
MAKESCAN:	; Make: scan directory for free entry
	push de			;f001
	ld b,000h		;f002
	ld hl,(INFO)		;f004
	add hl,bc		;f007
	ex de,hl		;f008
	call GETDMADDR		;f009
	pop bc			;f00c
	call LOGINDSK		;f00d
DELETE_SETTRK:	; Delete: set track for directory write-back
	call SETTRK		;f010
	jp SEEKWR		;f013
DELETE:	; BDOS func 19: delete file
	call DIOCOMP		; func 19 (DELETE): remove file, free dir entry + blocks
	ld c,00ch		;f019
	call SETFN		;f01b
	ld hl,(INFO)		;f01e
	ld a,(hl)		;f021
	ld de,00010h		;f022
	add hl,de		;f025
	ld (hl),a		;f026
RDSEQ_NEWEXT:	; Read seq: check if new extent needed
	call CHECKNEW		;f027
	ret z			;f02a
	call CHKRO		;f02b
	ld c,010h		;f02e
	ld e,00ch		;f030
	call MAKESCAN		;f032
	call SETFN_CLR		;f035
	jp RDSEQ_NEWEXT		;f038
RDSEQ:	; BDOS func 20: read sequential
	ld c,00ch		; func 20 (RDSEQ): read next 128-byte record
	call SETFN		;f03d
RDSEQ_NEXT:	; Read seq: advance to next record, check extent
	call CHECKNEW		;f040
	ret z			;f043
	ld c,000h		;f044
	ld e,00ch		;f046
	call MAKESCAN		;f048
	call SETFN_CLR		;f04b
	jp RDSEQ_NEXT		;f04e
WRSEQ:	; BDOS func 21: write sequential
	ld c,00fh		; func 21 (WRSEQ): write next 128-byte record
	call SETFN		;f053
	call CHECKNEW		;f056
	ret z			;f059
WRSEQ_ALLOC:	; Write seq: allocate new block if needed
	call GETEXTENT		; WRSEQ: allocate new block if current one is full
	ld a,(hl)		;f05d
	push af			;f05e
	push hl			;f05f
	call GETDMADDR		;f060
	ex de,hl		;f063
	ld hl,(INFO)		;f064
	ld c,020h		;f067
	push de			;f069
	call LOGINDSK		;f06a
	call SETFCBEX		;f06d
	pop de			;f070
	ld hl,0000ch		;f071
	add hl,de		;f074
	ld c,(hl)		;f075
	ld hl,0000fh		;f076
	add hl,de		;f079
	ld b,(hl)		;f07a
	pop hl			;f07b
	pop af			;f07c
	ld (hl),a		;f07d
	ld a,c			;f07e
	cp (hl)			;f07f
	ld a,b			;f080
	jp z,WRSEQ_INFO		;f081
	ld a,000h		;f084
	jp c,WRSEQ_INFO		;f086
	ld a,080h		;f089
WRSEQ_INFO:	; Write seq: load user FCB pointer
	ld hl,(INFO)		;f08b
	ld de,0000fh		;f08e
	add hl,de		;f091
	ld (hl),a		;f092
	ret			;f093
RDRANDOM_CHK:	; Random read: check record within extent
	ld a,(hl)		;f094
	inc hl			;f095
	or (hl)			;f096
	dec hl			;f097
	ret nz			;f098
	ld a,(de)		;f099
	ld (hl),a		;f09a
	inc de			;f09b
	inc hl			;f09c
	ld a,(de)		;f09d
	ld (hl),a		;f09e
	dec de			;f09f
	dec hl			;f0a0
	ret			;f0a1
SETRAND:	; Set up random access: compute sector from record
	xor a			; set up random access: compute sector from random record #
	ld (ESSION),a		;f0a3
	ld (CURSEC),a		;f0a6
	ld (CURSEC_HI),a		;f0a9
	call GETALLOC		;f0ac
	ret nz			;f0af
	call GETFCBEX		;f0b0
	and 080h		;f0b3
	ret nz			;f0b5
	ld c,00fh		;f0b6
	call SETFN		;f0b8
	call CHECKNEW		;f0bb
	ret z			;f0be
	ld bc,00010h		;f0bf
	call GETDMADDR		;f0c2
	add hl,bc		;f0c5
	ex de,hl		;f0c6
	ld hl,(INFO)		;f0c7
	add hl,bc		;f0ca
	ld c,010h		;f0cb
WRSEQ_DIRTY:	; Write seq: check dirty flag
	ld a,(WRTFLAG)		;f0cd
	or a			;f0d0
	jp z,WRSEQ_RANDCHK		;f0d1
	ld a,(hl)		;f0d4
	or a			;f0d5
	ld a,(de)		;f0d6
	jp nz,WRSEQ_OR		;f0d7
	ld (hl),a		;f0da
WRSEQ_OR:	; Write seq: OR flags together
	or a			;f0db
	jp nz,WRSEQ_COMPARE		;f0dc
	ld a,(hl)		;f0df
	ld (de),a		;f0e0
WRSEQ_COMPARE:	; Write seq: compare extent number
	cp (hl)			;f0e1
	jp nz,SETRAND_ESSION		;f0e2
	jp SETRAND_NEXT		;f0e5
WRSEQ_RANDCHK:	; Write seq: check random mode flag
	call RDRANDOM_CHK		;f0e8
	ex de,hl		;f0eb
	call RDRANDOM_CHK		;f0ec
	ex de,hl		;f0ef
	ld a,(de)		;f0f0
	cp (hl)			;f0f1
	jp nz,SETRAND_ESSION		;f0f2
	inc de			;f0f5
	inc hl			;f0f6
	ld a,(de)		;f0f7
	cp (hl)			;f0f8
	jp nz,SETRAND_ESSION		;f0f9
	dec c			;f0fc
SETRAND_NEXT:	; Set random: advance DE pointer
	inc de			;f0fd
	inc hl			;f0fe
	dec c			;f0ff
	jp nz,WRSEQ_DIRTY		;f100
	ld bc,0ffech		;f103
	add hl,bc		;f106
	ex de,hl		;f107
	add hl,bc		;f108
	ld a,(de)		;f109
	cp (hl)			;f10a
	jp c,SETRAND_ERR		;f10b
	ld (hl),a		;f10e
	ld bc,IOBYTE		;f10f
	add hl,bc		;f112
	ex de,hl		;f113
	add hl,bc		;f114
	ld a,(hl)		;f115
	ld (de),a		;f116
SETRAND_ERR:	; Set random: error return (FFh)
	ld a,0ffh		;f117
	ld (RANDFLAG),a		;f119
	jp DELETE_SETTRK		;f11c
SETRAND_ESSION:	; Set random: load ESSION flags
	ld hl,ESSION		;f11f
	dec (hl)		;f122
	ret			;f123
RENAME:	; BDOS func 23: rename file
	call DIOCOMP		; func 23 (RENAME): change filename in directory entry
	ld hl,(INFO)		;f127
	push hl			;f12a
	ld hl,WRRNDZ_PUSH		;f12b
	ld (INFO),hl		;f12e
	ld c,001h		;f131
	call SETFN		;f133
	call CHECKNEW		;f136
	pop hl			;f139
	ld (INFO),hl		;f13a
	ret z			;f13d
	ex de,hl		;f13e
	ld hl,0000fh		;f13f
	add hl,de		;f142
	ld c,011h		;f143
	xor a			;f145
RENAME_STORE:	; Rename: store byte to FCB
	ld (hl),a		;f146
	inc hl			;f147
	dec c			;f148
	jp nz,RENAME_STORE		;f149
	ld hl,0000dh		;f14c
	add hl,de		;f14f
	ld (hl),a		;f150
	call ALCSEC		;f151
	call MAKE		;f154
	jp SETFCBEX		;f157
RDRANDOM:	; BDOS func 33: read random
	xor a			; func 33 (RDRANDOM): read record at random position
	ld (RANDFLAG),a		;f15b
	call SETRAND		;f15e
	call CHECKNEW		;f161
	ret z			;f164
	ld hl,(INFO)		;f165
	ld bc,0000ch		;f168
	add hl,bc		;f16b
	ld a,(hl)		;f16c
	inc a			;f16d
	and 01fh		;f16e
	ld (hl),a		;f170
	jp z,RDRANDOM_BC		;f171
	ld b,a			;f174
	ld a,(ALCMASK)		;f175
	and b			;f178
	ld hl,RANDFLAG		;f179
	and (hl)		;f17c
	jp z,RDRANDOM_OPEN		;f17d
	jp RDRANDOM_WRSEQ		;f180
RDRANDOM_BC:	; Random read: set BC = 2 (extent size)
	ld bc,00002h		;f183
	add hl,bc		;f186
	inc (hl)		;f187
	ld a,(hl)		;f188
	and 00fh		;f189
	jp z,RDRANDOM_VER		;f18b
RDRANDOM_OPEN:	; Random read: open extent (func 15)
	ld c,00fh		;f18e
	call SETFN		;f190
	call CHECKNEW		;f193
	jp nz,RDRANDOM_WRSEQ		;f196
	ld a,(WRFLAG)		;f199
	inc a			;f19c
	jp z,RDRANDOM_VER		;f19d
	call RENAME		;f1a0
	call CHECKNEW		;f1a3
	jp z,RDRANDOM_VER		;f1a6
	jp RDRANDOM_RDDIR		;f1a9
RDRANDOM_WRSEQ:	; Random read: write seq alloc path
	call WRSEQ_ALLOC		;f1ac
RDRANDOM_RDDIR:	; Random read: read directory for extent
	call READDIR		;f1af
	xor a			;f1b2
	jp FUNC12_SET		;f1b3
RDRANDOM_VER:	; Random read: call FUNC12 for version check
	call FUNC12		;f1b6
	jp SETFCBEX		;f1b9
RDRANDOM_FLAG:	; Random read: set flag = 1
	ld a,001h		;f1bc
	ld (ESSION2),a		;f1be
WRRANDOM:	; BDOS func 34: write random
	ld a,0ffh		; func 34 (WRRANDOM): write record at random position
	ld (WRFLAG),a		;f1c3
	call READDIR		;f1c6
	ld a,(EXTNUM)		;f1c9
	ld hl,SEARCHA		;f1cc
	cp (hl)			;f1cf
	jp c,WRRANDOM_SEARCH		;f1d0
	cp 080h			;f1d3
	jp nz,WRRANDOM_RET		;f1d5
	call RDRANDOM		;f1d8
	xor a			;f1db
	ld (EXTNUM),a		;f1dc
	ld a,(ESSION)		;f1df
	or a			;f1e2
	jp nz,WRRANDOM_RET		;f1e3
WRRANDOM_SEARCH:	; Random write: search directory for extent
	call SEARCH		;f1e6
	call SEARCHN		;f1e9
	jp z,WRRANDOM_RET		;f1ec
	call GETBLOCK		;f1ef
	call SETSEC		;f1f2
	call RDSEC		;f1f5
	jp READDIR_REC		;f1f8
WRRANDOM_RET:	; Random write: return via FUNC12
	jp FUNC12		;f1fb
FILSIZ_FLAG:	; File size: set flag = 1
	ld a,001h		;f1fe
	ld (ESSION2),a		;f200
FILSIZ:	; BDOS func 35: compute file size
	ld a,000h		; func 35 (FILSIZ): compute file size in records
	ld (WRFLAG),a		;f205
	call DIOCOMP		;f208
	ld hl,(INFO)		;f20b
	call GETEXATTR		;f20e
	call READDIR		;f211
	ld a,(EXTNUM)		;f214
	cp 080h			;f217
	jp nc,FUNC12		;f219
	call SEARCH		;f21c
	call SEARCHN		;f21f
	ld c,000h		;f222
	jp nz,SETREC_ESSION		;f224
	call COMPEXT		;f227
	ld (DESSION2),a		;f22a
	ld bc,WBOOT_VEC		;f22d
	or a			;f230
	jp z,FILSIZ_CLOSE		;f231
	ld c,a			;f234
	dec bc			;f235
	call SETFCB		;f236
	ld b,h			;f239
	ld c,l			;f23a
FILSIZ_CLOSE:	; File size: close file after scanning
	call CLOSE		;f23b
	ld a,l			;f23e
	or h			;f23f
	jp nz,FILSIZ_STORE		;f240
	ld a,002h		;f243
	jp FUNC12_SET		;f245
FILSIZ_STORE:	; File size: store result to APTS
	ld (APTS),hl		;f248
	ex de,hl		;f24b
	ld hl,(INFO)		;f24c
	ld bc,00010h		;f24f
	add hl,bc		;f252
	ld a,(WRTFLAG)		;f253
	or a			;f256
	ld a,(DESSION2)		;f257
	jp z,FILSIZ_SETC		;f25a
	call ADDTOHL		;f25d
	ld (hl),e		;f260
	jp SETREC_SETC		;f261
FILSIZ_SETC:	; File size: load C from accumulator
	ld c,a			;f264
	ld b,000h		;f265
	add hl,bc		;f267
	add hl,bc		;f268
	ld (hl),e		;f269
	inc hl			;f26a
	ld (hl),d		;f26b
SETREC_SETC:	; Set record: set C = 2
	ld c,002h		;f26c
SETREC_ESSION:	; Set record: load ESSION session byte
	ld a,(ESSION)		;f26e
	or a			;f271
	ret nz			;f272
	push bc			;f273
	call GETBLOCK		;f274
	ld a,(ESSION2)		;f277
	dec a			;f27a
	dec a			;f27b
	jp nz,SETREC_SETSEC		;f27c
	pop bc			;f27f
	push bc			;f280
	ld a,c			;f281
	dec a			;f282
	dec a			;f283
	jp nz,SETREC_SETSEC		;f284
	push hl			;f287
	ld hl,(ALLOCVEC)		;f288
	ld d,a			;f28b
SETREC_STORE:	; Set record: store computed record number
	ld (hl),a		;f28c
	inc hl			;f28d
	inc d			;f28e
	jp p,SETREC_STORE		;f28f
	call SETSECTRK		;f292
	ld hl,(MAXENT)		;f295
	ld c,002h		;f298
SETREC_APTS:	; Set record: store to APTS pointer
	ld (APTS),hl		;f29a
	push bc			;f29d
	call SETSEC		;f29e
	pop bc			;f2a1
	call WRSEC		;f2a2
	ld hl,(APTS)		;f2a5
	ld c,000h		;f2a8
	ld a,(NBLOCKS)		;f2aa
	ld b,a			;f2ad
	and l			;f2ae
	cp b			;f2af
	inc hl			;f2b0
	jp nz,SETREC_APTS		;f2b1
	pop hl			;f2b4
	ld (APTS),hl		;f2b5
	call READDATA_SET		;f2b8
SETREC_SETSEC:	; Set record: call SETSEC for position
	call SETSEC		;f2bb
	pop bc			;f2be
	push bc			;f2bf
	call WRSEC		;f2c0
	pop bc			;f2c3
	ld a,(EXTNUM)		;f2c4
	ld hl,SEARCHA		;f2c7
	cp (hl)			;f2ca
	jp c,SETREC_DEC		;f2cb
	ld (hl),a		;f2ce
	inc (hl)		;f2cf
	ld c,002h		;f2d0
SETREC_DEC:	; Set record: decrement counter
	dec c			;f2d2
	dec c			;f2d3
	jp nz,SETREC_CHK7F		;f2d4
	push af			;f2d7
	call GETFCBEX		;f2d8
	and 07fh		;f2db
	ld (hl),a		;f2dd
	pop af			;f2de
SETREC_CHK7F:	; Set record: check for 7Fh boundary
	cp 07fh			;f2df
	jp nz,SETREC_RDDIR		;f2e1
	ld a,(ESSION2)		;f2e4
	cp 001h			;f2e7
	jp nz,SETREC_RDDIR		;f2e9
	call READDIR_REC		;f2ec
	call RDRANDOM		;f2ef
	ld hl,ESSION		;f2f2
	ld a,(hl)		;f2f5
	or a			;f2f6
	jp nz,SETREC_ZERO		;f2f7
	dec a			;f2fa
	ld (EXTNUM),a		;f2fb
SETREC_ZERO:	; Set record: clear field to 0
	ld (hl),000h		;f2fe
SETREC_RDDIR:	; Set record: JP to read directory sector
	jp READDIR_REC		;f300
SETREC:	; BDOS func 36: set random record from sequential
	xor a			; func 36 (SETREC): set random record from sequential pos
	ld (ESSION2),a		;f304
SETREC_CALC:	; Set record: compute 3-byte random record number
	push bc			;f307
	ld hl,(INFO)		;f308
	ex de,hl		;f30b
	ld hl,00021h		;f30c
	add hl,de		;f30f
	ld a,(hl)		;f310
	and 07fh		;f311
	push af			;f313
	ld a,(hl)		;f314
	rla			;f315
	inc hl			;f316
	ld a,(hl)		;f317
	rla			;f318
	and 01fh		;f319
	ld c,a			;f31b
	ld a,(hl)		;f31c
	rra			;f31d
	rra			;f31e
	rra			;f31f
	rra			;f320
	and 00fh		;f321
	ld b,a			;f323
	pop af			;f324
	inc hl			;f325
	ld l,(hl)		;f326
	inc l			;f327
	dec l			;f328
	ld l,006h		;f329
	jp nz,GETDPBVAL_POP2		;f32b
	ld hl,00020h		;f32e
	add hl,de		;f331
	ld (hl),a		;f332
	ld hl,0000ch		;f333
	add hl,de		;f336
	ld a,c			;f337
	sub (hl)		;f338
	jp nz,GETDPBVAL_PUSH		;f339
	ld hl,0000eh		;f33c
	add hl,de		;f33f
	ld a,b			;f340
	sub (hl)		;f341
	and 07fh		;f342
	jp z,GETDPBVAL_POP		;f344
GETDPBVAL_PUSH:	; Get DPB value: push BC, index into DPB
	push bc			;f347
	push de			;f348
	call SETRAND		;f349
	pop de			;f34c
	pop bc			;f34d
	ld l,003h		;f34e
	ld a,(ESSION)		;f350
	inc a			;f353
	jp z,GETDPBVAL_PUSH2		;f354
	ld hl,0000ch		;f357
	add hl,de		;f35a
	ld (hl),c		;f35b
	ld hl,0000eh		;f35c
	add hl,de		;f35f
	ld (hl),b		;f360
	call WRSEQ		;f361
	ld a,(ESSION)		;f364
	inc a			;f367
	jp nz,GETDPBVAL_POP		;f368
	pop bc			;f36b
	push bc			;f36c
	ld l,004h		;f36d
	inc c			;f36f
	jp z,GETDPBVAL_PUSH2		;f370
	call RENAME		;f373
	ld l,005h		;f376
	ld a,(ESSION)		;f378
	inc a			;f37b
	jp z,GETDPBVAL_PUSH2		;f37c
GETDPBVAL_POP:	; Get DPB value: pop BC, return
	pop bc			;f37f
	xor a			;f380
	jp FUNC12_SET		;f381
GETDPBVAL_PUSH2:	; Get DPB value: push HL, secondary lookup
	push hl			;f384
	call GETFCBEX		;f385
	ld (hl),0c0h		;f388
	pop hl			;f38a
GETDPBVAL_POP2:	; Get DPB value: pop BC, return result
	pop bc			;f38b
	ld a,l			;f38c
	ld (ESSION),a		;f38d
	jp SETFCBEX		;f390
GETDPBVAL_FF:	; Get DPB value: set C = FFh (not found)
	ld c,0ffh		;f393
	call SETREC		;f395
	call z,WRRANDOM	;f398
	ret			;f39b
GETDPBVAL_ZERO:	; Get DPB value: set C = 0
	ld c,000h		;f39c
	call SETREC		;f39e
	call z,FILSIZ	;f3a1
	ret			;f3a4
GETDPBVAL:	; Get DPB field value by index
	ex de,hl		; index into DPB: extract field value by offset
	add hl,de		;f3a6
	ld c,(hl)		;f3a7
	ld b,000h		;f3a8
	ld hl,0000ch		;f3aa
	add hl,de		;f3ad
	ld a,(hl)		;f3ae
	rrca			;f3af
	and 080h		;f3b0
	add a,c			;f3b2
	ld c,a			;f3b3
	ld a,000h		;f3b4
	adc a,b			;f3b6
	ld b,a			;f3b7
	ld a,(hl)		;f3b8
	rrca			;f3b9
	and 00fh		;f3ba
	add a,b			;f3bc
	ld b,a			;f3bd
	ld hl,0000eh		;f3be
	add hl,de		;f3c1
	ld a,(hl)		;f3c2
	add a,a			;f3c3
	add a,a			;f3c4
	add a,a			;f3c5
	add a,a			;f3c6
	push af			;f3c7
	add a,b			;f3c8
	ld b,a			;f3c9
	push af			;f3ca
	pop hl			;f3cb
	ld a,l			;f3cc
	pop hl			;f3cd
	or l			;f3ce
	and 001h		;f3cf
	ret			;f3d1
CHKDISK_SETC:	; Check disk: set C = 0Ch
	ld c,00ch		;f3d2
	call SETFN		;f3d4
	ld hl,(INFO)		;f3d7
	ld de,00021h		;f3da
	add hl,de		;f3dd
	push hl			;f3de
	ld (hl),d		;f3df
	inc hl			;f3e0
	ld (hl),d		;f3e1
	inc hl			;f3e2
	ld (hl),d		;f3e3
CHKDISK_NEWEXT:	; Check disk: check if new extent needed
	call CHECKNEW		;f3e4
	jp z,SETFLAGS_POP		;f3e7
	call GETDMADDR		;f3ea
	ld de,0000fh		;f3ed
	call GETDPBVAL		;f3f0
	pop hl			;f3f3
	push hl			;f3f4
	ld e,a			;f3f5
	ld a,c			;f3f6
	sub (hl)		;f3f7
	inc hl			;f3f8
	ld a,b			;f3f9
	sbc a,(hl)		;f3fa
	inc hl			;f3fb
	ld a,e			;f3fc
	sbc a,(hl)		;f3fd
	jp c,SETFLAGS_CLRFN		;f3fe
	ld (hl),e		;f401
	dec hl			;f402
	ld (hl),b		;f403
	dec hl			;f404
	ld (hl),c		;f405
SETFLAGS_CLRFN:	; Set flags: clear filename search fields
	call SETFN_CLR		;f406
	jp CHKDISK_NEWEXT		;f409
SETFLAGS_POP:	; Set flags: pop HL, return
	pop hl			;f40c
	ret			;f40d
	ld hl,(INFO)		;f40e
	ld de,00020h		;f411
	call GETDPBVAL		;f414
	ld hl,00021h		;f417
	add hl,de		;f41a
	ld (hl),c		;f41b
	inc hl			;f41c
	ld (hl),b		;f41d
	inc hl			;f41e
	ld (hl),a		;f41f
	ret			;f420
SETFLAGS_TESS:	; Set flags: load TESSION temp
	ld hl,(TESSION)		;f421
	ld a,(CURDSK)		;f424
	ld c,a			;f427
	call SCANDIR		;f428
	push hl			;f42b
	ex de,hl		;f42c
	call SEEKDIR		;f42d
	pop hl			;f430
	call z,SELECTDISK	;f431
	ld a,l			;f434
	rra			;f435
	ret c			;f436
	ld hl,(TESSION)		;f437
	ld c,l			;f43a
	ld b,h			;f43b
	call GETDPB		;f43c
	ld (TESSION),hl		;f43f
	jp GETALLOCMAP_BLK		;f442
CHKDISK:	; Check if disk changed since last access
	ld a,(LASTDSK)		; check if disk changed since last access (compare drive #)
	ld hl,CURDSK		;f448
	cp (hl)			;f44b
	ret z			;f44c
	ld (hl),a		;f44d
	jp SETFLAGS_TESS		;f44e
SETFLAGS:	; Set FCB flags for directory update
	ld a,0ffh		; set FCB flags: mark for directory update
	ld (DIRTYFLAG),a		;f453
	ld hl,(INFO)		;f456
	ld a,(hl)		;f459
	and 01fh		;f45a
	dec a			;f45c
	ld (LASTDSK),a		;f45d
	cp 01eh			;f460
	jp nc,RESETDSK_STK		;f462
	ld a,(CURDSK)		;f465
	ld (DCNT),a		;f468
	ld a,(hl)		;f46b
	ld (DCNT_HI),a		;f46c
	and 0e0h		;f46f
	ld (hl),a		;f471
	call CHKDISK		;f472
RESETDSK_STK:	; Reset disk: load BDOS stack boundary
	ld a,(BDOS_STACK)		;f475
	ld hl,(INFO)		;f478
	or (hl)			;f47b
	ld (hl),a		;f47c
	ret			;f47d
	ld a,022h		;f47e
	jp FUNC12_SET		;f480
RESETDSK:	; BDOS func 13: reset disk system
	ld hl,WBOOT_VEC		; func 13 (RESETDSK): reset all drives, clear login vector
	ld (DESSION),hl		;f486
	ld (TESSION),hl		;f489
	xor a			;f48c
	ld (CURDSK),a		;f48d
	ld hl,DMA_DEFAULT		;f490
	ld (DIRSEC),hl		;f493
	call READDATA_SET		;f496
	jp SETFLAGS_TESS		;f499
SELDSK:	; BDOS func 14: select disk
	call CLRFCBEX		; func 14 (SELDSK): select disk, log in if new
	call SETFLAGS		;f49f
	jp WRSEQ		;f4a2
	call SETFLAGS		;f4a5
	jp SETRAND		;f4a8
SETATTR:	; BDOS func 30: set file attributes
	ld c,000h		; func 30 (SETATTR): set file attributes in directory
	ex de,hl		;f4ad
	ld a,(hl)		;f4ae
	cp 03fh			;f4af
	jp z,SELDSK_SETFN		;f4b1
	call GETEXTENT		;f4b4
	ld a,(hl)		;f4b7
	cp 03fh			;f4b8
	call nz,CLRFCBEX	;f4ba
	call SETFLAGS		;f4bd
	ld c,00fh		;f4c0
SELDSK_SETFN:	; Select disk: set filename for validation
	call SETFN		;f4c2
	jp SETSECTRK_ALLOC		;f4c5
	ld hl,(SEARCHMOD)		;f4c8
	ld (INFO),hl		;f4cb
	call SETFLAGS		;f4ce
	call SETFN_CLR		;f4d1
	jp SETSECTRK_ALLOC		;f4d4
GETROV:	; BDOS func 29: get R/O disk vector
	call SETFLAGS		; func 29 (GETROV): get read-only disk vector
	call OPEN		;f4da
	jp OPEN_RETURN		;f4dd
	call SETFLAGS		;f4e0
	jp RDRANDOM_FLAG		;f4e3
WRRNDZ:	; BDOS func 40: write random with zero fill
	call SETFLAGS		; func 40 (WRRNDZ): write random with zero-filled gaps
	jp FILSIZ_FLAG		;f4e9
	call CLRFCBEX		;f4ec
	call SETFLAGS		;f4ef
	jp RENAME		;f4f2
	call SETFLAGS		;f4f5
	call DELETE		;f4f8
	jp OPEN_RETURN		;f4fb
RESETDRV:	; BDOS func 37: reset individual drive
	ld hl,(TESSION)		; func 37 (RESETDRV): reset individual drive
	jp RESETDRV_STORE		;f501
	ld a,(CURDSK)		;f504
	jp FUNC12_SET		;f507
	ex de,hl		;f50a
	ld (DIRSEC),hl		;f50b
	jp READDATA_SET		;f50e
	ld hl,(BSH_VAL)		;f511
	jp RESETDRV_STORE		;f514
	ld hl,(DESSION)		;f517
	jp RESETDRV_STORE		;f51a
	call SETFLAGS		;f51d
	call RDSEQ		;f520
	jp OPEN_RETURN		;f523
	ld hl,(DPBADDR)		;f526
RESETDRV_STORE:	; Reset drive: store HL to ESSION
	ld (ESSION),hl		;f529
	ret			;f52c
	ld a,(LASTDSK)		;f52d
	cp 0ffh			;f530
	jp nz,RESETDRV_MASK		;f532
	ld a,(BDOS_STACK)		;f535
	jp FUNC12_SET		;f538
RESETDRV_MASK:	; Reset drive: AND 1Fh mask for drive bits
	and 01fh		;f53b
	ld (BDOS_STACK),a		;f53d
	ret			;f540
	call SETFLAGS		;f541
	jp GETDPBVAL_FF		;f544
	call SETFLAGS		;f547
	jp GETDPBVAL_ZERO		;f54a
	call SETFLAGS		;f54d
	jp CHKDISK_SETC		;f550
	ld hl,(INFO)		;f553
	ld a,l			;f556
	cpl			;f557
	ld e,a			;f558
	ld a,h			;f559
	cpl			;f55a
	ld hl,(TESSION)		;f55b
	and h			;f55e
	ld d,a			;f55f
	ld a,l			;f560
	and e			;f561
	ld e,a			;f562
	ld hl,(DESSION)		;f563
	ex de,hl		;f566
	ld (TESSION),hl		;f567
	ld a,l			;f56a
	and e			;f56b
	ld l,a			;f56c
	ld a,h			;f56d
	and d			;f56e
	ld h,a			;f56f
	ld (DESSION),hl		;f570
	ret			;f573
RESETDRV_DIRTY:	; Reset drive: check DIRTYFLAG
	ld a,(DIRTYFLAG)		;f574
	or a			;f577
	jp z,WRRNDZ_ENTSP		;f578
	ld hl,(INFO)		;f57b
	ld (hl),000h		;f57e
	ld a,(DCNT_HI)		;f580
	or a			;f583
	jp z,WRRNDZ_ENTSP		;f584
	ld (hl),a		;f587
	ld a,(DCNT)		;f588
	ld (LASTDSK),a		;f58b
	call CHKDISK		;f58e
WRRNDZ_ENTSP:	; Write random zero: load entry SP
	ld hl,(ENTSP_HI)		;f591
	ld sp,hl		;f594
	ld hl,(ESSION)		;f595
	ld a,l			;f598
	ld b,h			;f599
	ret			;f59a
	call SETFLAGS		;f59b
	ld a,002h		;f59e
	ld (ESSION2),a		;f5a0
	ld c,000h		;f5a3
	call SETREC_CALC		;f5a5
	call z,FILSIZ	;f5a8
	ret			;f5ab
WRRNDZ_PUSH:	; Write random zero: push HL before fill
	push hl			;f5ac
DESSION:	; Destination work pointer
	nop			;f5ad
	nop			;f5ae
TESSION:	; Temp session save
	nop			;f5af
	nop			;f5b0
DIRSEC:	; Current directory sector
	add a,b			;f5b1
	nop			;f5b2
MAXSEC:	; Max sector on current track
	nop			;f5b3
	nop			;f5b4
HTRACK:	; Home track position
	nop			;f5b5
	nop			;f5b6
TRANSTBL:	; SECTRAN table pointer (from DPH)
	nop			;f5b7
	nop			;f5b8
ALLOCVEC:	; Allocation vector pointer (from DPH)
	nop			;f5b9
	nop			;f5ba
DPBADDR:	; Current DPB address pointer
	nop			;f5bb
	nop			;f5bc
SPT_VAL:	; Sectors per track (from DPB)
	nop			;f5bd
	nop			;f5be
BSH_VAL:	; Block shift factor (from DPB)
	nop			;f5bf
	nop			;f5c0
EXM_VAL:	; Extent mask (from DPB)
	nop			;f5c1
	nop			;f5c2
CSVEC:	; Check vector pointer (from DPH)
	nop			;f5c3
NBLOCKS:	; Number of directory blocks
	nop			;f5c4
ALCMASK:	; Allocation mask (BLM from DPB)
	nop			;f5c5
DSM_VAL:	; Maximum block number (from DPB)
	nop			;f5c6
	nop			;f5c7
ALCBLK:	; Allocation block count (DSM from DPB)
	nop			;f5c8
	nop			;f5c9
DRM_VAL:	; Maximum directory entry (from DPB)
	nop			;f5ca
	nop			;f5cb
AL01_VAL:	; AL0+AL1 allocation bitmap bytes
	nop			;f5cc
	nop			;f5cd
CKS_VAL:	; Check vector size (from DPB)
	nop			;f5ce
	nop			;f5cf
OFF_VAL:	; Track offset (system tracks, from DPB)
	nop			;f5d0
	nop			;f5d1
RANDFLAG:	; Random access mode flag
	nop			;f5d2
WRFLAG:	; Write mode flag
	nop			;f5d3
SEESSION:	; Search session flag
	nop			;f5d4
ESSION2:	; Entry session 2
	nop			;f5d5
LASTDSK:	; Last disk accessed
	nop			;f5d6
DESSION2:	; Disk session save 2
	nop			;f5d7
SEARCHFN:	; Search function code
	nop			;f5d8
SEARCHMOD:	; Search mode flags
	nop			;f5d9
	nop			;f5da
	nop			;f5db
	nop			;f5dc
WRTFLAG:	; Write pending flag
	nop			;f5dd
DIRTYFLAG:	; Directory dirty flag
	nop			;f5de
DCNT:	; Directory entry count
	nop			;f5df
DCNT_HI:	; Directory entry count high byte
	nop			;f5e0
SEARCHA:	; Search area flags
	nop			;f5e1
SEARCHL:	; Search length
	nop			;f5e2
EXTNUM:	; Current extent number
	nop			;f5e3
	nop			;f5e4
APTS:	; Allocation pointer scratch
	nop			;f5e5
	nop			;f5e6
MAXENT:	; Maximum entry number for current search
	nop			;f5e7
	nop			;f5e8
DIROFF:	; Directory entry offset (0-3 within sector)
	nop			;f5e9
CURSEC:	; Current sector number
	nop			;f5ea
CURSEC_HI:	; Current sector high byte
	nop			;f5eb
MAXBLK:	; Max block number
	nop			;f5ec
	nop			;f5ed
	nop			;f5ee
	nop			;f5ef
	nop			;f5f0
	nop			;f5f1
	nop			;f5f2
	nop			;f5f3
BDOS_VARS:	; BDOS work variables (NOPs = zeroed at init)
	nop			;f5f4
	nop			;f5f5
	nop			;f5f6
	nop			;f5f7
	nop			;f5f8
	nop			;f5f9
	nop			;f5fa
	nop			;f5fb
	nop			;f5fc
	nop			;f5fd
	nop			;f5fe
	nop			;f5ff
