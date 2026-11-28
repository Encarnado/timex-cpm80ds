; =====================================================================
; cbios_residue.inc -- RAM residue in the A1.1 system image
; =====================================================================
; The CBIOS sector buffer (BLBUFF, 256 bytes at FCEDh) and the 32-byte
; BIOS stack after it are uninitialised RAM.  When TMX ran SYSGEN in
; 1986 that RAM held leftovers (fragments of Z80 code), and they were
; written to the system tracks with everything else.  The bytes have
; no function; they are reproduced only so that the A1.1 reference
; build is byte-identical to the original disk.  A1.2 uses E5h fill.
; Extracted from ref/cpm_system_tracks.bin, offset 1700h + 06EDh.
; =====================================================================

	defb	0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h
	defb	0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h
	defb	0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h
	defb	0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h
	defb	0E5h, 0E5h, 0E6h, 07Fh, 0F5h, 087h, 0FAh, 049h, 032h, 02Ah, 00Bh, 040h, 07Eh, 0B7h, 0CAh, 038h
	defb	032h, 0F1h, 0C5h, 047h, 004h, 02Bh, 005h, 0CAh, 023h, 032h, 07Eh, 0D5h, 02Fh, 05Fh, 016h, 0FFh
	defb	019h, 0D1h, 0C3h, 014h, 032h, 07Eh, 0B7h, 0CAh, 046h, 032h, 03Dh, 047h, 02Bh, 07Eh, 004h, 005h
	defb	0CAh, 046h, 032h, 0CDh, 0D8h, 033h, 005h, 0C3h, 02Ah, 032h, 0F1h, 02Bh, 03Ch, 03Dh, 0CAh, 043h
	defb	032h, 02Bh, 0C3h, 03Bh, 032h, 07Eh, 0E1h, 0C9h, 0C1h, 0E1h, 0C9h, 03Eh, 02Eh, 0CDh, 0D8h, 033h
	defb	0CDh, 0D8h, 033h, 0F1h, 0E6h, 03Fh, 0C5h, 02Ah, 018h, 040h, 04Fh, 006h, 000h, 009h, 044h, 0CDh
	defb	014h, 019h, 045h, 0CDh, 014h, 019h, 0C1h, 0E1h, 01Bh, 01Ah, 0C9h, 0E5h, 0CDh, 055h, 00Bh, 0E1h
	defb	0C4h, 082h, 032h, 0F5h, 011h, 0E9h, 03Dh, 01Ah, 03Ch, 04Fh, 01Ah, 077h, 013h, 02Bh, 00Dh, 0C2h
	defb	078h, 032h, 0F1h, 0C9h, 0FEh, 00Dh, 0C8h, 0FEh, 03Bh, 0C8h, 0D1h, 0C3h, 09Dh, 004h, 006h, 000h
	defb	0C5h, 0E5h, 02Bh, 0CDh, 0C8h, 00Bh, 0FEh, 027h, 0CAh, 07Dh, 033h, 0FEh, 022h, 0CAh, 07Dh, 033h
	defb	0FEh, 03Ch, 0CAh, 09Bh, 033h, 0FEh, 03Eh, 0CAh, 0A6h, 033h, 0FEh, 025h, 0CAh, 0D3h, 032h, 0FEh
	defb	02Ch, 0CAh, 0B0h, 033h, 0FEh, 020h, 0CAh, 0B0h, 033h, 0FEh, 009h, 0CAh, 0B0h, 033h, 0FEh, 03Bh
	defb	0CAh, 0B0h, 033h, 0FEh, 021h, 0CCh, 029h, 00Bh, 0FEh, 00Dh, 0CAh, 0CDh, 033h, 077h, 02Bh, 0CDh
	defb	0EAh, 00Ah, 0C3h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h, 0E5h
