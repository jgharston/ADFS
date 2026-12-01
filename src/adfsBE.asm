; ACORN ADFS ROM SOURCE FOR ELECTRON AND BBC
; ==========================================
; ADFS ORIGINAL CODE BY HUGO TYSON COPYRIGHT ACORN COMPUTERS
; ASSEMBLY COMMENTARY COPYRIGHT J.G.HARSTON
; IDE DRIVERS BY J.G.HARSTON
; MMC DRIVERS BY HOGLET/ZORN/STARDOT COMMUNITY
;
; Assemble the code by starting the build with one of the master include
; files to set up the defines for the required build. This code will
; build:
;  ADFS Electron SCSI v1.00
;  ADFS Master SCSI v1.50r9
;  ADFS Master IDE  v1.53r24
;  ADFS Master MMC


; OPTIMISE flag sets how hard to optimise
; 1 Use 65C12 coding where possible
; 2 Subroutines for ReadCMOS, DiskSpeed, SetAttr, GetFilename, NextEntry, PointToCtrl
; 3 Rewritten disk error generation
; 4 Crunch OSARGS, BGET/BPUT update, CheckOpen
; 5 Tail optimise sector_address to side/track/sector, LoadFSM, RootSector
; 6 Merge *CAT/*EX, loop some code, crunch BGET return, SetDriveCommand, CheckAddr, SectToCtrl
;
; SQUEEZE options
; todo: LDA &C314-WS,Y->STA &C22C-WS,Y  LDA &C230-WS,Y->STA &C22C-WS,Y  etc.

; Other options, set from launch file:
; TARGETOS		Target machine MOS
; FLOPPY		Include floppy drivers
; HD_SCSI		Build with SCSI drivers (only one possible)
; HD_IDE		Build with IDE drivers (only one possible)
; HD_MMC		Build with MMC drivers (only one possible)
; WSBASE		Base of workspace, eg &E00, &B000, &C000
; FULL_INFO		Full *INFO
; FULL_ACCESS		Full OSFILE 1-4
; UNSUPPORTED_OSFILE	Unknown OSFILE returns A preserved
; PRESERVE_CONTEXT	Ctrl-Break doesn't lose context
; LARGE_DISK		Future development
; TRIM_REDUNDANT	Remove redundant code


; Testing 2016/04/09
;  TRIM_REDUNDANT works.
;  OPTIMISE=1 works (use 65c12 ops)
;  OPTIMISE=2 works (subroutines for major chunks)
;  OPTIMISE=3 works (rewritten disk error routine)
;  OPTIMISE=4 works (crunched OSARGS, BGET/BPUT, CheckOpen)
;  OPTIMISE=5 works (tail optimised sector_addr conversion, LoadFSM, RootSector)
;  OPTIMISE=6 testing, appears to work


; Sanity check
; ------------
IF (HD_SCSI AND HD_IDE) OR (HD_SCSI AND HD_MMC) OR (HD_IDE AND HD_MMC)
	ERROR "Cannot build for multiple device drivers"
ENDIF


; Target-specific equates
; -----------------------
IF   TARGETOS=0
  CPU 0			; 6502
  VERBASE=&100		; Electron
  HDDBASE=&FC40		; Hard drive controller
  FDCBASE=&FCC4		; Floppy controller
  DRVSEL =FDCBASE-4	; Drive control register
  FDCRES =&20		; Reset FDC
  FDCSIDE=&04		; Side select
  ROMSEL =&FE05		; ROM select register
  VIABASE=&FC60		; 6522 VIA
  TUBEIO =&FCE5		; Tube data port
  FILEBLK=&02E2		; OSFILE control block
ELIF TARGETOS=1 OR TARGETOS=2
  CPU 0			; 6502
  VERBASE=&130		; BBC B, BBC B+
  HDDBASE=&FC40		; Hard drive controller
  FDCBASE=&FE84		; Floppy controller
  DRVSEL =FDCBASE-4	; Drive control register
  FDCRES =&20		; Reset FDC
  FDCSIDE=&04		; Side select
  ROMSEL =&FE30		; ROM select register
  VIABASE=&FE60		; 6522 VIA
  TUBEIO =&FEE5		; Tube data port
  FILEBLK=&02EE         ; OSFILE control block
ELIF TARGETOS>2
  CPU 1			; 65c12
  VERBASE=&150		; Master
  HDDBASE=&FC40		; Hard drive controller
  FDCBASE=&FE28		; Floppy controller
  DRVSEL =FDCBASE-4	; Drive control register
  FDCRES =&04		; Reset FDC
  FDCSIDE=&10		; Side select
  ROMSEL =&FE30		; ROM select register
  VIABASE=&FE60		; 6522 VIA
  TUBEIO =&FEE5		; Tube data port
  FILEBLK=&02EE		; OSFILE control block
ENDIF

SLOWFDC =? FALSE	; Settle FDC on low numbered tracks
IRQFIX  =? FALSE	; Ignore IRQs if ADFS not selected
WS=&C000-WSBASE		; Offset from &C000 to workspace
HD_NONE=((HD_SCSI=0) AND (HD_IDE=0) AND (HD_MMC=0))
VERSION=VERBASE OR (PRESERVE_CONTEXT AND 1) OR (HD_IDE AND 2) OR (HD_MMC AND 6) OR (HD_NONE AND 8) OR (SLOWFDC AND &10)
; Version number x.yz
;                1.0z = Electron
;                1.1z = Electron with COMPACT and floppy bugfixes
;                1.2z = reserved
;                1.3z = BBC B/B+
;                1.4z = Version with patch for 32016 CoPro
;                1.5z = Master
;             z=%abcd
;                |||+---preserve context on break and various bugfixes
;                000----SCSI drivers
;                001----IDE drivers
;                010----DossyTronics SCSI2 drivers
;                011----User port MMC drivers
;                100----Device drivers in parallel ROMs (eg Pegasus)
;                +------reserved

IF TARGETOS>2
  USE6502=FALSE		; Don't avoid 65C02 instructions
ELSE
  USE6502=TRUE		; Must avoid 65C02 instructions
ENDIF
IF TARGETOS>2 AND OPTIMISE>=1
  USE65C12=TRUE		; Squash (zp),0, JMP/BRA, etc. where possible
ELSE
  USE65C12=FALSE
ENDIF
IF HD_IDE
  DRV4=&80              ; b7=All four drives on IDE device 0
; DRV4=&00              ; b7=Drives 0/1 on device 0, drives 2/3 on device 1
ELSE
  DRV4=&00
ENDIF

; BOILERPLATE
; -----------
OSBYTE=&FFF4
OSWRCH=&FFEE
OSNEWL=&FFE7
OSASCI=&FFE3
OSRDCH=&FFE0

; ROM HEADER
; ==========
ORG &8000
.L8000	EQUB &00       			; No language entry
	EQUB &00
	EQUB DRV4			; Use as configuration options
	JMP  L9ACE			; Jump to service handler
	EQUB &82			; Service ROM, 6502 code
	EQUB L8017-L8000		; Offset to (C) string
	EQUB VERSION AND &FF		; Binary version number
	EQUS "Acorn ADFS",0		; ROM Title
	EQUB (VERSION DIV 256)+48	; Version string
IF VERSION<&150
	EQUS "."
ENDIF
	EQUB ((VERSION AND &F0)DIV 16)+48
	EQUB (VERSION AND &0F)+48
.L8017 EQUB &00				; Copyright string
IF   HD_MMC
       EQUS "(C)2016",0
ELIF HD_IDE
;;     EQUS "(C)2005",0
       EQUS "(C)2015",0
ELSE
IF TARGETOS>2
       EQUS "(C)1984",0
ELSE
       EQUS "(C)1983 Acorn",0
ENDIF
ENDIF


; Claim Tube if present
; ---------------------
.L8020 LDY #&04
       BIT &CD
       BPL L8039        ;; Exit with no Tube present
.L8026 LDA (&B0),Y      ;; Copy address to &C227-2A
       STA &C226-WS,Y
       DEY
       BNE L8026
IF USE6502
       LDA &CD
       ORA #&40
       STA &CD          ;; Flag Tube being used
ELSE
       LDA #&40
       TSB &CD          ;; Flag Tube being used
ENDIF
.L8032 LDA #&C4         ;; ADFS Tube ID=&04, &C0=Claim
       JSR &0406        ;; Claim Tube
       BCC L8032        ;; Loop until claim successful
.L8039 RTS

; Release Tube if used, and restore Screen settings
; -------------------------------------------------
.L803A	BIT &CD
	BVC L8047	; Tube not being used
	LDA #&84	; ADFS Tube ID=&04, &80=Release
	JSR &0406	; Release Tube
IF USE6502
	PHP
	SEI
	LDA &CD
	AND #&BF
	STA &CD		; Reset Tube being used
	PLP
ELSE
	LDA #&40
	TRB &CD		; Reset Tube being used flag
ENDIF
.L8047
IF TARGETOS>2
	LDA &C2D7-WS	; Screen memory used?
	BEQ L804F	; Exit if screen unchanged
	STA &FE34	; Restore screen setting
.L804F	STZ &C2D7-WS	; Clear screen flag
ENDIF
	RTS

; Check for screen memory
; -----------------------
; Put Master shadow screen memory into main memory if I/O address specifies &FFFExxxx
.L8053
IF TARGETOS>2
       PHY              ;; Save Y
       LDY &FE34        ;; Get current Screen setting
       STY &C2D7        ;; Save it
       INX              ;; Address=&FFxxxxxx?
       BNE L806D        ;; Not I/O memory, exit
       CMP #&FE         ;; Address=&FFFExxxx?
       BNE L806D        ;; Not screen memory, exit
       TYA              ;; Get current screen state into A
       ROR A            ;; Move to Cy
       LDA #&04
       TRB &FE34        ;; Put normal RAM in memory
       BCC L806D        ;; Exit if shadow screen being displayed
       TSB &FE34        ;; Put shadow RAM in memory
.L806D PLY              ;; Restore Y
       RTS
ENDIF


;; DRIVE ACCESS ROUTINES
;; =====================
;; This is the drive access subsystem. Access to drives 4 to 7 access
;; floppy drives 0 to 3 with the 1770 FDC. Access to drives 0 to 3 access
;; hard drives 0 to 3 if a hard drive interface is present. If there is
;; no hard drive interface, access to drives 0 to 3 accesses floppy drives
;; 0 to 3.
;;
;; Read hard drive status. Waits for status value to settle before returning
;; -------------------------------------------------------------------------
IF HD_MMC
;; Drive status is not used in the SD Code
ENDIF
IF HD_IDE
.L806F PHP
.L8070 LDA &FC47        ;; Get IDE status
       STA &CC          ;; Save this value
       LDA &FC47        ;; Get IDE status
       CMP &CC          ;; Compare with previous status
       BNE L8070        ;; Loop until status stays same
       PLP
       RTS
ENDIF
IF HD_SCSI
.L806F PHP
.L8070 LDA HDDBASE+1	;; Get SCSI status
       STA &CC          ;; Save this value
       LDA HDDBASE+1	;; Get SCSI status
       CMP &CC          ;; Compare with previous status
       BNE L8070        ;; Loop until status stays same
       PLP
       RTS
ENDIF

IF HD_IDE
.X807E RTS
;      NOP
;      NOP
;      NOP
;      RTS
ENDIF
IF HD_IDE OR HD_MMC OR HD_NONE
.ReadBreak
       LDA &028D
       AND #&01
       RTS
ENDIF
IF HD_IDE OR HD_MMC
.WaitForData
       PHA              ; Balance stack
.WaitForLp
       PLA
       LDA &FC47        ; Get status
       PHA
       AND #8
       BEQ WaitForLp    ; Loop until data ready
       PLA              ; Return status
       RTS
ENDIF
IF NOT(HD_SCSI)
.MountCheck
       JSR LA19E        ; Do *MOUNT, then reselect ADFS
       JMP L9B50
ENDIF
IF HD_IDE
       EQUB &F9
ENDIF

IF HD_SCSI
; Set SCSI to command mode
; ------------------------
.L807E LDY #&00         ;; Useful place to set Y=0
.L8080 LDA #&01
       PHA              ;; Save data value
.L8083 JSR L806F        ;; Get SCSI status
       AND #&02         ;; BUSY?
       BNE L8083        ;; Loop until not BUSY
       PLA              ;; Get data value back
       STA HDDBASE+0	;; Write to SCSI data
       STA HDDBASE+2	;; Write to SCSI select to strobe it
.L8091 JSR L806F        ;; Get SCSI status
       AND #&02         ;; BUSY?
       BEQ L8091        ;; Loop until not BUSY
ENDIF
.L8098 RTS

; Initialise retries value
; ------------------------
.L8099 LDA &C200-WS	;; Get default retries
       STA &CE          ;; Set current retries
.L809E RTS
;;
;;
.L809F JMP L82C9	;; Jump to 'Escape' error
;;
;;
;; Access a drive using SCSI protocol
;; ==================================
;; Transfer up to &FF00 bytes at a time
;; XY=>control block:
;;   XY+ 0  Flag on entry, Returned result on exit
;;   XY+ 1  Addr0
;;   XY+ 2  Addr1
;;   XY+ 3  Addr2
;;   XY+ 4  Addr3
;;   XY+ 5  Command
;;   XY+ 6  Drive+Sector b16-19
;;   XY+ 7  Sector b8-b15
;;   XY+ 8  Sector b0-b7
;;   XY+ 9  Sector Count
;;   XY+10  -
;;   XY+11  Length0
;;   XY+12  Length1
;;   XY+13  Length2
;;   XY+14  Length3
;;   XY+15
;;
;; On exit: A=result. 0=OK, <>0=error, with ADFS error block filled in
;; ADFS Error Information:
;;   &C2D0 Sector b0-b7
;;   &C2D1 Sector b8-b15
;;   &C2D2 Sector b16-b19 and Drive
;;   &C2D3 SCSI error number
;;   &C2D4 Channel number if &C2D3.b7=1
;;
.L80A2 JSR L8328        ;; Wait for ensuring to complete
       STX &B0
       STY &B1          ;; &B0/1=>control block
       JSR LA6FD        ;; Check if directory loaded
       LDY #&05
       LDA (&B0),Y      ;; Get Command
       CMP #&2F         ;; Verify?
       BEQ L80DF        ;; Jump directly to do it
       CMP #&1B         ;; Park?
       BEQ L80DF        ;; Jump directly to do it
       JSR L8099        ;; Set number of retries
       BPL L80D7        ;; Jump into middle of retry loop
;;
;; This loop tries to access a drive. If the action returns 'Not ready' it
;; retries a number of times, allowing interuption by an Escape event.
;;
.L80BD JSR L80DF        ;; Do the specified command
IF HD_IDE OR HD_MMC
       BEQ L809E        ;; Exit if ok
ELSE
       BEQ L8098        ;; Exit if ok
ENDIF
       CMP #&04         ;; Not ready?
       BNE L80D7        ;; Skip past if result<>Not ready
;;                         If Drive not ready, pause a bit
       LDY #&19         ;; Loop 25*256*256 times
.L80C8 BIT &FF          ;; Escape pressed?
       BMI L809F        ;; Abort with Escape error (shouldn't this return Abort?)
       SEC
       SBC #&01
       BNE L80C8        ;; Loop 256 times with A
       DEX
       BNE L80C8        ;; Loop 256 times with X
       DEY
       BNE L80C8        ;; Loop 25 times with Y
;;
.L80D7 CMP #&40         ;; Result=Write protected?
       BEQ L80DF        ;; Abort immediately
       DEC &CE          ;; Dec number of retries
       BPL L80BD        ;; Jump to try again
;;                         Drop through to try once more
;;
;; Try to access a drive
;; ---------------------
.L80DF
IF TARGETOS>2
	LDY #&04
	LDA (&B0),Y	;; Get Addr3
	TAX		;; X=Addr3 - I/O or Language
	DEY
	LDA (&B0),Y	;; Get Addr2 - Screen bank
	JSR L8053	;; Set I/O and Screen settings
ENDIF
;;
;; No hard drive present, drive 0 to 7 map onto floppies 0 to 3.
;; When hard drives are present, drives 4 to 7 map onto floppies 0 to 3.
;;
IF FLOPPY
       LDA &CD          ;; Get ADFS I/O status
       AND #&20         ;; Hard drive present?
       BNE L8111        ;; Jump when hard drive present
;;
;; Access a floppy drive
;; ---------------------
.L80F0 JSR LBA4B        ;; Do floppy operation
       BEQ L8110        ;; Completed ok
       PHA              ;; Save result
IF OPTIMISE<6
       LDY #&06         ;; Update ADFS error infomation
       LDA (&B0),Y      ;; Get Drive+Sector b16-b19
       ORA &C317-WS	;; OR with current drive
ELSE
       JSR GetDrive
ENDIF
       STA &C2D2-WS	;; Store
       INY
       LDA (&B0),Y      ;; Get Sector b8-b15
       STA &C2D1-WS
       INY
       LDA (&B0),Y      ;; Get Sector b0-b7
       STA &C2D0-WS
       PLA              ;; Restore result
       STA &C2D3-WS	;; Store
.L8110 RTS
ENDIF
;;
;; Hard drive hardware is present. Check what drive is being accessed.
;;
.L8111
IF OPTIMISE<6
       LDY #&06
       LDA (&B0),Y	;; Get drive
       ORA &C317-WS	;; OR with current drive
ELSE
       JSR GetDrive
ENDIF
IF FLOPPY
       BMI L80F0        ;; Jump back with 4,5,6,7 as floppies
ENDIF
;;
;; Access a hard drive via the SCSI API
;; ------------------------------------
IF HD_MMC
       LDY #&00
ENDIF
IF HD_IDE
       LDY #&00
       NOP
ENDIF
IF HD_SCSI
       JSR L807E        ;; Write &01 to SCSI, returns Y=0
			;; Put SCSI in command mode
ENDIF

; Check transfer address for Tube or I/O transfer
; -----------------------------------------------
       INY		;; Y=1
       LDA (&B0),Y	;; Get Addr0
       STA &B2
       INY
       LDA (&B0),Y	;; Get Addr1
       STA &B3		;; &B2/3=address b0-b15
       INY
       LDA (&B0),Y      ;; Get Addr2
       CMP #&FE
       BCC L8134        ;; Addr<&FFFE0000, language space
       INY
       LDA (&B0),Y      ;; Get Addr3
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
       BEQ L8137        ;; Address &FFxxxxxx, use I/O memory
.L8134 JSR L8020        ;; Claim Tube

; Do a data transfer to/from a hard drive device
; ----------------------------------------------
.L8137
IF HD_MMC
	; Do an MMC data transfer
	; -----------------------
	INCLUDE "MMC_Driver.asm"
ENDIF
IF HD_IDE
	; Do an IDE data transfer
	; -----------------------
       LDY #5           ;; Get command
       LDA (&B0),Y
       CMP #&09		;; CC=Read, CS=Write
       AND #&FD         ;; Jump if Read (&08) or Write (&0A)
       EOR #&08
       BEQ CommandOk
       LDA #&27         ;; Return 'unsupported command' otherwise
       BNE CommandExit
.CommandOk
       LDY #9
.CommandSaveLp
       LDA &7F,Y        ;; Save &80-&89 and copy block
       PHA
       LDA (&B0),Y
       STA &7F,Y
       DEY
       BNE CommandSaveLp
       LDA &B0
       PHA
       LDA &B1
       PHA
       JSR UpdateDrive  ;; Merge drive, returns A=&7F, Y is still &00
       STA &B0          ;; Point to block in RAM at &007F+1
       STY &B1
       PHP              ;; Set shape to c*4*64
       JSR SetGeometry
       PLP
.CommandLoop
       LDX #2
.Twice                  ;; First pass to seek sector
       BIT &CD
       BVC CommandStart ;; Accessing I/O memory
       PHP
       TXA
       PHA
       LDX #&27         ;; Point to address block
       LDY #&C2
       JSR TubeAction   ;; Set Tube action
       PLA
       TAX
       PLP
.CommandStart           ;; C=R/W, &B0/1=>block
       JSR SetSector    ;; Set sector, count, command
.TransferLoop
       JSR WaitForData
       AND #&21
       BNE TransDone
       BIT &CD
       BVS TransTube
       BCC IORead
.IOWrite
       LDA (&80),Y
       STA &FC40
       BCS TransferByte
.IORead
       LDA &FC40
       STA (&80),Y
       BCC TransferByte
.TransTube
       JSR TubeDelay
       BCC TubeRead
.TubeWrite
       LDA TUBEIO
       STA &FC40
       BCS TransferByte
.TubeRead
       LDA &FC40
       STA TUBEIO
       BCC TransferByte
;
.L81AD			;; Aligned to L81AD
;IF L81AD<>&81AD
;       ERROR L81AD/CommandDone must be anchored at &81AD
;ENDIF
.CommandDone
       JSR GetResult    ;; Get IDE result
.CommandExit
       PHA
       JSR L803A        ;; Release Tube
       PLA
       LDX &B0          ;; Restore registers, set EQ flag
       LDY &B1
       AND #&7F
       RTS
.TransferByte
       INY              ;; Loop for 256 bytes
       BNE TransferLoop
       DEX
       BNE Twice        ;; Second pass to do real transfer
       INC &81
       LDA &FC47
       AND #&21
       BNE TransDone    ;; Error occured
       INC &C228
       BNE TubeAddr     ;; Increment Tube address
       INC &C229
       BNE TubeAddr
       INC &C22A
.TubeAddr
       INC &87          ;; Increment sector
       BNE TransCount
       INC &86
       BNE TransCount
       INC &85
.TransCount
       DEC &88          ;; Loop for all sectors
       BNE CommandLoop  ;; Done, check for errors
.TransDone
       PLA              ;; Restore pointer
       STA &B1
       PLA
       STA &B0
       INY
.CommandRestore         ;; Restore memory
       PLA
       STA &7F,Y
       INY
       CPY #10
       BNE CommandRestore
       BEQ CommandDone  ;; Jump to get result

.SetGeometry
       JSR WaitNotBusySelect
       LDA #64          ;; 64 sectors per track
       STA &FC42
       STA &FC43
       LDY #6           ;; Get drive number
       LDA (&B0),Y
       LSR A
       LSR A
       ORA #3
       JSR SetDriveA
       LDA #&91
       BNE SetCmd       ;; 4 heads per cylinder
ENDIF
IF HD_SCSI
	; Do a SCSI data transfer
	; -----------------------
       LDY #5           ;; Get command
       LDA (&B0),Y
       JSR L833E        ;; Send to SCSI data port
       INY
IF OPTIMISE<6
       LDA (&B0),Y	;; Get Drive
       ORA &C317-WS	;; OR with current drive
ELSE
       JSR GetDriveY
ENDIF
       STA &C333-WS
       JMP L814C        ;; Send rest of command block
;;
.L814A LDA (&B0),Y      ;; Get a command block byte
.L814C JSR L833E        ;; Send to SCSI data port
       JSR L8332        ;; Wait until SCSI busy
       BPL L8159        ;; If SCSI says enough command
       BVS L8159        ;; bytes sent, jump ahead
       INY              ;; Keep sending command block
       BNE L814A        ;; until SCSI says 'stop!'
.L8159 LDY #&05
       LDA (&B0),Y      ;; Get Command
       AND #&FD         ;; Lose bit 1
       EOR #&08         ;; Is Command &08 or &0A?
       BEQ L81DB        ;; Jump if not Read or Write
       JSR L8332        ;; Wait until SCSI busy
       CLC              ;; CC=Read
       BVC L816A        ;; Jump past with Read
       SEC              ;; CS=Write
.L816A LDY #&00         ;; Initialise Y to 0
       BIT &CD          ;; Accessing Tube?
       BVC L817C        ;; No, jump ahead to do the transfer
       LDX #&27
       LDY #&C2-WS/256	;; XY=>Tube address
       LDA #&00         ;; A=0
       PHP              ;; Save CC/CS state
       ROL A            ;; A=0/1 for Read/Write
       JSR L8213        ;; Claim the Tube
       PLP              ;; Restore CC/CS state
;;
;; Do a data transfer to/from SCSI device
;; --------------------------------------
.L817C JSR L8332        ;; Check SCSI status
       BMI L81AD        ;; Transfer finished, get and return result
       BIT &CD          ;; Check Tube/Direction flags
       BVS L819B        ;; Jump for Tube transfer
       BCS L818E        ;; Jump for I/O read
;;
;;                         I/O write
       LDA (&B2),Y      ;; Get byte from memory
       STA HDDBASE+0	;; Write to SCSI data port
IF USE6502
	BCC L8193
ELSE
	BRA L8193	;; Jump to update address
ENDIF
;;
.L818E LDA HDDBASE+0	;; Read byte from SCSI data port
       STA (&B2),Y      ;; Store byte in memory
.L8193 INY              ;; Point to next byte
       BNE L817C        ;; Loop for 256 bytes
       INC &B3          ;; Increment address high byte
       JMP L817C        ;; Loop for next 256 bytes
;;
.L819B BCS L81A5        ;; Jump for Tube read
       LDA TUBEIO	;; Get byte from Tube
       STA HDDBASE+0	;; Write byte to SCSI data port
IF USE6502
	BCC L817C
ELSE
	BRA L817C	;; Loop for next byte
ENDIF
;;
.L81A5 LDA HDDBASE+0	;; Get byte from SCSI data port
       STA TUBEIO	;; Write to Tube
IF USE6502
	BCS L817C
ELSE
	BRA L817C	;; Loop for next byte
ENDIF
;;
.L81AD JSR L803A        ;; Release Tube and restore screen
.L81B0 JSR L8332        ;; Wait for SCSI data ready
       LDA HDDBASE+0	;; Get result byte
       JSR L8332        ;; Wait for SCSI data ready
       TAY              ;; Save result
       JSR L806F        ;; Get SCSI status
       AND #&01
       BEQ L81B0        ;; Loop to try to get result again
       TYA              ;; Get result back
       LDX HDDBASE+0	;; Get second result byte
       BEQ L81CA        ;; OK, jump to return result
       JMP L82A5        ;; Return result=&7F
;;
.L81CA TAX              ;; Save result in X
       AND #&02         ;; Check b1
       BEQ L81D2        ;; If b1=0, return with &00
       JMP L825D        ;; Get status from SCSI and return it
;;
.L81D2 LDA #&00         ;; A=0 - OK
.L81D4 LDX &B0          ;; Restore XY pointer
       LDY &B1
       AND #&7F         ;; Lose bit 7, set EQ from result
       RTS              ;; Return with result in A

;; Not SCSI Read or Write
;; ----------------------
.L81DB LDY #&00
       BIT &CD
       BVS L821F
.L81E1 JSR L8332
       BMI L81AD	;; Jump to get result and return
       BVS L81F4
.L81E8 LDA (&B2),Y
       STA HDDBASE+0
       INY
       BNE L81E8
       INC &B3
IF USE6502
	BVC L81E1
ELSE
	BRA L81E1
ENDIF
;;
.L81F4 LDA HDDBASE+0
       STA (&B2),Y
       INY
       BNE L81F4
       INC &B3
IF USE6502
	BVS L81E1
ELSE
	BRA L81E1
ENDIF
;;
.L8200 INC &C228-WS
       BNE L820D
       INC &C229-WS
       BNE L820D
       INC &C22A-WS
.L820D LDX #&27
       LDY #&C2-WS/256
       RTS
ENDIF

IF HD_NONE
.L81AD JSR L803A        ;; Release Tube
       LDX &B0          ;; Restore registers, set EQ flag
       LDY &B1
.L9A6C LDA #&25		;; Bad drive (drive not present)
       RTS
ENDIF

; Start a Tube transfer
; ---------------------
.L8212 SEI
.L8213 JSR &0406
       LDY #&00
.TubeDelay
       JSR L821B	; Delay
.L821B JSR L821E
.L821E RTS

IF HD_IDE
.TubeAction
       LDA #0           ; Set Tube action
       ROL A		; A=0/1 for Read/Write
       EOR #1		; A=1/0 for Read/Write
       BCC L8213	; Start Tube transfer
.SetSector
       PHP
       JSR WaitNotBusy  ;; Save CC/CS Read/Write
       LDY #8
       LDA (&B0),Y      ;; Y=8
       JSR SetSecLow    ;; Set sector b0-b5, count=1
       DEY        
       LDA (&B0),Y      ;; Y=7
       STA &FC44        ;; Set sector b8-b15
       DEY            
       LDA (&B0),Y      ;; Y=6
       JSR SetCylinder  ;; Set sector b16-b21
       INY
       INY	
       EOR (&B0),Y	;; Y=8
       AND #2
       EOR (&B0),Y
       JSR SetDrive     ;; Merge Drive and Head
       LDY #5
       LDA (&B0),Y      ;; Get SCSI command &08 or &0A
.SetCommand
;; TODO Implement MODE_SENSE somehow
       ASL A		;; Convert &08/&0A to &20/&30
       ASL A
       ASL A
       EOR #&60         ;; Set IDE command &20 or &30         
       LDY #0
       PLP              ;; Get CC/CS Read/Write back
.SetCmd
       STA &FC47
       RTS
.SetDrive
       ROL A            ;; Move into position
       ROL A
       ROL A
.SetDriveA
       BIT &8002
       BPL SetDriveB
       AND #&03         ;; All on device 0
.SetDriveB
       AND #&13 
       STA &FC46        ;; Set device + sector b6-b7
       RTS
.SetCylinder
       PHA       
       BIT &8002
       BMI SetCyl2      ;; All on device 0
       AND #&3F         ;; Split between device 0 and 1
.SetCyl2
       STA &FC45        ;; Set sector b16-b21
       PLA              ;; Get Drive 0-1/2-3 into b1
       ROL A
       ROL A
       ROL A
       ROL A
       RTS
.SetSecLow
       AND #63
       CLC              ;; Set sector b0-b5
       ADC #1
       STA &FC43
       LDA #1           ;; One sector
       STA &FC42
       RTS
.SetRandom
       JSR SetDrive     ;; Set device and command
       PLA
       PHP
       BNE SetCommand
       EQUB 0,0,0,0
       EQUD 0,0,0,0,0,0
ENDIF
IF HD_SCSI
.L821F LDX #&27
       LDY #&C2-WS/256
.L8223 JSR L8332
       BPL L822B
       JMP L81AD	;; Jump to get result and return
;;
.L822B BVS L8245
       PHP
       LDA #&06
       JSR L8212
.L8233 NOP              ;; 3xNOP delay for Tube I/O
       NOP
       NOP
       LDA TUBEIO       ;; Read from Tube
       STA HDDBASE+0	;; Write to SCSI data
       INY
       BNE L8233
       JSR L8200
       PLP
IF USE6502
	BVC L8223
ELSE
	BRA L8223
ENDIF
;;
.L8245 PHP
       LDA #&07
       JSR L8212
.L824B NOP              ;; 3xNOP delay for Tube I/O
       NOP
       NOP
       LDA HDDBASE+0	;; Read SCSI data
       STA TUBEIO	;; Write to Tube
       INY
       BNE L824B
       JSR L8200
       PLP
IF USE6502
	BVS L8223
ELSE
	BRA L8223
ENDIF
;;
;; Read result from SCSI and return it as a result
;; -----------------------------------------------
.L825D 
       JSR L807E        ;; Set SCSI to command mode, returns Y=0
       LDA #&03
       TAX
       TAY
       JSR L833E        ;; Send &03 to SCSI
       LDA &C333-WS
       AND #&E0
       JSR L833E        ;; Send drive to SCSI
.L826F JSR L833E        ;; Send &00 to SCSI
       DEY
       BPL L826F        ;; Send 4 zeros: sends &03 dd &00 &00 &00 &00
.L8275 JSR L8332        ;; Wait for SCSI
       LDA HDDBASE+0	;; Get byte from SCSI
       STA &C2D0-WS,X	;; Store in error block
       DEX
       BPL L8275        ;; Loop to fetch four bytes, err, sec.hi, sec.mid, sec.lo
       LDA &C333-WS
       AND #&E0
       ORA &C2D2-WS	;; ORA drive number with current drive
       STA &C2D2-WS
       JSR L8332        ;; Wait for SCSI
       LDX &C2D3-WS	;; Get returned error number
       LDA HDDBASE+0	;; Get a byte from SCSI
       JSR L8332        ;; Wait for SCSI
       LDY HDDBASE+0	;; Get another byte from SCSI
       BNE L82A5        ;; Second byte is non-zero, jump to return &7F
       AND #&02         ;; Test bit 1 of first byte
       BNE L82A5        ;; If set, jump to return &7F
       TXA
       JMP L81D4        ;; Return returned SCSI result
.L82A5 LDA #&FF         ;; Result=&FF
       JMP L81D4        ;; Jump to return result
ENDIF

IF HD_MMC
; Include MMC low-level driver and User Port driver
; -------------------------------------------------
	include "MMC.asm"
	include "MMC_UserPort.asm"
ENDIF


;; Do disk access from control block in workspace
;; ==============================================
.L82AA LDX #&15         ;; Point to control block at &C215
       LDY #&C2-WS/256
.L82AE JSR L80A2        ;; Do a disk operation
       BNE L82BD	;; Jump ahead with error
       RTS		;; Exit if OK

.L82B4 LDA &C22F-WS
       STA &C317-WS
       JMP L8BE2        ;; Not Found error

; Translate some disk results into their own error message
; ========================================================
; Return results are &00 for ok, &00+xx for HDD, &40+xx for FDD
; &00    - Ok
; &00+xx - hard drive error
; &40+xx - floppy error
;       &40 Write protected (FDC status &40)
; &01       No Master Boot Record (disk not formatted)
; &02       Drive door open/seek error
; &03       Write fault
; &04       Drive not ready
; &05       Malformed command
; &06       Track 0 not found
;       &48 CRC error (FDC status &08)
; &10 / &50 Sector not found (FDC status &10)
; &11       Data CRC error
; &12       Data block not found
; &19       Bad track found
; &1C       No ADFS partitions (bad disk format)
; &20 / &60 Bad controller command
; &21 / &61 Bad disc address (beyond end of disk)
; &22 / &62 unused
; &23 / &63 Volume error
; &24 / &64 Bad arguments to controller
; &25 / &65 Bad drive number
; &26 / &66
; &27 / &67 Unsupported controller command
; &28       Media changed
; &2F / &6F Abort (Escape)
;       &7F Unknown result
; See the BeebWiki for full info
;
IF OPTIMISE<3
.L82BD CMP #&25         ;; Hard drive error &25 (Bad drive)?
       BEQ L82B4        ;; Jump to give 'Not found' error
       CMP #&65         ;; Floppy error &25 (Bad drive)?
       BEQ L82B4        ;; Jump to give 'Not found' error
       CMP #&6F         ;; Floppy error &2F (Abort)?
       BNE L82DC        ;; If no, report a disk error
;;
.L82C9 JSR L849A	;; Invalidate FSM and DIR in memory
.L82CC
IF TARGETOS>2
	LDA #&7E
	JSR OSBYTE	;; Acknowledge Escape state
ENDIF
       JSR L836B        ;; Reload FSM and DIR, generate an error
       EQUB &11         ;; ERR=17
       EQUS "Escape"    ;; REPORT="Escape"
       EQUB &00
;;
.L82DC CMP #&04         ;; Hard drive error &04 (Not ready)?
       BNE L82F4        ;; No, try other errors
       JSR L836B        ;; Generate an error "Drive not ready"
       EQUB &CD         ;; ERR=205
       EQUS "Drive not ready"
       EQUB &00
;;
.L82F4 CMP #&40         ;; Floppy drive error &10 (WRPROT)?
       BEQ L830B        ;; Jump to report "Disk protected"
                        ;; All other results, give generic
                        ;; error message
       JSR L89D8	;; Load FSM and root directory
       TAX
       JSR L8374	;; Generate error with number in X
       EQUB &C7         ;; ERR=199
       EQUS "Disc error"
       EQUB &00
;;
.L830B JSR L834E        ;; Do something, then generate an error
       EQUB &C9         ;; ERR=201
       EQUS "Disc protected"
       EQUB &00
ELSE
.L82BD	PHA		; Save disk error number for later
	AND #&3F	; Drop HDD/FDD flag from bit 6
	BEQ L830B	; &40->&00-> Disc write protected
; If there is space, add things like MMC card not formatted, No ADFS partition, etc.
	CMP #&25	; Bad drive
	BEQ L82B4	; Jump to give 'Not found' error
	CMP #&2F
	BEQ L82C9	; Abort -> Escape
			; All other results, give generic error message
	JSR L89D8	; Load FSM and root directory
IF USE6502
	PLA
	TAX
ELSE
	PLX		; Get disk error number back
ENDIF
	JSR L8374	; Generate error with number in X
	EQUB &C7	; ERR=199
	EQUS "Disc error"
	EQUB &00
.L82C9	JSR L849A	; Invalidate FSM and DIR in memory
.L82CC	LDA #&7E
	JSR &FFF4	; Acknowledge Escape state
	JSR L836B	; Reload FSM and DIR, generate an error
	EQUB &11	; ERR=17
	EQUS "Escape"
	EQUB &00
.L830B	JSR L834E	; Do something, then generate an error
	EQUB &C9	; ERR=201
	EQUS "Disc protected"
	EQUB &00
ENDIF
;
IF HD_IDE
.L831E
.TubeStore
       JSR TSDelay      ;; JSR/RTS delay
       STA TUBEIO       ;; Send to Tube
.TSDelay
       RTS
       EQUB 0,0,0
ENDIF
IF HD_SCSI
.L831E JSR L8324	;; Wait until not busy, then write command to command register
       BNE L82BD        ;; If not Ok, generate disk error
       RTS
.L8324 JSR L833E	;; This code cannot be inlined or JMPed as
       RTS              ;;  L833E changes stack
ENDIF


;; Wait until any ensuring completed
;; =================================
.L8328
IF HD_MMC OR HD_IDE
       LDA &CD		; Get ADFS status byte
       AND #&FE		; Drop 'ensuring' bit
       STA &CD		; Update ADFS status byte
ENDIF
IF HD_SCSI
       LDA #&01         ;; Prepare to look at bit 0
       PHP              ;; Save IRQ disable
       CLI              ;; Enable IRQs for a moment
       PLP              ;; Restore IRQ disable
       BIT &CD          ;; Check 'Files ensuring'
       BNE L8328        ;; Loop back if set
ENDIF
       RTS
IF HD_IDE
       EQUB 0,0,0
ENDIF

;; Wait until hard drive ready to respond
;; --------------------------------------
.L8332
IF HD_MMC
ENDIF
IF HD_IDE
.WaitNotBusySelect
        NOP             ;; TODO: Try both 1MHz buses
        NOP
        NOP
.WaitNotBusy
        PHP      
.L8333  JSR L806F       ;; Get IDE status
        AND #&C0        ;; Wait for IDE not busy and ready
        CMP #&40
        BNE L8333
        PLP
        RTS
        EQUB 0,0,0,0,0,0,0,0
ENDIF
IF HD_SCSI
       PHA              ;; Save A
.L8333 JSR L806F        ;; Get SCSI status
       AND #&20         ;; Check REQUEST
       BEQ L8333        ;; Loop until REQUEST set
       PLA              ;; Restore A
       BIT &CC          ;; Set flags from SCSI status
       RTS

.L833E JSR L8332        ;; Wait until SCSI ready
       BVS L8349        ;; SCSI not responding, drop return and return result=UNKNOWN
       STA HDDBASE+0
       LDA #&00		;; Return Ok
       RTS
.L8349 PLA              ;; Drop return address
       PLA
       JMP L81AD        ;; Jump to get result and return
ELSE
       EQUB 0,0,0,0,0
ENDIF

; Generate an error
; =================
; Fairly complicated routine that checks various bits of context to create an
; explanatory error message.
; 'Error message'
; +' XX at :D/SSSSSS' if passed non-zero in X
; +' on channel NNN' if a channel is being used
; Allows up to 'Error message XX at :D/SSSSSS on channel NNN'
;

; Do something, then reload FSM+DIR and generate an error
; -------------------------------------------------------
.L834E LDX &C22F-WS
       INX
       BNE L836B
       LDX &C22E-WS
       INX
       BNE L8365
       LDY #&02
.L835C LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L835C
.L8365 LDA &C317-WS
       STA &C22F-WS

; Reload FSM+DIR and generate an error
; ------------------------------------
.L836B	JSR L89D8	; Reload FSM and DIR if needed
IF NOT(TRIM_REDUNDANT)
IF USE6502
	LDA &CD
	AND #&EF
	STA &CD		; Clear 'FSM inconsistant' flag
ELSE
	LDA #&10	; Clear 'FSM inconsistant' flag
	TRB &CD		; This gets done anyway in a bit
ENDIF
ENDIF

; Generate an error with no suffix
; --------------------------------
.L8372 LDX #&00		; X=&00 for no error suffix

; Generate an error with suffix number if X<>0
; --------------------------------------------
.L8374 PLA		; Pop return address
       STA &B2
       PLA
       STA &B3
IF USE6502
	LDA &CD
	AND #&EF
	STA &CD		; Clear 'FSM inconsistant' flag
ELSE
	LDA #&10	; Clear 'FSM inconsistant' flag
	TRB &CD		; This gets done anyway in a bit
ENDIF
       LDY #&00
.L8380 INY
       LDA (&B2),Y	; Copy error to error block at &100
       STA &0100,Y
       BNE L8380
       TXA
       BEQ L83DA	; No suffix needed
       LDA #&20
       STA &0100,Y	; Add a space
       TXA
IF OPTIMISE<3
; This initially looks like a bug, if X=&30-&39 it inserts in decimal as though
; it's a channel number, but then continues to append disk error information.
; This is done for 'Data lost, channel NNN at :D/SSSSSS' which could even
; become 'Data lost, channel NNN at :D/SSSSSS on channel NNN'. Would be better
; to generate the 'Data lost' error as a channel error.
	CMP #&30
	BCS L839B	; &30+, jump to check if channel number
.L8395	JSR L8451	; Insert disk error as hex number
	JMP L83A2
.L839B	CMP #&3A
	BCS L8395	; &3A+, not a channel number, jump back
	JSR L846D	; Insert number in decimal
ELSE
	JSR L8451	; Insert disk error as hex number
ENDIF
.L83A2 LDX #&04
.L83A4 INY
       LDA L8440,X	; Insert ' at :'
       STA &0100,Y
       DEX
       BPL L83A4
       LDA &C2D2-WS	; Get drive last used
       ASL A
       ROL A
       ROL A
       ROL A
       JSR L8462	; Convert to digit (ORA #&48 would do here)
       INY
       STA &0100,Y	; Insert into error block
       LDA #&2F
       INY
       STA &0100,Y	; Insert '/'
       LDA &C2D2-WS	; Get sector last used
       AND #&1F		; Remove drive bits
       LDX #&02
       BNE L83CE
.L83CB LDA &C2D0-WS,X	; Get sector
.L83CE JSR L8451	; Store in error block in hex
       DEX
       BPL L83CB	; Loop for 2+3 bytes
       INY
       LDA #&00
       STA &0100,Y	; Store terminating &00
.L83DA LDA &C2D5-WS	; Get channel being used
       BEQ L840F	; Random access not being used, generate the error
       LDX #&0B
       DEY		; Step back to overwrite terminator
.L83E2 LDA L8445,X	; Insert ' on channel '
       INY
       STA &0100,Y
       DEX
       BPL L83E2
       LDA &C2D5-WS	; Get channel
       JSR L846D	; Insert channel number in decimal
IF USE6502
	TYA
	PHA		; Save offset into error block
ELSE
	PHY		; Save offset into error block
ENDIF
       LDA #&C6
IF TARGETOS=0
       STA &C2D8-WS
ELSE
       STA &C2D9-WS
ENDIF
       JSR L84C4	; OSBYTE &C6, read Exec and Spool handles
       CPX &C2D5-WS	; Error while using Exec channel?
       PHP
       LDX #<L84BD	; Point to '*Exec'
       PLP
       BEQ L840B	; Yes, jump to close Exec file
       CPY &C2D5-WS	; Error while using Spool channel?
       BNE L840E	; No, jump to finish error
       LDX #<L84C0	; Point to '*Spool'
.L840B JSR L84D3	; Close Exec or Spool file
.L840E
IF USE6502
	PLA
	TAY		; Get offset into error block back
ELSE
	PLY		; Get offset into error block back
ENDIF
.L840F LDA &C2CE-WS	; Get workspace checksum
       BNE L8417	; Not &00, finish the error
       JSR LA7D4	; Recalculate and update workspace checksum
.L8417 LDA #&00
       STA &0100	; Insert BRK
       STA &0101,Y	; Insert error terminator
       JSR L803A	; Release Tube, restore screen memory
       LDA &0101	; Get error number
       CMP #&C7		; Is it 'Disc error'?
       BNE L843D	; No, execute the error
IF TARGETOS>2
       DEC A
       JSR L84C4	; OSBYTE &C6, read Exec and Spool handles
       PHY		; Save Spool handle
       TXA		; Get Exec handle in A
       LDX #<L84BD	; Point to '*Exec'
       JSR L84CB	; Close if *EXEC handle
       PLA		; Get Spool handle back
       LDX #<L84C0	; Point to '*Spool'
       JSR L84CB	; Close if *SPOOL handle
ELSE
       LDX #<L84C0	; Point to '*Spool'
       JSR L84CB	; Close *SPOOL handle
       LDX #<L84BD	; Point to '*Exec'
       JSR L84CB	; Close *EXEC handle
ENDIF
       JSR L849A
.L843D JMP &0100

.L8440 EQUS ": ta "
.L8445 EQUS " lennahc no "

; Insert hex number into error block
; ----------------------------------
.L8451 PHA
       LSR A
       LSR A
       LSR A
       LSR A
       JSR L845A
       PLA
.L845A JSR L8462
       INY
       STA &0100,Y
       RTS
;;
.L8462 AND #&0F
       ORA #&30
       CMP #&3A
       BCC L846C
       ADC #&06
.L846C RTS

; Insert decimal number into error block
; --------------------------------------
.L846D BIT L8483	; Set V
       LDX #&64
       JSR L847D
       LDX #&0A
       JSR L847D
       CLV
       LDX #&01
.L847D PHP
       STX &B3
       LDX #&2F
       SEC
.L8483 INX
       SBC &B3
       BCS L8483
       ADC &B3
       PLP
       PHA
       TXA
       BVC L8494
       CMP #&30
       BEQ L8498
       CLV
.L8494 INY
       STA &0100,Y
.L8498 PLA
       RTS
;;
.L849A LDX #&0C
       LDA #&FF
.L849E STA &C22B-WS,X
       STA &C313-WS,X
       DEX
       BNE L849E
       JSR LA189
       JSR LA189
       LDY #&00
       TYA
.L84B0 STA &C100-WS,Y
       STA &C000-WS,Y
       STA &C400-WS,Y
       INY
       BNE L84B0
.L84BC RTS
;;
.L84BD EQUS "E."        ;; Abbreviation of 'Exec'
       EQUB &0D
;;
.L84C0 EQUS "SP."       ;; Abbreviation of 'Spool'
       EQUB &0D
IF (L84BD AND &FF00) <> (L84C0 AND &FF00)
	ERROR "Exec/Spool table run over page boundary"
ENDIF

; OSBYTE READ
; -----------
.L84C4 LDY #&FF
.L84C6 LDX #&00
       JMP OSBYTE	;; Osbyte A,&00,&FF

; Close Spool or Exec if ADFS channel
; -----------------------------------
.L84CB
IF TARGETOS>2
	CMP #&30	;; Check against lowest ADFS handle
	BCC L84BC	;; Exit if not ADFS
	CMP #&3A	;; Check against highest ADFS handle
	BCS L84BC	;; Exit if not ADFS
ENDIF
.L84D3 LDY #>L84BD      ;; Point to *Spool or *Exec
       JMP &FFF7        ;; Jump to close via MOS
;;
.L84D8 EQUS &0D, "SEY"
.L84DC EQUS &00, "Hugo"
;;
.L84E1 LDA &C237-WS
       ORA &C238-WS
       ORA &C239-WS
       BNE L84ED
       RTS

.L84ED LDX #&00
.L84EF CPX &C1FE-WS
       BCS L8526
       INX
       INX
       INX
       STX &B2
       LDY #&02
.L84FB DEX
       LDA &C000-WS,X
       CMP &C234-WS,Y
       BCS L8508
       LDX &B2
IF USE6502
	BNE L84EF
ELSE
	BRA L84EF
ENDIF
;;
.L8508 BNE L850D
       DEY
       BPL L84FB
.L850D LDX &B2
       DEX
       DEX
       DEX
       STX &B2
       CLC
       PHP
       LDY #&00
.L8518 PLP
       LDA &C234-WS,Y
       ADC &C237-WS,Y
       PHP
       CMP &C000-WS,X
       BEQ L8529
       PLP
.L8526 JMP L85B3

.L8529 INX
       INY
       CPY #&03
       BNE L8518
       PLP
       LDX &B2
       BEQ L8596
       CLC
       PHP
       LDY #&00
.L8538 PLP
       LDA &BFFD-WS,X
       ADC &C0FD-WS,X
       PHP
       CMP &C234-WS,Y
       BEQ L854A
       LDX &B2
IF TARGETOS=0
       PLP
ELSE
       PLA
ENDIF
IF USE6502
	JMP L8596
ELSE
	BRA L8596
ENDIF
;;
.L854A INX
       INY
       CPY #&03
       BNE L8538
       PLP
       LDX &B2
       LDY #&00
       CLC
       PHP
.L8557 PLP
       LDA &C0FD-WS,X
       ADC &C237-WS,Y
       STA &C0FD-WS,X
       PHP
       INX
       INY
       CPY #&03
       BNE L8557
       PLP
       LDY #&02
       LDX &B2
       CLC
.L856E LDA &C0FD-WS,X
       ADC &C100-WS,X
       STA &C0FD-WS,X
       INX
       DEY
       BPL L856E
.L857B CPX &C1FE-WS
       BCS L858F
       LDA &C100-WS,X
       STA &C0FD-WS,X
       LDA &C000-WS,X
       STA &BFFD-WS,X
       INX
       BNE L857B
.L858F DEX
       DEX
       DEX
       STX &C1FE-WS
       RTS
;;
.L8596 
       LDY #&00
       CLC
       PHP
.L859A LDA &C234-WS,Y
       STA &C000-WS,X
       PLP
       LDA &C100-WS,X
       ADC &C237-WS,Y
       STA &C100-WS,X
       PHP
       INY
       INX
       CPY #&03
       BNE L859A
       PLP
       RTS
;;
.L85B3 LDX &B2
       BEQ L85EB
       CLC
       PHP
       LDY #&00
.L85BB PLP
       LDA &BFFD-WS,X
       ADC &C0FD-WS,X
       PHP
       CMP &C234-WS,Y
       BEQ L85CB
       PLP
IF USE6502
	JMP L85EB
ELSE
	BRA L85EB
ENDIF
;;
.L85CB INX
       INY
       CPY #&03
       BNE L85BB
       PLP
       LDY #&00
       LDX &B2
       CLC
       PHP
.L85D8 PLP
       LDA &C0FD-WS,X
       ADC &C237-WS,Y
       STA &C0FD-WS,X
       PHP
       INX
       INY
       CPY #&03
       BNE L85D8
       PLP
       RTS
;;
.L85EB LDA &C1FE-WS	; Pointer to end of FSM
       CMP #&F6
       BCC L85FF
       JSR L834E
       EQUB &99         ;; ERR=153
       EQUS "Map full"
       EQUB &00
;;
.L85FF LDX &C1FE-WS
.L8602 CPX &B2
       BEQ L8615
       DEX
       LDA &C000-WS,X
       STA &C003-WS,X
       LDA &C100-WS,X
       STA &C103-WS,X
IF USE6502
	JMP L8602
ELSE
	BRA L8602
ENDIF
;;
.L8615 LDY #&00
.L8617 LDA &C234-WS,Y
       STA &C000-WS,X
       LDA &C237-WS,Y
       STA &C100-WS,X
       INX
       INY
       CPY #&03
       BNE L8617
       LDA &C1FE-WS	; Point to end of FSM
       ADC #&02		; Add 3 (2+Cy) to point to next entry
       STA &C1FE-WS	; Update pointer to end of FSM
.L8631 RTS
;;
.L8632 LDX #&00
       STX &C25D-WS
       STX &C25E-WS
       STX &C25F-WS
.L863D CPX &C1FE-WS
       BEQ L8631
       LDY #&00
       CLC
       PHP
.L8646 PLP
       LDA &C100-WS,X
       ADC &C25D-WS,Y
       STA &C25D-WS,Y
       PHP
       INY
       INX
       CPY #&03
       BNE L8646
       PLP
IF USE65C12
       BRA L863D
ELSE
       JMP L863D
ENDIF
;;
.L865B LDX #&FF
       STX &B3
       INX
.L8660 CPX &C1FE-WS
       BCC L86E1
       LDX &B3
       CPX #&FF
       BNE L86A5
       JSR L8632
       LDY #&00
       LDX #&02
       SEC
.L8673 LDA &C25D-WS,Y
       SBC &C23D-WS,Y
       INY
       DEX
       BPL L8673
       BCS L868D
.L867F JSR L834E        ;; Generate error
       EQUB &C6         ;; ERR=198
       EQUS "Disc full"
       EQUB &00
;;
.L868D JSR L834E        ;; Generate error
       EQUB &98         ;; ERR=152

IF PRESERVE_CONTEXT AND HD_SCSI
       EQUS "Needs COMPACT"
       EQUB &00
.ReadBreak
       JSR L9A88
       AND #&01
       RTS
ELSE
       EQUS "Compaction required"
       EQUB &00
ENDIF
;;
.L86A5 LDY #&02
.L86A7 DEX
       LDA &C000-WS,X
       STA &C23A-WS,Y
       DEY
       BPL L86A7
       INY
       LDX &B3
       CLC
       PHP
.L86B6 PLP
       LDA &BFFD-WS,X
       ADC &C23D-WS,Y
       STA &BFFD-WS,X
       PHP
       INX
       INY
       CPY #&03
       BNE L86B6
       PLP
       LDY #&00
       LDX &B3
       SEC
       PHP
.L86CE PLP
       LDA &C0FD-WS,X
       SBC &C23D-WS,Y
       STA &C0FD-WS,X
       PHP
       INX
       INY
       CPY #&03
       BNE L86CE
       PLP
       RTS
;;
.L86E1 LDY #&02
       INX
       INX
       INX
       STX &B2
.L86E8 DEX
       LDA &C100-WS,X
       CMP &C23D-WS,Y
       BCC L872C
       BNE L8723
       DEY
       BPL L86E8
       LDX &B2
       LDY #&02
.L86FA DEX
       LDA &C000-WS,X
       STA &C23A-WS,Y
       DEY
       BPL L86FA
       LDX &B2
.L8706 CPX &C1FE-WS
       BCS L871A
       LDA &C000-WS,X
       STA &BFFD-WS,X
       LDA &C100-WS,X
       STA &C0FD-WS,X
       INX
       BNE L8706
.L871A LDA &C1FE-WS
       SBC #&03
       STA &C1FE-WS
       RTS
;;
.L8723 LDX &B3
       INX
       BNE L872C
       LDA &B2
       STA &B3
.L872C LDX &B2
       JMP L8660
;;
.L8731 INC &B4
       BNE L8737
       INC &B5
.L8737 RTS

;;
.L8738 JSR LA50D
       JSR L8D79
       LDY #&00
       STY &C2C0-WS
.L8743 LDA (&B4),Y
       AND #&7F
       CMP #&2E       ;; dot
       BEQ L8753
       CMP #&22       ;; quote
       BEQ L8753
       CMP #&20       ;; space
       BCS L8755
.L8753 LDX #&00
.L8755 RTS
;;
.L8756 LDY #&0A
.L8758 JSR L8743
       BEQ L876D
       DEY
       BPL L8758
;;
.L8760 JSR L836B
       EQUB &CC         ;; ERR=204
       EQUS "Bad name"
       EQUB &00
;;
.L876D LDY #&09
.L876F LDA (&B6),Y
       AND #&7F
       STA &C262-WS,Y
       DEY
       BPL L876F
       INY
       LDX #&00
.L877C CPX #&0A
       BCS L87C1
       LDA &C262-WS,X
       CMP #&21
       BCC L87C1
       ORA #&20
       STA &C22B-WS
       CPY #&0A
       BCS L87AB
       JSR L8743
       BEQ L87B0
       CMP #&2A
       BEQ L87D1
       CMP #&23
       BEQ L87A6
       ORA #&20
       CMP &C22B-WS
       BCC L87B0
       BNE L87AA
.L87A6 INX
       INY
       BNE L877C
.L87AA RTS
;;
.L87AB JSR L8743
       BNE L8760
.L87B0 JSR L8743
       CMP #&23
       BEQ L87CE
       CMP #&2A
       BEQ L87CE
       DEY
       BPL L87B0
       CMP #&FF
       RTS
;;
.L87C1 CPY #&0A
       BEQ L87AA
       JSR L8743
       BEQ L87AA
       CMP #&2A
       BEQ L87D1
.L87CE CMP #&00
       RTS
;;
.L87D1 INY
.L87D2 LDA &C262-WS,X
       AND #&7F
       CMP #&21
       BCC L87F4
       CPX #&0A
       BCS L87F4
IF USE6502
	TXA
	PHA
	TYA
	PHA
ELSE
	PHX
	PHY
ENDIF
       JSR L877C
       BEQ L87EE
IF USE6502
	PLA
	TAY
	PLA
	TAX
ELSE
	PLY
	PLX
ENDIF
       INX
       BNE L87D2
.L87EB CPX #&00
       RTS
;;
.L87EE PLA
       PLA
.L87F0 LDA #&00
       SEC
       RTS
;;
.L87F4 CPY #&0A
       BCS L87F0
       LDA (&B4),Y
       CMP #&21
       BCC L87F0
       CMP #&2E
       BEQ L87F0
       CMP #&22
       BEQ L87F0
       CMP #&2A
       BEQ L87D1
       BNE L87EB

.L880C JSR LA50D
       JSR L93CC
       JSR LA714
.L8815
IF USE65C12
	LDA (&B6)	; Get first byte of directory entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Get first byte of directory entry
ENDIF
       BEQ L882E	; End of directory
       JSR L8756	; Check entry is valid
       BEQ L8830
       BCC L8830
IF OPTIMISE<2
	LDA &B6		; Step to next entry
	ADC #&19	; &B6/7=&B6/7+26 (25+Cy)
	STA &B6
	BCC L8815
	INC &B7
	BNE L8815
ELSE
	JSR NextEntry
IF USE65C12
	BRA L8815
ELSE
	JMP L8815
ENDIF
ENDIF
.L882E CMP #&0F
.L8830 RTS

; Control block to load FSM
; -------------------------
.L8831 EQUB &01		; Result=&01, Disk not formatted
       EQUB &00		; Load to &FFFFC000
       EQUB &C0-WS/256
       EQUB &FF
       EQUB &FF
       EQUB &08		; Action=Read
       EQUB &00		; Sector=&000000
       EQUB &00
       EQUB &00
       EQUB &02		; Number=2
.L883B EQUB &00		; &00=use sector count

; Control block to load '$'
; -------------------------
.L883C EQUB &01		; Result=&01, Disk not formatted
       EQUB &00		; Load to &FFFFC400
       EQUB &C4-WS/256
       EQUB &FF
       EQUB &FF
       EQUB &08		; Action=Read
       EQUB &00		; Sector=&000002
       EQUB &00
       EQUB &02
       EQUB &05		; Number=5
       EQUB &00		; &00=use sector count
;;
;; Check drive character
.L8847 CMP #&30
       BCC L886D        ;; <'0' - error
       CMP #&38
       BCC L885A        ;; '0'-'7' - Ok
       ORA #&20         ;; For to lower case
       CMP #&61         ;; <'A' - error
       BCC L886D
       CMP #&69
       BCS L886D        ;; >'H' - error
IF USE6502
	SBC #&00	;; Convert 'A'-'H' to '0' to '7'
ELSE
	DEC A		;; Convert 'A'-'H' to '0' to '7'
ENDIF
.L885A PHA
IF FLOPPY
       LDA &CD
       AND #&20		;; Hard drive present?
       BNE L8865
       PLA              ;; No hard drive, reduce drive
       AND #&03         ;; number to 0-3
       PHA
ENDIF
.L8865 PLA
       AND #&07         ;; Drop top bits to get 0-7 (or 0-3)
       LSR A            ;; Move to top three bits
       ROR A
       ROR A
       ROR A
       RTS
;;
.L886D JMP L8760

;;
.L8870 JSR L8738
       BEQ L886D
.L8875 JSR L8738
       BEQ L8899
       CMP #&3A
       BNE L88EF
       JSR L8731
       LDX &C22F-WS
       INX
       BNE L888D
       LDA &C317-WS
       STA &C22F-WS
.L888D JSR L8743
       JSR L8847
       STA &C317-WS
.L8896 JSR L8731
.L8899 LDX &C317-WS	;; Get current drive
       INX              ;; If &FF, no directory loaded
       BNE L88AD
IF TARGETOS>2
IF FLOPPY
       LDA &CD          ;; Get ADFS status byte
       AND #&20		;; Hard drive present?
       BEQ L88AA        ;; Jump if no hard drive
ENDIF
       LDA &C2D8-WS	;; Get CMOS byte RAM copy
       AND #&80         ;; Get hard drive flag
.L88AA STA &C317-WS	;; Store in current drive
.L88AD
ELSE
	STX &C317-WS
.L88AD
ENDIF
IF USE6502
	LDA &CD
	ORA #&10
	STA &CD		;; Set 'FSM inconsistant' flag
ELSE
	LDA #&10
	TSB &CD		;; Set 'FSM inconsistant' flag
ENDIF
IF OPTIMISE<5
	LDX #<L8831	; Point to 'load FSM' control block
	LDY #>L8831
	JSR L82AE	; Load FSM
ELSE
	JSR LoadFSM
ENDIF
IF USE6502
	LDA &CD
	AND #&EF
	STA &CD		;; Clear 'FSM inconsistant' flag
ELSE
	LDA #&10
	TRB &CD		;; Clear 'FSM inconsistant' flag
ENDIF
       LDA &C22E-WS
       BPL L88CC
       LDY #&02
.L88C3 LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L88C3
.L88CC LDY #>L883C      ;; Point to 'load root' control block
       LDX #<L883C
       JSR L82AE        ;; Load '$'
       LDA #&02
       STA &C314-WS	;; Set CURR to &000002 - '$'
IF USE65C12
       STZ &C315-WS
       STZ &C316-WS
ELSE
       LDA #&00
       STA &C315-WS
       STA &C316-WS
ENDIF
       JSR LB4B9
       LDY #&00
       JSR L8743
       CMP #&2E
       BNE L8910
       JSR L8731
.L88EF LDY #&00
       JSR L8743	; Get character
       AND #&FD
       CMP #&24		; Is it '$' or '&'
       BEQ L8896	; Reference to ROOT or URD
       JSR LB546
.L88FD JSR L9456
       BNE L892A
       INY
       STY &C2A2-WS
       JSR L8743	; Get character
       CMP #&2E
       BNE L892F
       JMP L8997
;;
.L8910 LDA #&24
       STA &C262-WS
       LDA #&0D
       STA &C263-WS
       LDA #<L94D3
       STA &B6
       LDA #>L94D3
       STA &B7
       LDA #&02
       STA &C2C0-WS
       LDA #&00
       RTS
;;
.L892A JSR L880C
       BEQ L893F
.L892F RTS
;;
.L8930
IF TARGETOS<3
LDA &B4              :\ 8900 A5 B4       %4
PHA                  :\ 8902 48          H
LDA &B5              :\ 8903 A5 B5       %5
PHA                  :\ 8905 48          H
TYA                  :\ 8906 98          .
CLC                  :\ 8907 18          .
ADC &B4              :\ 8908 65 B4       e4
STA &B4              :\ 890A 85 B4       .4
LDA #&00             :\ 890C A9 00       ).
ADC &B5              :\ 890E 65 B5       e5
STA &B5              :\ 8910 85 B5       .5
JSR LA50D            :\ 8912 20 DB A4     [$ checks filename
LDA &B4              :\ 8915 A5 B4       %4
STA &C2D6-WS         :\ 8917 8D D6 10    .V.
LDA &B5              :\ 891A A5 B5       %5
STA &C2D7-WS         :\ 891C 8D D7 10    .W.
PLA                  :\ 891F 68          h
STA &B5              :\ 8920 85 B5       .5
PLA                  :\ 8922 68          h
STA &B4              :\ 8923 85 B4       .4
ENDIF
       LDX #&01
       LDY #&03
       LDA (&B6),Y	; Check 'D' bit
       BPL L8939	; Not a directory, return X=1
       INX		; Directory, return X=2
.L8939 STX &C2C0-WS
       LDA #&00
       RTS
;;
.L893F LDY #&00
.L8941 JSR L8743
       CMP #&21
       BCC L8930
       CMP #&22
       BEQ L8930
       CMP #&2E
       BEQ L8953
       INY
       BNE L8941
.L8953 STY &C2A2-WS
.L8956 LDY #&03
       LDA (&B6),Y	; Check 'D' bit
       BMI L897B	; Directory, jump to check bit 9
       JSR L8964	; Step to next entry
       BEQ L8956	; Valid entry, loop to check it
.L8961 LDA #&FF		; Can't find it, return &FF
       RTS

; Step to next directory entry
; ----------------------------
; Directory pointer at &B6/7=&B6/7+26
IF OPTIMISE>=2
.NextEntry
	LDA #&1A
.NextEntryA
	CLC
	ADC &B6
	STA &B6
	BCC NextEntryDone
	INC &B7
.NextEntryDone
IF USE65C12
	LDA (&B6)	; Check first byte of entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Check first byte of entry
ENDIF
	RTS
ENDIF

.L8964
IF OPTIMISE<2
	CLC		; Step to next directory entry
	LDA &B6		; &B6/7=&B6/7+26
	ADC #&1A
	STA &B6
	BCC L896F
	INC &B7
.L896F	LDY #&00
	LDA (&B6),Y	; Check first byte of entry
ELSE
	JSR NextEntry	; Step to next entry, return EQ if at end
ENDIF
	BEQ L8961	; &00 - end of directory
	JSR L8756	; Check directory entry is valid
	BNE L8964	; Step to next entry
	RTS

.L897B LDY #&09
       LDA (&B6),Y	; Check access bit 9
       BPL L8997	; Not set
       AND #&7F
       STA (&B6),Y	; Remove the bit
       JSR L8F91	; Write directory to disk
.L8988 JSR L836B
       EQUB &B0         ;; ERR=176
       EQUS "Bad rename"
       EQUB &00

.L8997 LDA &C2A2-WS
       SEC
       ADC &B4
       STA &B4
       BCC L89A3
       INC &B5
.L89A3 LDA &C22E-WS
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
       BNE L89B4
       LDY #&02
.L89AB LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L89AB
.L89B4
IF OPTIMISE<5
	LDX #&0A
.L89B6	LDA L883C,X	; Get byte from 'load $' control block
	STA &C215-WS,X	; Store into workspace control block
	DEX
	BPL L89B6
ELSE
	JSR RootSector
ENDIF
       LDX #&02
       LDY #&16		; Point to object's SECT entry
.L89C3 LDA (&B6),Y	; Copy object's SECT entry to workspace
       STA &C21B-WS,X	; Workspace control block is now a
       STA &C2FE-WS,Y	; 'load directory' control block
       INY
       DEX
       BPL L89C3
       JSR L82AA	; Do disk access, load the directory
       JMP L88FD	; Jump to parse next path component

IF OPTIMISE>=5
.RootSector
	LDX #&0A
.RootSecLp
	LDA L883C,X	; Get byte from 'load $' control block
	STA &C215,X	; Store into workspace control block
	DEX
	BPL RootSecLp
	RTS
ENDIF

.L89D5 LDA &C2C0-WS
.L89D8 PHA
       LDA &C22F-WS
       CMP #&FF
       BEQ L89EF
       STA &C317-WS
       LDA #&FF
       STA &C22F-WS
IF OPTIMISE<5
	LDX #<L8831	; Point to 'load FSM' control block
	LDY #>L8831
	JSR L82AE	; Load FSM
ELSE
	JSR LoadFSM
ENDIF
.L89EF LDA &C22E-WS
       CMP #&FF
       BEQ L8A22
IF OPTIMISE<5
	TAX
	LDY #&0A
.L89F9	LDA L883C,Y	; Copy parameter block to load '$'
	STA &C215-WS,Y	; Copy parameters to &C215
	DEY
	BPL L89F9
	STX &C316-WS	; Modify control block to be
	STX &C21B-WS	; 'load directory' control block
ELSE
	TAY
	JSR RootSector	; Copy parameters to &C215
	STY &C316	; Modify control block to be
	STY &C21B	; 'load directory' control block
ENDIF
       LDA &C22D-WS
       STA &C315-WS
       STA &C21C-WS
       LDA &C22C-WS
       STA &C314-WS
       STA &C21D-WS
       LDA #&FF
       STA &C22E-WS
       JSR L82AA        ; Do disk access, load the directory
.L8A22 LDA &CD
       STA &C320-WS
       JSR LA744        ;; Get WS address in &BA
       LDY #&FB
.L8A2C LDA &C300-WS,Y	;; Copy workspace to private
       STA (&BA),Y
       DEY
       BNE L8A2C
       LDA &C300-WS
       STA (&BA),Y
       JSR LA761        ;; Reset workspace checksum
       LDX &B8
       LDY &B9
       PLA
.L8A41 RTS


;; Workspace
;; =========
;; C000-FF Free Space Map sector 0
;; C100-FF Free Space Map sector 1
;; C200-FF Workspace
;; C300-FF Workspace
;; C400-FF Directory buffer
;; C500-FF Directory buffer
;; C600-FF Directory buffer
;; C700-FF Directory buffer
;; C800-FF Directory buffer
;; C900-FF Random access buffer 1 - also *CDIR buffer
;; CA00-FF Random access buffer 2
;; CB00-FF Random access buffer 3
;; CC00-FF Random access buffer 4
;; CD00-FF Random access buffer 5
;;
;; C200-14
;; C215-23 Disk access control block
;; C224-27
;; C228-2B
;; C22C-2F Current Selected Directory?
;; C230-33
;; C234-37 Current object sector
;; C238-3F
;; C240-51 Control block for commands translated to OSFILE calls
;; C262-6B Current object name
;;
;; C300-09 Current directory name
;; C30A-13 Current library name
;; C314-17 Current directory sector
;; C318-1B Library directory sector
;; C31C-1F Previous directory sector
;;  byte 0/1/2 = sector
;;  byte 3     = drive*32, &FF=unset
;;
;; C3AC-B3 open channel flags
;;
;; &CD ADFS status flag
;; --------------------
;; b7 Tube present
;; b6 Tube being used
;; b5 Hard Drive present
;; b4 FSM in memory inconsistant/being loaded
;; b3 (not documented, unsure)
;; b2 *OPT1 setting
;; b1 Bad Free Space Map
;; b0 Files being ensured


;; User Disk Access
;; ================
;; Do a disk access using SCSI API. Control block at &C215-&C224
;;
;;    Addr Ctrl
;;   &C215  Returned result
;;   &C216  Addr0
;;   &C217  Addr1
;;   &C218  Addr2
;;   &C219  Addr3
;;   &C21A  Command
;;   &C21B  Drive+Sector b16-b20
;;   &C21C  Sector b8-b15
;;   &C21D  Sector b0-b7
;;   &C21E  Sector Count
;;   &C21F  -
;;   &C220  Length0
;;   &C221  Length1
;;   &C222  Length2
;;   &C223  Length3
;;   &C224
;;
;; Do a disk access, and generate an error on failure
;; --------------------------------------------------
.L8A42 JSR L8A4A        ;; Do disk access
       BEQ L8A41        ;; No error, exit
       JMP L82BD        ;; Generate disk error

;; Do a disk access and return the result
;; --------------------------------------
.L8A4A LDA &C21A-WS	;; Get command
       CMP #&08         ;; Read?
       BEQ L8A68        ;; Jump forward with Read
       LDA &C220-WS	;; If Length0=0?
       BEQ L8A68        ;; Whole number of sectors
;;
;; Adjust the Length to be a whole number of sectors for writing
;;
       LDA #&0
       STA &C220-WS
       INC &C221-WS
       BNE L8A68
       INC &C222-WS
       BNE L8A68
       INC &C223-WS
;;
;; Length is now a whole number of sectors, a whole multiple of 256 bytes
;;
.L8A68 LDX #&15
       LDY #&C2-WS/256	;; XY=>control block
       LDA #&FF
       STA &C21E-WS	;; Set initial sector count to &FF
;;
;; Transfer batches of &FF00 bytes until less than 64K left
;; --------------------------------------------------------
.L8A71 LDA &C223-WS
       ORA &C222-WS	;; Get Length2+Length3
       BEQ L8ABC        ;; Jump if remaining length<64K
;;
       JSR L80A2        ;; Do a transfer
       BNE L8ACE        ;; Exit with any error
       LDA #&FF         ;; Update address
       CLC              ;; Addr=Addr+&0000FF00
       ADC &C217-WS	;; Addr1=Addr1+&FF
       STA &C217-WS
       BCC L8A91        ;; No overflow
       INC &C218-WS	;; Addr2=Addr2+1
       BNE L8A91        ;; No overflow
       INC &C219-WS	;; Addr3=Addr3+1
;;
.L8A91 LDA #&FF         ;; Update sector
       CLC
       ADC &C21D-WS	;; Sector=Sector+&FF
       STA &C21D-WS	;; Sector0=Sector0+&FF
       BCC L8AA4        ;; No overflow
       INC &C21C-WS	;; Sector1=Sector1+1
       BNE L8AA4        ;; No overflow
       INC &C21B-WS	;; Sector2=Sector2+1
;;
.L8AA4 LDA &C221-WS	;; Update length
       SEC
       SBC #&FF         ;; Length=Length-&0000FF00
       STA &C221-WS	;; Length1=Length1-&FF
       BCS L8A71        ;; No overflow
       LDA &C222-WS	;; Get Length2
       BNE L8AB7        ;; No need to decrement
       DEC &C223-WS	;; Length3=Length3-1
.L8AB7 DEC &C222-WS	;; Length2=Length2-1
IF USE6502
	BCC L8A71
ELSE
	BRA L8A71	;; Loop back for another &FF00 bytes
ENDIF
;;
;; There is now less than 64K to transfer
;; --------------------------------------
.L8ABC LDA &C221-WS	;; Get Length1
       BEQ L8AC9        ;; Now less than 256 bytes to go
       STA &C21E-WS	;; Set Sector Count
       JSR L80A2        ;; Do this transfer
       BNE L8ACE        ;; Exit with any error
;;
.L8AC9 LDA &C220-WS	;; Get Length0
       BNE L8ACF	;; Jump to deal with any leftover bytes
.L8ACE RTS
;;
;; There are now less than 256 bytes left, must be reading
;; -------------------------------------------------------
.L8ACF STA &C21E-WS	;; Store Length0 in Sector Count
       LDA &C221-WS	;; Get last length transfered
       CLC
       ADC &C21D-WS	;; Add to Sector0
       STA &C21D-WS	;; Store in Sector0
       BCC L8AE6
       INC &C21C-WS	;; Increment Sector1
       BNE L8AE6
       INC &C21B-WS	;; Increment Sector2
.L8AE6 LDA &C221-WS	;; Get Length1
       CLC
       ADC &C217-WS	;; Add to Addr1
       STA &C217-WS	;; Store Addr1
       BCC L8AFA
       INC &C218-WS	;; Increment Addr2
       BNE L8AFA
       INC &C219-WS	;; Increment Addr3
.L8AFA JSR L8328        ;; Wait for ensuring to finish
       JSR L8099        ;; Initialise retries
.L8B00 JSR L8B09        ;; Call to load data
       BEQ L8ACE        ;; All ok, so exit
       DEC &CE          ;; Decrement retries
       BPL L8B00        ;; Loop to try again
;;                         Fall through to try once more
.L8B09 LDX #&15         ;; Point to control block
       LDY #&C2-WS/256
       STX &B0
       STY &B1
IF TARGETOS>2
       LDX &C219-WS	;; Get Addr3
       LDA &C218-WS	;; Get Addr2
       JSR L8053        ;; Check for shadow screen memory
ENDIF
       LDA &C317-WS	;; Get current drive
       ORA &C21B-WS	;; OR with drive number
       STA &C21B-WS	;; Store back into control block
       STA &C333-WS
IF FLOPPY
       LDA &CD		;; Get ADFS status byte
       AND #&20		;; Hard drive present?
       BNE L8B4F        ;; Jump ahead if so
.L8B2C LDA &C21B-WS
       ORA &C317-WS
       STA &C2D2-WS
       LDA &C21C-WS
       STA &C2D1-WS
       LDA &C21D-WS
       STA &C2D0-WS
       JSR LACE6	;; Look for an unmodified buffer
       STA &C204-WS,X	;; Clear buffer
       TXA
       LSR A		;; Divide by 4 to get buffer address
       LSR A		
       ADC #&C9-WS/256	;; Point to some workspace at &C900+x
       JMP LBA4E	;; Jump to load partial sector via buffer
ENDIF
;;
;; Get bytes from a partial sector from a hard drive
;; -------------------------------------------------
.L8B4F LDA &C333-WS	;; Get drive number
IF FLOPPY
       BMI L8B2C        ;; Jump back with floppies
ENDIF
IF HD_IDE AND NOT(TRIM_REDUNDANT)
       JSR X807E        ;; Leftover dummy call
ENDIF
IF HD_SCSI
       JSR L807E        ;; Set SCSI to command mode
ENDIF
       LDA &C216-WS
       STA &B2
       LDA &C217-WS
       STA &B3          ;; &B2/3=address b0-b15
       LDA &C218-WS	;; Get Addr2
       CMP #&FE
       BCC L8B6E        ;; Addr<&FFFE0000, language space
       LDA &C219-WS	;; Get Addr3
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
       BEQ L8B71        ;; Address &FFxxxxxx, use I/O memory
.L8B6E JSR L8020        ;; Claim Tube
.L8B71 LDA &C21E-WS	;; Get byte count (in Sector Count)
       TAX              ;; Pass to X
       LDA #&01
       STA &C21E-WS	;; Set Sector Count to 1
       LDA #&08
       STA &C21A-WS	;; Command &08 - Read
IF HD_MMC
       JSR MMC_BEGIN    ;; Initialize the card, if not already initialized
       BNE PartError	;; Couldn't initialise
       CLC              ;; C=0 for reads
       JSR MMC_SetupRW  ;; Set up SD card command block
       JSR setCommandAddress
       BNE PartError	;; Bad drive or sector
ENDIF
IF HD_IDE
       TXA
       PHA             ;; Load a partial sector
       JSR SetGeometry ;; Pass sector address to IDE
       JSR SetSector
       PLA
       TAX
       NOP
       NOP
       NOP
ENDIF
IF HD_SCSI
       LDY #&00
.L8B81 LDA &C21A-WS,Y
       JSR L833E        ;; Send control block to SCSI
       INY
       CPY #&06
       BNE L8B81
ENDIF
       BIT &CD          ;; Check Tube flags
       BVC L8B9B        ;; Tube not being used, jump ahead
IF USE6502
	TXA
	PHA		;; Save byte count in X
ELSE
	PHX		;; Save byte count in X
ENDIF
       LDX #&27
       LDY #&C2-WS/256
       LDA #&01
       JSR &0406        ;; Set Tube transfer address
IF USE6502
	PLA
	TAX		;; Get byte count back
ELSE
	PLX		;; Get byte count back
ENDIF
.L8B9B 
IF HD_MMC
       PHX
       JSR MMC_StartRead
       BNE PartError	;; Error occured
       PLX
       PHX
       JSR MMC_ReadX
       PLA
       EOR #&FF         ;; Calculate 256 - bytecount
       TAY
       INY
       JSR MMC_Clocks	;; ignore rest of sector
       JSR MMC_Clocks	;; twice, as sectors are stretched to 512 bytes
       JSR MMC_16Clocks	;; ignore CRC
       LDA #0           ;; If we've got to here no error occured
.PartError
			;; Jump to L81AD to release and return result
ELSE
       LDY #&00         ;; Fetch 256 bytes
       JSR L8332        ;; Wait for drive ready
       BMI L8BBB        ;; Jump ahead if switched to write
.L8BA2 LDA HDDBASE+0	;; Get byte from hard drive
       CPX #&00         ;; No more bytes left?
       BEQ L8BB8        ;; Jump to ignore extra bytes
       BIT &CD          ;; Tube or I/O?
       BVC L8BB5        ;; Jump to read to I/O memory
IF HD_IDE
       JSR TubeDelay    ;; Longer delay
ELSE
       JSR L821B        ;; Pause a bit
ENDIF
       STA TUBEIO       ;; Send to Tube
       BVS L8BB7        ;; Jump ahead to loop back
.L8BB5 STA (&B2),Y      ;; Store byte to I/O
.L8BB7 DEX              ;; Decrement byte count
.L8BB8 INY              ;; Next byte to fetch
       BNE L8BA2        ;; Loop for all 256 bytes
ENDIF
;;
.L8BBB JMP L81AD        ;; Jump get result and return
;;
.L8BBE JSR L8870
       BEQ L8BCA
       BNE L8BD2
.L8BC5 JSR L8964
       BNE L8BD2
.L8BCA LDY #&03
       LDA (&B6),Y
       BMI L8BC5
.L8BD0 LDA #&00
.L8BD2 RTS
;;
;; If name is '^' or '@', Bad name, otherwise Not found.
;; -----------------------------------------------------
.L8BD3
IF USE65C12
	LDA (&B4)	; Get first character
ELSE
	LDY #&00
	LDA (&B4),Y	; Get first character
ENDIF
       CMP #&5E         ;; Is it '^' - parent directory
       BNE L8BDE        ;; No, skip past
.L8BDB JMP L8760        ;; Jump to give 'Bad name'
;;
.L8BDE CMP #&40         ;; Is it '@' - current directory
       BEQ L8BDB        ;; Jump to give 'Bad name'
.L8BE2 JSR L836B        ;; Otherwise, give 'Not found'
       EQUB &D6         ;; ERR=210
       EQUS "Not found"
       EQUB &00
;;
;; Search for object, give error if 'E' set
;; ========================================
.L8BF0 JSR L8FE8        ;; Search for object
       BNE L8BD2        ;; Not found, return NE
       LDY #&04
       LDA (&B6),Y	;; Check 'E' bit
       BPL L8BD0        ;; Not 'E', return EQ for found
.L8BFB JSR L836B        ;; Error 'Access violation'
       EQUB &BD         ;; ERR=189
       EQUS "Access violation"
       EQUB &00

;; OSFILE &FF - LOAD
;; =================
.L8C10 JSR L8BBE
       BNE L8BD3
IF USE65C12
       LDA (&B6)	;; Check 'R' bit
ELSE
       LDY #&00		;; Point to first byte of directory entry
       LDA (&B6),Y	;; Check 'R' bit
ENDIF
       BPL L8BFB	;; No 'R', jump to error
.L8C1B LDY #&06		;; Point to control block
       LDA (&B8),Y	;; Get file/addr flag
       BNE L8C2E	;; <>&00, load to file's address
       DEY		;; &00, load to supplied address
.L8C22 LDA (&B8),Y	;; Copy load address from control block
       STA &C214-WS,Y
       DEY
       CPY #&01
       BNE L8C22
       BEQ L8C3B
.L8C2E LDX #&04
       LDY #&0D
.L8C32 LDA (&B6),Y
       STA &C215-WS,X
       DEY
       DEX
       BNE L8C32
.L8C3B LDA #&01
       STA &C215-WS	;; Set flag byte to 1
       LDA #&08
       STA &C21A-WS	;; Command 'read'
IF USE65C12
       STZ &C21F-WS
ELSE
       LDA #&00
       STA &C21F-WS
ENDIF
       LDY #&16
       LDX #&03
.L8C4E LDA (&B6),Y
       STA &C21A-WS,X	;; Copy sector start
       INY
       DEX
       BNE L8C4E
       LDY #&15
       LDX #&04
.L8C5B LDA (&B6),Y
       STA &C21F-WS,X	;; Copy length
       DEY
       DEX
       BNE L8C5B
       JSR L8A42
.L8C67 JSR L8C6D
       JMP L89D5
;;
.L8C6D JSR L9501        ;; Print info if *OPT1 set
;;
;; Copy file info to control block
;; -------------------------------
.L8C70 LDY #&15         ;; Top byte of length
       LDX #&0B         ;; 11+1 bytes to copy
.L8C74 LDA (&B6),Y      ;; Copy length/exec/load
       STA &C215-WS,X	;; to workspace
       DEY
       DEX
       BPL L8C74        ;; Loop for 12 bytes
       LDY #&0D
       LDX #&0B
.L8C81 LDA &C215-WS,X	;; Copy from workspace
       STA (&B8),Y      ;;  to control block
       DEY
       DEX
       BPL L8C81        ;; Loop for 12 bytes
IF FULL_ACCESS
       LDY #8
.RdLp
       CPY #4           ;; Read full access byte
       BNE RdNotE
       DEY
       DEY
.RdNotE
       LDA (&B6),Y
       ASL A
       ROL &C22B
       CPY #4
       BEQ RdIsE
       CPY #2
       BNE RdNext
       INY
       INY
       BNE RdNotE
.RdIsE
       DEY
       DEY
.RdNext
       DEY
       BPL RdLp
       LDA &C22B
       LDY #&0E
       STA (&B8),Y
       RTS
IF NOT(TRIM_REDUNDANT)
       NOP
       NOP
ENDIF
ELSE
       LDA #&00
       STA &C22B-WS	;; Clear byte for access
       LDY #&02         ;; Point to 'L' bit
.L8C91 LDA (&B6),Y
       ASL A
       ROL &C22B-WS	;; Copy LWR into &C22B
       DEY
       BPL L8C91
       LDA &C22B-WS	;; A=00000LWR
       ROR A            ;; A=000000LW Cy=R
       ROR A            ;; A=R000000L Cy=W
       ROR A            ;; A=WR000000 Cy=L
       PHP              ;; Save 'L'
       LSR A            ;; A=0WR00000
       PLP              ;; Get 'L'
       ROR A            ;; A=L0WR0000
       STA &C22B-WS	;; Store back in workspace
       LSR A
       LSR A
       LSR A
       LSR A
       ORA &C22B-WS	;; A=L0WRL0WR
       LDY #&0E
       STA (&B8),Y      ;; Store access byte in control block
       RTS
ENDIF

;;
;; OSFILE &05 - Read Info
;; ======================
;; &B8/9=>control block, &B4/5=>filename
;;
.L8CB3
IF NOT(TRIM_REDUNDANT)
       LDY #&00		;; Copy filename address again
       LDA (&B8),Y
       STA &B4
       INY
       LDA (&B8),Y
       STA &B5
ENDIF
       JSR L8FE8        ;; Search for object
       BNE L8CD1
       LDY #&04
       LDA (&B6),Y	;; Get 'E' bit
       BPL L8CCE        ;; 'E' not set, jump
       LDA #&FF         ;; 'E' set, filetype &FF
IF FULL_ACCESS
       STA &C2C0-WS
ELSE
       JMP L89D8
ENDIF
;;
.L8CCE JSR L8C70
.L8CD1 JMP L89D5
;;
.L8CD4
IF OPTIMISE<2
	LDY #&00	; Copy filename pointer to &B4/5
	LDA (&B8),Y	; Control+0
	STA &B4
	INY
	LDA (&B8),Y	; Control+1
	STA &B5
ELSE
	JSR GetFilename	; Copy filename pointer to &B4/5
ENDIF
.L8CDE JSR L8DC8
       JSR L8FE8
       BEQ L8CEC
       JSR L9456
       BEQ L8D01
.L8CEC RTS
;;
.L8CED JSR L8CD4
       BEQ L8D1B
       BNE L8CF9
.L8CF4 JSR L8CD4
       BEQ L8D12
.L8CF9 LDY #&00
.L8CFB LDA (&B4),Y	;; Get filename character
       CMP #&2E		;; Is it '.'
       BNE L8D04	;; Not a '.'
.L8D01 JMP L8BD3	;; Jump to give 'Bad name' error
;;
.L8D04 CMP #&21
       BCC L8D0F	;; spc or ctrl, end of filename
       CMP #&22
       BEQ L8D0F	;; quote, end of filename
       INY		;; Step to next character
IF TARGETOS<3
	CPY #&0A
ENDIF
       BNE L8CFB	;; Check next character
.L8D0F LDA #&11
       RTS
;;
;; Check if I can save on top of this entry
;; ----------------------------------------
.L8D12 LDY #&03
       LDA (&B6),Y	;; Check 'D' bit
       BPL L8D1B	;; Not a directory
       JMP L95AB	;; Jump to 'Already exists' error
;;
.L8D1B LDY #&02
       LDA (&B6),Y	;; Check 'L' bit
       BPL L8D2C	;; Not locked, jump to check if open
       JSR L836B
       EQUB &C3         ;; ERR=195
       EQUS "Locked"
       EQUB &00


; Check if file open, can't change an open file
; ---------------------------------------------
; CheckOpenAll - Checks channel flags b0-b7
; CheckOpen    - Check channel flags by ANDing with A
; Generates an error if an open channel matches object
; Returns X=0, EQ if no open channels matches object
;
.L8D2C
.CheckOpenAll
IF OPTIMISE>=4
	LDA #&FF	; Check b7-b0 of &C3AC,X
ENDIF
.CheckOpen
	LDX #&09	; 9+1 channels to check
.L8D2E
IF OPTIMISE<4
	LDA &C3AC-WS,X	; Check if channel flags are &00
ELSE
	PHA		; Save check mask
	AND &C3AC-WS,X	; Mask with channel flags
ENDIF
       BEQ L8D74
       LDA &C3B6-WS,X
       AND #&E0
       CMP &C317-WS
       BNE L8D74
       LDA &C3E8-WS,X
       CMP &C314-WS
       BNE L8D74
       LDA &C3DE-WS,X
       CMP &C315-WS
       BNE L8D74
       LDA &C3D4-WS,X
       CMP &C316-WS
       BNE L8D74
       LDY #&19
       LDA (&B6),Y
       CMP &C3F2-WS,X
       BNE L8D74
.L8D5E JSR L836B
       EQUB &C2		; ERR=194
       EQUS "Can't - File open"
       EQUB &00
.L8D74
IF OPTIMISE>=4
	PLA		; Get check mask back
ENDIF
	DEX
	BPL L8D2E	; Loop through all channels
	INX		; Return with X=&00, EQ
	RTS

.L8D79 LDY #&00
       JSR L8743
       BNE L8D85
       CMP #&2E		;; '.'
       BEQ L8DE6
       RTS
;;
.L8D85 CMP #&3A
       BNE L8D98
       INY
.L8D8A INY
       JSR L8743
       BNE L8DE6
       CMP #&2E		;; '.' - directory seperator
       BNE L8DE0
       INY
       JSR L8DE1
.L8D98 AND #&FD
       CMP #&24		;; '$' or '&' - root
       BEQ L8D8A
.L8D9E JSR L8DE1
       CMP #&5E		;; '^' - parent
       BEQ L8DA9
       CMP #&40		;; '@' - current directory
       BNE L8DB6
.L8DA9 INY
       JSR L8743
       BNE L8DE6
.L8DAF CMP #&2E		;; '.'
       BNE L8DE0
       INY
IF USE6502
	BNE L8D9E
ELSE
	BRA L8D9E
ENDIF
;;
.L8DB6 JSR L8743
       BEQ L8DAF
IF TARGETOS>2
       LDX #&05
.L8DBD CMP L8DF8,X	; Check characters via
       BEQ L8DE6	; lookup table
       DEX
       BPL L8DBD
ELSE
CMP #&7F             :\ 8DAD C9 7F       I.
BEQ L8DE6            :\ 8DAF F0 33       p3
CMP #&5E             :\ 8DB1 C9 5E       I^
BEQ L8DE6            :\ 8DB3 F0 2F       p/
CMP #&40             :\ 8DB5 C9 40       I@
BEQ L8DE6            :\ 8DB7 F0 2B       p+
CMP #&3A             :\ 8DB9 C9 3A       I:
BEQ L8DE6            :\ 8DBB F0 27       p'
AND #&FD             :\ 8DBD 29 FD       )}
CMP #&24             :\ 8DBF C9 24       I$
BEQ L8DE6            :\ 8DC1 F0 21       p!
ENDIF
       INY
       BNE L8DB6
.L8DC8 JSR L8D79
.L8DCB LDA (&B4),Y	;; Get character
       AND #&7F
       CMP #&2A		;; '*' - wildcard
       BEQ L8DE9
       CMP #&23		;; '#' - wildcard
       BEQ L8DE9
       CMP #&2E		;; '.' - directory seperator
       BEQ L8DE0
       DEY
       CPY #&FF
       BNE L8DCB
.L8DE0 RTS
;;
.L8DE1 JSR L8743
       BNE L8DE0
.L8DE6 JMP L8760
;;
.L8DE9 JSR L836B
       EQUB &FD         ;; ERR=253
       EQUS "Wild cards"
       EQUB &00
;;
IF TARGETOS>2
.L8DF8 EQUS &7F, "^@:$&"  ;; Directory characters
ENDIF
;;
.L8DFE JSR L8CF4
.L8E01 BNE L8E24
.L8E03 LDX #&02
       LDY #&12
       LDA (&B6),Y
       CMP #&01
.L8E0B INY
       LDA #&00
       ADC (&B6),Y
       STA &C224-WS,Y
       DEX
       BPL L8E0B
       LDY #&18
       LDX #&02
.L8E1A LDA (&B6),Y
       STA &C234-WS,X
       DEY
       DEX
       BPL L8E1A
       RTS
;;
.L8E24 LDA &C8B1-WS
       BEQ L8E36
       JSR L836B
       EQUB &B3         ;; ERR=179
       EQUS "Dir full"
       EQUB &00
;;
.L8E36 LDA &B4
       STA &C227-WS
       LDA &B5
       STA &C228-WS
       LDA #&B1		; &B4/5=>&C8B1
       STA &B4
       LDA #&C8-WS/256
       STA &B5
       LDY #&1A
       LDX #&06
       LDA #&00
.L8E4E STA &C233-WS,X
       DEX
       BNE L8E4E
.L8E54 LDA (&B4,X)
       STA (&B4),Y
       LDA &B4
       CMP &B6
       BNE L8E64
       LDA &B5
       CMP &B7
       BEQ L8E6F
.L8E64 LDA &B4
       BNE L8E6A
       DEC &B5
.L8E6A DEC &B4
       JMP L8E54
;;
.L8E6F LDA &C227-WS
       STA &B4
       LDA &C228-WS
       STA &B5
       RTS
;;
.L8E7A LDY #&09
.L8E7C LDA (&B4),Y	;; Get character
       AND #&7F
       CMP #&21
       BCC L8E88	;; SPC or CTRL, end of string
       CMP #&22
       BNE L8E8A	;; QUOTE, end of string
.L8E88 LDA #&0D
.L8E8A CPY #&02
       BCS L8E90
       ORA #&80
.L8E90 STA (&B6),Y
       DEY
       BPL L8E7C
       RTS
;;
.L8E96 LDY #&11
.L8E98 LDA (&B8),Y
       STA &C215-WS,Y
       DEY
       BPL L8E98
       LDY #&12
       SEC
       LDX #&03
.L8EA5 LDA &C211-WS,Y
       SBC &C20D-WS,Y
       STA (&B6),Y
       INY
       DEX
       BPL L8EA5
       LDY #&0A
.L8EB3 LDA &C20D-WS,Y
       STA (&B6),Y
       INY
       CPY #&12
       BNE L8EB3
       LDA &B6
       PHA
       LDA &B7
       PHA

.L8EC3	LDA #&05	; Point to start of directory at &C405
	STA &B6
	LDA #&C4-WS/256
	STA &B7
.L8ECB
IF USE65C12
	LDA (&B6),Y	; Get first byte of directory entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Get first byte of directory entry
ENDIF
	BEQ L8EF8	; &00 - end of directory
.L8ECF	LDY #&19	; Point to object's sequence number
	LDA (&B6),Y
	CMP &C8FA-WS
	BEQ L8EE7
IF OPTIMISE<2
	CLC		;; Step to next entry
	LDA &B6		;; &B6/7=&B6/7+26
	ADC #&1A
	STA &B6
	BCC L8ECB
	INC &B7
	BCS L8ECB
ELSE
	JSR NextEntry	; Step to next entry
IF USE65C12
	BRA L8ECB	; Loop back
ELSE
	JMP L8ECB	; Loop back
ENDIF
ENDIF

.L8EE7 LDA &C8FA-WS
       CLC
       SED
       ADC #&01
       CLD
       STA &C8FA-WS	;; Store checksum at end of dir
       STA &C400-WS	;; Store checksum at start of dir
IF USE65C12
       BRA L8EC3
ELSE
       JMP L8EC3
ENDIF
;;
.L8EF8 PLA		;; Save dir entry pointer
       STA &B7
       PLA
       STA &B6
       LDY #&19
       LDA &C8FA-WS
       STA (&B6),Y
       LDA #&01
       STA &C215-WS
       LDX #&04
.L8F0C LDA &C21E-WS,X
       STA &C215-WS,X
       DEX
       BNE L8F0C
       LDA #&0A
       STA &C21A-WS
IF USE65C12
       STZ &C21E-WS
       STZ &C21F-WS
ELSE
       LDA #&00
       STA &C21E-WS
       LDA #&00
       STA &C21F-WS
ENDIF
       LDY #&12
.L8F26 LDA (&B6),Y
       STA &C20E-WS,Y
       INY
       CPY #&16
       BNE L8F26
       LDY #&12
       LDA (&B6),Y
       CMP #&01
       LDX #&02
.L8F38 LDA #&00
       INY
       ADC (&B6),Y
       STA &C22A-WS,Y
       DEX
       BPL L8F38
       BCC L8F48
       JMP L867F
;;
.L8F48 LDY #&16
       LDA #&FF
       STA (&B6),Y
       INY
       STA (&B6),Y
       INY
       STA (&B6),Y
       JMP L84E1
;;
.L8F57 JSR L8DFE
       JSR L8E7A
.L8F5D JSR L8E96
       JSR L865B
.L8F63 LDY #&18
       LDX #&02
.L8F67 LDA &C23A-WS,X
       STA (&B6),Y
       DEY
       DEX
       BPL L8F67
       LDX #&02
       LDY #&06
.L8F74 LDA &C23A-WS,X
       STA &C215-WS,Y
       INY
       DEX
       BPL L8F74
       RTS
;;
.L8F7F JSR L8F57
       JSR L8A42
IF USE65C12
       BRA L8F8B
ELSE
       JMP L8F8B
ENDIF
;;
.L8F88 JSR L8F57
.L8F8B JSR L8F91
       JMP L8C67

;;
.L8F91 JSR LA714
       JSR L9012
IF OPTIMISE<5
	LDX #&0A
.L8F99	LDA L883C,X	; Copy control block to load '$'
	STA &C215-WS,X
	DEX
	BPL L8F99
ELSE
	JSR RootSector
ENDIF
	LDA #&0A	; Change action to 'Write'
IF OPTIMISE<6
	STA &C21A-WS	; Update action
	LDA &C314-WS	; Change sector to new dir to create
	STA &C21D-WS
	LDA &C315-WS
	STA &C21C-WS
	LDA &C316-WS
	STA &C21B-WS
ELSE
	JSR SectorToControl
ENDIF
       JSR L82AA
       LDA &C317-WS
       JSR LB5C5	;; X=(A DIV 16)
       LDA &C1FC-WS
       STA &C322-WS,X
IF TARGETOS=0
	LDA &0295	;; TIME low byte as a random number
ELSE
	LDA &FE44	;; System VIA Latch Lo as a random number
ENDIF
       STA &C321-WS,X
       STA &C1FB-WS
       JSR L9065        ;; Calculate FSM checksums
       STX &C0FF-WS	;; Store sector 0 checksum
       STA &C1FF-WS	;; Store sector 1 checksum
       LDX #<L907A      ;; Point to 'save FSM' control block
       LDY #>L907A
       JSR L82AE        ;; Save FSM
IF USE6502
	LDA &CD
	AND #&EF
	STA &CD		;; Set 'FSM loaded' flag
ELSE
	LDA #&10
	TRB &CD		;; Set 'FSM loaded' flag
ENDIF
       LDA #&00
       RTS

IF OPTIMISE>=6
.SectorToControl
	STA &C21A-WS	; Update action
	LDA &C314-WS	; Change sector to new dir to create
	STA &C21D-WS
	LDA &C315-WS
	STA &C21C-WS
	LDA &C316-WS
	STA &C21B-WS
	RTS
.GetDrive
        LDY #&06
.GetDriveY
        LDA (&B0),Y
        ORA &C317-WS
        RTS
ENDIF

.L8FE8 JSR L8870
       PHP
       PHA              ;; Save registers
       JSR L8FF3        ;; Check loaded FSM
       PLA              ;; Restore registers
       PLP
.L8FF2 RTS
;;
;; Check Free Space Map consistancy
;; ================================
.L8FF3 JSR L9012        ;; Check for overlapping FSM entries
       JSR L9065        ;; Add up
       CMP &C1FF-WS	;; Does sector 1 sum match?
       BNE L9003        ;; No, jump to give error
       CPX &C0FF-WS	;; Does sector 0 sum match?
       BEQ L8FF2        ;; Yes, exit
.L9003 JSR L834E        ;; Generate error
       EQUB &A9         ;; ERR=169
       EQUS "Bad FS map"
       EQUB &00
;;
;; Check Free Space Map doesn't have overlapping entries
;; -----------------------------------------------------
.L9012 LDX &C1FE-WS	;; Get pointer to end of FSM
       BEQ L8FF2        ;; Pointer=0, disk completely full, exit
IF NOT(LARGE_DISK)
       LDA #&00         ;; Seed the sum with zero
ENDIF
.L9019
IF NOT(LARGE_DISK)
       ORA &BFFF-WS,X	;; Merge with high byte of final free space
       ORA &C0FF-WS,X	;; Merge with high byte of final length
ENDIF
       DEX              ;; Check FSM end pointer is multiple of 3
       BEQ L9003        ;; Jump to error if end pointer 3n+2
       DEX
       BEQ L9003        ;; Jump to error if end pointer 3n+1
       DEX
       BNE L9019        ;; Multiple of three, check next entry
IF NOT(LARGE_DISK)
       AND #&E0         ;; Get "drive" bits
       BNE L9003        ;; If any set, map entry too big
ENDIF
       LDX &C1FE-WS	;; Get pointer to end of FSM
       CPX #&06         ;; Are there two or more entries?
       BCC L8FF2        ;; Exit if only one FSM entry
       LDX #&03         ;; Point to first entry minus 3
.L9035 LDY #&02         ;; Three bytes per entry
       CLC              ;; Clear carry
.L9038 LDA &BFFD-WS,X	;; Get FSM entry start sector
       ADC &C0FD-WS,X	;; Add FSM entry length
       PHA              ;; Save byte
       INX              ;; Point to next byte
       DEY
       BPL L9038        ;; Loop for three bytes
       BCS L9003        ;; Start+Length overflowed, give error
       LDY #&02         ;; Three bytes per entry
.L9047 PLA              ;; Get start+length byte
       DEX
       CMP &C000-WS,X	;; Check against next entry start
       BCC L9055        ;; Hole in FSM, check next byte
       BNE L9003        ;; Entry overlaps, give error
       DEY
       BPL L9047        ;; Loop for three bytes
       BMI L9003        ;; Entry overlaps, give error
.L9055 PLA              ;; Get next byte
       DEX
       DEY
       BPL L9055
       PHA
       INX
       INX
       INX
       INX              ;; Point to next entry
       CPX &C1FE-WS	;; Check against end of FSM
       BCC L9035        ;; Loop for all entries
       RTS
;;
;; Add up FSM
;; ----------
.L9065 CLC              ;; Clear carry
       LDY #&FF         ;; Point to &xxFE
       TYA              ;; Initialise A with -1
.L9069 ADC &BFFF-WS,Y	;; Add sector 0 bytes &FE to &00
       DEY
       BNE L9069        ;; Loop for all bytes
       TAX              ;; Save result in X
       DEY              ;; Reset Y to &FF again
       TYA              ;; Initialise A with -1
       CLC              ;; Clear carry
.L9073 ADC &C0FF-WS,Y	;; Add sector 1 bytes from &FE to &00
       DEY
       BNE L9073        ;; Loop for all bytes
       RTS
;;
;; Control block to save FSM
.L907A EQUB &01		; Result=&01, Disk not formatted
       EQUB &00		; Save from &FFFFC000
       EQUB &C0-WS/256
       EQUB &FF
       EQUB &FF
       EQUB &0A		; Action=Write
       EQUB &00		; Sector=&000000
       EQUB &00
       EQUB &00
       EQUB &02		; Number=&02
       EQUB &00		; &00=use sector count
;;
;; OSFILE &01-&03 - Write Info
;; ===========================
.L9085 STA &C223-WS	;; Save function
IF FULL_ACCESS
       JSR L8FE8        ;; Search for object
ELSE
       JSR L8BF0        ;; Search for non-'E' object
ENDIF
       BEQ L9090        ;; Jump if file found
       LDA #&00         ;; Return 'no file'
       RTS
;;
;; Write Info - file found
;; -----------------------
;; (&B6)=>file info, (&B8)=>control block
.L9090 LDA &C223-WS	;; Get OSFILE function
       CMP #&03
       BEQ L90B8        ;; Jump past with Exec
       LDY #&05
       LDX #&03
.L909B LDA (&B8),Y
       STA &C215-WS,X
       DEY
       DEX
       BPL L909B
       LDY #&0D
       LDX #&03
.L90A8 LDA &C215-WS,X
       STA (&B6),Y
       DEY
       DEX
       BPL L90A8
       LDA &C223-WS
       CMP #&02
       BEQ L9104
.L90B8 LDY #&09
       LDX #&03
.L90BC LDA (&B8),Y
       STA &C215-WS,X
       DEY
       DEX
       BPL L90BC
       LDY #&11
       LDX #&03
.L90C9 LDA &C215-WS,X
       STA (&B6),Y
       DEY
       DEX
       BPL L90C9
       LDX &C223-WS
       DEX
       BNE L9104
;;
.L90D8 LDY #&0E
       LDA (&B8),Y      ;; Get access byte
       STA &C22B-WS
IF FULL_ACCESS
       LDY #8
.WrLp
        CPY #4         ;; Write full access byte
        BNE WrNotE
        DEY
        DEY
.WrNotE
        LDA (&B6),Y
        ASL A
        ROL &C22B-WS
        ROR A
        STA (&B6),Y
        CPY #4
        BEQ WrIsE
        CPY #2
        BNE WrNext
        INY
        INY
        BNE WrNotE
.WrIsE
        DEY
        DEY
.WrNext
        DEY
        BPL WrLp
IF NOT(TRIM_REDUNDANT)
        NOP
        NOP
        NOP
ENDIF
ELSE
       LDY #&03
       LDA (&B6),Y	;; Check 'D' bit
       BPL L90F2        ;; Jump if a file
       LSR &C22B-WS
       LSR &C22B-WS
.L90EB LSR &C22B-WS	;; Move 'L' bit down to b0
       LDY #&02         ;; Point to 'L' bit
       BPL L90F4
;;
.L90F2 LDY #&00         ;; Point to 'R' bit
;;
.L90F4 LDA (&B6),Y      ;; Get filename byte
       ASL A            ;; Drop access bit
       LSR &C22B-WS	;; Get supplied access bit
       ROR A            ;; Move into filename byte
       STA (&B6),Y      ;; Store in object info
       INY              ;; Step to next byte
       CPY #&02
       BCC L90F4        ;; Loop until RW done
       BEQ L90EB        ;; 'L' bit, move source down one more bit
ENDIF
.L9104 JSR L8F91        ;; RWL done, store catalogue entry
       JMP L8CCE
;;
;; OSFILE &04 - Write Attributes
;; =============================
IF FULL_ACCESS
.L910A JSR L8FE8
ELSE
.L910A JSR L8BF0
ENDIF
       BEQ L90D8
       LDA #&00
       RTS

;; A leftover from BBC '*DELETE', Master enters via OSFILE
IF NOT(TRIM_REDUNDANT) OR TARGETOS<3
.L910C
       JSR LA50D	;; Skip spaces, etc
       LDA &B4		;; &C240/1 = filename pointer in &B4/5
       STA &C240-WS
       LDA &B5
       STA &C241-WS
       LDA #&40		;; &B8/9=>&C240, workspace control block
       STA &B8
       LDA #&C2-WS/256
       STA &B9		;; Fall through into Delete
ENDIF

;; OSFILE &06 - Delete
;; ===================
.L9127 JSR L8CD4
       BEQ L9131
       LDA #&00
       JMP L89D8

;;
.L9131 JSR L8D1B
       LDY #&03
       LDA (&B6),Y	;; Check 'D' bit
       BPL L9177	;; Jump if not a directory
       LDY #&03
.L913C LDA &C22C-WS,Y
       STA &C230-WS,Y
       DEY
       BPL L913C
       LDA #&FF
       STA &C22E-WS
       STA &C22F-WS
       JSR L9486
       LDA &C405-WS
       PHP
       JSR L89D8
       LDY #&03
.L9159 LDA &C230-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L9159
       PLP
       BEQ L9177
       JSR L836B
       EQUB &B4         ;; ERR=180
       EQUS "Dir not empty"
       EQUB &00
;;
.L9177
IF OPTIMISE<4
       LDY #&12
       LDX #&02
       LDA (&B6),Y
       CMP #&01
.L917F INY
       LDA #&00
       ADC (&B6),Y
       STA &C224-WS,Y
       DEX
       BPL L917F
       LDY #&18
       LDX #&02
.L918E LDA (&B6),Y
       STA &C234-WS,X
       DEY
       DEX
       BPL L918E
ELSE
       JSR L8E03
ENDIF
       LDY #&03
       LDA (&B6),Y	;; Get 'D' bit
       BPL L921B	;; Not a directory
       LDX &C22F-WS	;; Get object drive
       CPX #&FF
       BEQ L91A9	;; Drive=&FF
       CPX &C317-WS	;; Compare with current drive
       BNE L91CB	;; Not on current drive, can't be CSD
.L91A9 LDX #&02
.L91AB LDA &C234-WS,X	;; Get object sector
       CMP &C22C-WS,X	;; Compare with CSD sector
       BNE L91CB	;; No match, jump to check for LIB
       DEX
       BPL L91AB
       JSR L836B	;; Object is CSD, can't delete it
       EQUB &96         ;; ERR=150
       EQUS "Can't delete CSD"
       EQUB &00
;;
.L91CB LDA &C317-WS	;; Get current drive
       CMP &C31B-WS	;; Compare with LIB drive
       BNE L91F9	;; Not on current drive
       LDX #&02
.L91D5 LDA &C234-WS,X	;; Get object sector
       CMP &C318-WS,X	;; Compare with LIB sector
       BNE L91F9	;; No match, jump to ch
       DEX
       BPL L91D5
       JSR L836B	;; Object is LIB, can't delete it
       EQUB &97         ;; ERR=151
       EQUS "Can't delete Library"
       EQUB &00
;;
.L91F9 LDA &C317-WS	;; Get current drive
       CMP &C31F-WS	;; Compare with Previous drive
       BNE L921B	;; Different drive
       LDX #&02
.L9203 LDA &C234-WS,X	;; Get object sector
       CMP &C31C-WS,X	;; Compare with Previous Directory sector
       BNE L921B	;; No match, jump to exit
       DEX
       BPL L9203
       LDA #&02
       STA &C31C-WS	;; Set Previous Directory to $
IF USE65C12
       STZ &C31D-WS
       STZ &C31E-WS
ELSE
       LDA #&00
       STA &C31D-WS
       STA &C31E-WS
ENDIF
.L921B LDY #&04
       LDA (&B6),Y	;; Check 'E' bit
       BMI L9224	;; Jump if 'E' set
       JSR L8C70
.L9224 LDY #&1A
       LDX #&00
.L9228 LDA (&B6),Y
       STA (&B6,X)
       INC &B6
       BNE L9232
       INC &B7
.L9232 LDA &B6
       CMP #&BB
       BNE L9228
       LDA &B7
       CMP #&C8-WS/256
       BNE L9228
       JSR L84E1
       JSR L8F91
       JMP L89D5
;;
;;
;; OSFILE
;; ======
;; A=function, XY=>control block
;; -----------------------------
.L9247 STX &B8          ;; Store pointer to control block
       STY &B9
       TAY              ;; Y=function
       LDX #&00         ;;                             
       STX &C2D5-WS	;;                             
       ASL A            ;; Index into dispatch table   
       TAX              ;;                             
       INX              ;;                             
       INX              ;;                             
IF UNSUPPORTED_OSFILE
       TYA              ;; A=function, prepare for unsupported call
IF NOT(TRIM_REDUNDANT)
       NOP
ENDIF
ELSE
       BMI L9270        ;; <&FF, return with A=func*2
ENDIF
       CPX #&12
       BCS L9270        ;; >&07, return with A=func*2 (A=func with bugfix)
       LDA L9271+1,X    ;; Get dispatch address-1
       PHA		;; Stack high byte of address-1
       LDA L9271+0,X
       PHA		;; Stack low byte of address-1
IF USE6502
	TYA
	PHA              ;; Stack function
ELSE
	PHY              ;; Stack function
ENDIF
IF OPTIMISE<2
       LDY #&00		;; Get filename address
       LDA (&B8),Y
       STA &B4
       INY
       LDA (&B8),Y
       STA &B5		;; &B4/5=>filename
ELSE
	JSR GetFilename
ENDIF
       PLA              ;; Get function to A
.L9270 RTS              ;; Jump to subroutine

IF OPTIMISE>=2
; Get filename address from control block to &B4/5
; ------------------------------------------------
.GetFilename
IF USE65C12
	LDA (&B8)	; Get filename address
	STA &B4
	LDY #&01
ELSE
	LDY #&00	; Get filename address
	LDA (&B8),Y
	STA &B4
	INY
ENDIF
	LDA (&B8),Y
	STA &B5		;; &B4/5=>filename
	RTS
ENDIF

; On dispatch, (&B8)=>control block, (&B4)=>filename, A=function, Y=1, X=corrupted
; Subroutine should return A=filetype, XY=>control block

; OSFILE Dispatch Block
; =====================
.L9271 EQUW L8C10-1 ; &FF - LOAD
       EQUW L8F7F-1 ; &00 - SAVE
       EQUW L9085-1 ; &01 - Write Info
       EQUW L9085-1 ; &02 - Write Load
       EQUW L9085-1 ; &03 - Write Exec
       EQUW L910A-1 ; &04 - Write Attrs
       EQUW L8CB3-1 ; &05 - Read Info
       EQUW L9127-1 ; &06 - Delete
       EQUW L8F88-1 ; &07 - Create
;;
.L9283 TAX
       LDA #>L9FB1
       STA &B7
       LDA L9E95,X
       STA &B6
       LDX #&0C
;;
.L928F LDY #&00
.L9291 LDA (&B6),Y
       AND #&7F
       CMP #&20
       BCC L92A1
       JSR L92CB
       INY
       DEX
       BNE L9291
       RTS
;;
.L92A1 JSR LA036
       DEX
       BNE L92A1
       RTS
;;
.L92A8 PLA
       STA &B6
       PLA
       STA &B7
       LDY #&01
.L92B0 LDA (&B6),Y
       BMI L92BA
       JSR L92CB
       INY
       BNE L92B0
.L92BA AND #&7F
       JSR L92CB
       TYA
       CLC
       ADC &B6
       TAY
       LDA #&00
       ADC &B7
       PHA		; Push address to stack
IF USE6502
	TYA
	PHA
ELSE
	PHY
ENDIF
       RTS		; Jump to address via stack
;;
.L92CB PHA
IF USE65C12
       PHX
ELSE
       TXA
       PHA
ENDIF
       LDA &B6
       PHA
       LDA &B7
       PHA
       TSX
       LDA &0104,X
IF TARGETOS<3
	JSR OSASCI
ELSE
	JSR LA03C
ENDIF
       PLA
       STA &B7
       PLA
       STA &B6
IF USE65C12
       PLX
ELSE
       PLA
       TAX
ENDIF
       PLA
       RTS
;;
;; Print filename, access, cycle number
;; ====================================
.L92E5 LDX #&0A		; Print 10 characters
       JSR L928F	; Print filename at (&B6)
       JSR LA036	; Print a space
       LDY #&04         ;; Point to access bits
IF FULL_INFO
       LDX #&04         ;; Allow four characters padding
ELSE
       LDX #&03         ;; Allow three characters padding
ENDIF
.L92F1 LDA (&B6),Y      ;; Get access bit
       ROL A
       BCC L92FD        ;; Not set, step to next one
       LDA L931D,Y      ;; Get access character
IF TARGETOS<3
	JSR OSWRCH
ELSE
	JSR LA03C        ;; Print it
ENDIF
       DEX              ;; Dec. padding needed
;;
.L92FD DEY              ;; Step to next access bit
       BPL L92F1        ;; Loop until <0
.L9300 DEX              ;; Dec. padding needed
       BMI L9309        ;; All done
       JSR LA036        ;; Print a space
IF USE65C12
       BRA L9300        ;; Loop to print padding
ELSE
       JMP L9300        ;; Loop to print padding
ENDIF
;;
.L9309 LDA #&28		;; '('
IF TARGETOS<3
	JSR OSWRCH
ELSE
	JSR LA03C        ;; Print it
ENDIF
       LDY #&19
       LDA (&B6),Y      ;; Get cycle number
       JSR L9322        ;; Print it
       LDA #&29		;; ')'
IF TARGETOS<3
	JSR OSWRCH
ELSE
	JSR LA03C        ;; Print it
ENDIF
IF FULL_INFO
       LDA #&20         ;; Finish with a space
       RTS
ELSE
       JMP LA036        ;; Finish with a space
ENDIF
;;
;; Access characters
;; =================
.L931D EQUS "RWLDE"

; Print hex
; =========
.L9322 PHA
       LSR A
       LSR A
       LSR A
       LSR A
       JSR L932B
       PLA
.L932B JSR L8462
IF TARGETOS<3
	JMP OSWRCH
ELSE
	JMP LA03C        ;; Print it
ENDIF

; Print catalogue header
; ======================
.L9331 JSR LA714
       LDA #&D9		; &B6/7=>&C8D9
       STA &B6
       LDA #&C8-WS/256
       STA &B7
       LDX #&13
       JSR L928F
       JSR L92A8
       EQUB &20, &A8	; Print " ("
       LDA &C8FA-WS
       JSR L9322
       JSR L92A8
       EQUS ")",&0D,"Drive",&BA
       LDA &C317-WS	; Get current drive
       ASL A
       ROL A
       ROL A
       ROL A
       ADC #&30		; Convert to digit
IF TARGETOS>2
	JSR LA03C        ;; Print it
ELSE
	JSR OSWRCH
ENDIF
       LDA #<L9A68	; &B6/7=>L9A68, a zero byte
       STA &B6
       LDA #>L9A68
       STA &B7
       LDX #&0D		; 13 characters to print
       JSR L928F	; Print 13 spaces as &B6/7=>&00
       JSR L92A8
       EQUS "Option", &A0
       LDA &C1FD-WS	; Get boot option
       JSR L9322	; Print in hex
       JSR L92A8
       EQUB &20, &A8	; Print " ("
       LDX &C1FD-WS	; Get boot option
       LDA L9426,X	; Get low byte of address of option string
       STA &B6
       LDA #>L9436	; Get high byte of address of option strings
       STA &B7		; &B6/7=>option string
       LDX #&04		; Four characters to print
       JSR L928F	; Print the string at &B6/7
       JSR L92A8
       EQUS ")",&0D,"Dir.",&A0
       LDA #&00		;; &B6/7=>&C300, directory name
       STA &B6
       LDA #&C3-WS/256
       STA &B7
       LDX #&0A		; 10 characters to print
       JSR L928F	; Print the string at &B6/7
       JSR L92A8
       EQUS "     Lib.",&A0
       LDA #&0A		;; Point to &C30A, library name
       STA &B6
       LDA #&C3-WS/256
       STA &B7
       LDX #&0A
       JSR L928F
       JSR L92A8
       EQUB &0D,&8D	;; Print two newlines
.L93CC LDA #&05		;; Point to directory pointer to start of directory
       STA &B6
       LDA #&C4-WS/256
       STA &B7
       RTS

;;
;; FSC 5 - *CAT
;; ============
.L93D5 JSR LA50D
       JSR L9478
.L93DB JSR L9331	; Print catalogue header
       LDA #&04
       STA &C22B-WS	; Display in four columns

.L93E3
IF USE65C12
	LDA (&B6)	; Check first byte of entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Check first byte of entry
ENDIF
	BEQ L940C	; &00 - end of directory
.L93E9	JSR L92E5	; Print filename, access, cycle
	DEC &C22B-WS	; Decrement number of columns
	BNE L93FC	; Not done four columns yet
	LDA #&04
	STA &C22B-WS	; Reset to four columns
IF TARGETOS>2
	JSR LA03A	; Print newline without spooling
ELSE
	JSR OSNEWL
ENDIF
IF USE65C12
	BRA L93FF	; Step to next entry
ELSE
	JMP L93FF	; Step to next entry
ENDIF

.L93FC	JSR LA036	; Print a space without spooling
.L93FF
IF OPTIMISE<2
	CLC		; Step to next entry
	LDA &B6		; &B6/7=&B6/7+26
	ADC #&1A
	STA &B6
	BCC L93E3
	INC &B7
	BCS L93E3
ELSE
	JSR NextEntry	; Step to next entry
	BNE L93E9	; Not end of directory, loop back
ENDIF

.L940C LDA &C22B-WS
       CMP #&04
       BEQ L9423
       LDA #&86
       JSR &FFF4	;; Read POS/VPOS
       TXA		;; Check POS
       BNE L9420	;; POS>0, skip past
       LDA #&0B		;; POS=0, do VDU 11 to adjust print position
IF TARGETOS>2
	JSR LA03C
ELSE
	JSR OSWRCH
ENDIF      
.L9420
IF TARGETOS>2
	JSR LA03A	;; Print final newline
ELSE
	JSR OSNEWL
ENDIF
.L9423 JMP L89D8

IF (L9423 AND &FF)<&F0
.L9426 EQUB <L942A, <L942E, <L9432, <L9436
.L942A EQUS "Off "
.L942E EQUS "Load"
.L9432 EQUS "Run "
.L9436 EQUS "Exec"
ELSE
.L942A EQUS "Off "
.L942E EQUS "Load"
.L9432 EQUS "Run "
.L9436 EQUS "Exec"
.L9426 EQUB <L942A, <L942E, <L9432, <L9436
ENDIF
IF (L942A AND &FF00)<>(L9436 AND &FF00)
;	ERROR "Option strings run over page boundary"
ENDIF
;;
;; FSC 9 - *EX
;; =============
IF OPTIMISE>=6
.CatOrEx
	BEQ L93DB	; = &00 -> do CAT
	BNE L943D	; <>&00 -> do EX
ENDIF
.L943A	JSR L9478
.L943D	JSR L9331	; Print catalogue header
.L9440
IF USE65C12
	LDA (&B6)	; Check first byte of directory entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Check first byte of directory entry
ENDIF
	BEQ L9423	; &00 - end of directory
.L9446	JSR L9508	; Print info for this entry
IF OPTIMISE<2
	CLC		; Step to next entry
	LDA &B6		; &B6/7=&B6/7+26
	ADC #&1A
	STA &B6
	BCC L9440
	INC &B7
IF USE6502
	BCS L9440
ELSE
	BRA L9440
ENDIF
ELSE
	JSR NextEntry	; Step to next entry
IF USE65C12
	BRA L9440	; Loop back
ELSE
	JMP L9440	; Loop back
ENDIF
ENDIF

.L9456 LDY #&00		; Point to first character, prepare Y=0 for later
       LDA (&B4),Y	; Get first character of filename
       AND #&7F
       CMP #&5E		; '^' - parent
       BNE L946A
       LDA #&C0		; Point &B6/7 to &C8C0
       STA &B6
       LDA #&C8-WS/256
       STA &B7
       BNE L9476
.L946A CMP #&40		; '@' - current directory
       BNE L9477	; Exit with NE, not '^' or '@'
       LDA #&FE		; Point &B6/7 to &C2FE
       STA &B6
       LDA #&C2-WS/256
       STA &B7
.L9476 TYA		; Exit with A=&00, EQ for '^' or '@'
.L9477 RTS		; Exit with Y=0, EQ if '^' or '@' found
;;
.L9478 LDY #&00		; Caller may need this
       LDA (&B4),Y	; Get first character of filename
       CMP #&21
       BCS L9486
       LDX &C317-WS	; Get current drive
       INX              ; If &FF, no directory loaded
       BNE L9477
.L9486 JSR L8875
       BNE L9499
.L948B LDY #&03
       LDA (&B6),Y	; Check 'D' bit
       BMI L949E	; Jump if directory
       JSR L8964
       BEQ L948B
.L9496 JMP L8BE2        ; Jump to 'Not found' error
;;
.L9499 JSR L9456
       BNE L9496
.L949E LDY &C22E-WS
       INY
       BNE L94AF
       LDY #&02
.L94A6 LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L94A6
.L94AF 
IF OPTIMISE<5
	LDX #&0A
.L94B1	LDA L883C,X
	STA &C215-WS,X
	DEX
	BPL L94B1
ELSE
	JSR RootSector
ENDIF
       LDX #&02
       LDY #&16
.L94BE LDA (&B6),Y
       STA &C21B-WS,X
       STA &C2FE-WS,Y
       INY
       DEX
       BPL L94BE
       LDA &B7
       CMP #>L94D3	;; Is it fake '$' entry?
       BEQ L9507	;; Yes, exit
       JMP L82AA	;; No, load FSM and root
;;
;; Fake entry for '$'
;; ==================
.L94D3 EQUB &A4
       EQUB &0D
       EQUB &8D
       EQUB &8D
       EQUB &0D
       EQUB &0D
       EQUB &0D
       EQUB &0D
       EQUB &0D
       EQUB &0D
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &05
       EQUB &00
       EQUB &00
       EQUB &02
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00
;;
;; FSC 10 - *INFO
;; ==============
.L94EE JSR L8FE8        ;; Search for object
       BEQ L94F6	;; Object not found
       JMP L8BD3        ;; Error 'File not found' or 'Bad name'
;;
.L94F6 JSR L9508        ;; Display full info on this entry
       JSR L8964
       BEQ L94F6	;; Jump back to display more
       JMP L89D8

;; Display file info if *OPT1 set
.L9501 LDA &CD		;; Get ADFS status byte
       AND #&04		;; Check *OPT1 setting
       BNE L9508	;; *OPT1,1 - display file info
.L9507 RTS

; *INFO - Print full info on an entry
; -----------------------------------
.L9508 JSR L92E5        ;; Print filename
IF TARGETOS>2
	JSR LA03C	;; Print another space
ELSE
	JSR OSWRCH
ENDIF
;
IF NOT(FULL_INFO)
       LDY #&04
       LDA (&B6),Y      ;; Get 'E' bit
       BMI L9543        ;; If 'E' set, jump to finish
       DEY
       LDA (&B6),Y      ;; Get 'D' bit
       ROL A            ;; Rotate into Carry
       LDX #&0A         ;; X=10, Y=13
       LDY #&0D
       BCC L9522        ;; Jump if file
       LDX #&17         ;; X=23, Y=24 if directory
       LDY #&18         ;; Just print sector start
ENDIF
;
IF FULL_INFO AND NOT(TRIM_REDUNDANT)
       JMP L951E
       EQUB 0,0,0,0,0,0,0
       EQUB 0,0,0,0,0,0
.L951E LDX #&0A         ;; X=display column 10
       LDY #&0D         ;; Y=offset to top byte of load address
ENDIF
;
IF FULL_INFO AND TRIM_REDUNDANT
       LDX #&0A         ;; X=display column 10
       LDY #&0D         ;; Y=offset to top byte of load address
ENDIF
.L9522 CPX #&16
       BEQ L952B        ;; Finish at display column 22
       LDA (&B6),Y	;; Get load/exec/len/sec byte
       JSR L9322	;; Print it
.L952B TXA
       AND #&03
       CMP #&01
       BNE L953D
       JSR LA036        ;; Print a space
       JSR LA036        ;; Print a space
       TXA
       CLC
       ADC #&05
       TAY
.L953D DEY
       INX
       CPX #&1A
       BNE L9522
.L9543
IF TARGETOS>2
	JMP LA03A	;; Print newline
ELSE
	JMP OSNEWL
ENDIF
;;
.L9546 JSR L9486
       LDY #&09
.L954B LDA &C8CC-WS,Y
       STA &C300-WS,Y
       DEY
       BPL L954B
       LDA &C22F-WS
       CMP #&FF
       BNE L955E
       LDA &C317-WS
.L955E STA &C31F-WS
       LDY #&02
.L9563 LDA &C22C-WS,Y
       STA &C31C-WS,Y
       DEY
       BPL L9563
       LDA #&FF
       STA &C22E-WS
       STA &C22F-WS
       JMP L89D8
;;
.L9577 LDA #&FF
       LDY #&00
       JSR LA97A
       LDX #&0F
.L9580 LDA L9639,X	; Copy an OSFILE control block to workspace
       STA &C242-WS,X
       DEX
       BPL L9580
       LDA &B4		;; &C240/1=filename pointer
       STA &C240-WS
       LDA &B5
       STA &C241-WS
IF OPTIMISE<2
	LDA #&40	; &B8/9=>&C240
	STA &B8
	LDA #&C2-WS/256
	STA &B9
ELSE
	JSR PointToCtrl	; &B8/9=>&C240, control block in workspace
ENDIF
       JSR L8DFE
       LDY #&09
       LDA &C237-WS
       ORA &C238-WS
       ORA &C239-WS
       BEQ L95BE
.L95AB JSR L836B
       EQUB &C4         ;; ERR=196
       EQUS "Already exists"
       EQUB &00

IF OPTIMISE>=2
.PointToCtrl
	LDA #&40	; Point &B8/9=>&C240, control block in workspace
	STA &B8
	LDA #&C2
	STA &B9
	RTS
ENDIF

.L95BE LDA (&B4),Y	;; Get filename character
       AND #&7F
       CMP #&22
       BEQ L95CA
       CMP #&21
       BCS L95CC
.L95CA LDA #&0D
.L95CC STA (&B6),Y
       DEY
       BPL L95BE
       JSR L8F5D
       LDY #&03		;; Point to 'D' bit
.L95D6
IF OPTIMISE<2
	LDA (&B6),Y	; Set attribute bit
	ORA #&80
	STA (&B6),Y
ELSE
	JSR SetAttr	; Set attribute bit
ENDIF
	DEY
	CPY #&01
	BNE L95D6
	DEY
IF OPTIMISE<2
	LDA (&B6),Y	; Set attribute bit
	ORA #&80
	STA (&B6),Y
ELSE
	JSR SetAttr	; Set attribute bit
ENDIF
	LDA #&00
	TAX
	TAY
.L95EC STA &CA00-WS,X	; Use random access buffers to create a new directory
       STA &C900-WS,X	; Blank out the directory
       STA &CB00-WS,X
       STA &CC00-WS,X
       STA &CD00-WS,X
       INX
       BNE L95EC
       LDX #&04
.L9600 LDA L84DC,X	; Copy 'Hugo' string into directory
       STA &C900-WS,X
       STA &CDFA-WS,X
       LDA &C314-WS,X
       STA &CDD6-WS,X
       DEX
       BPL L9600
       LDX #&00
.L9614 LDA (&B4),Y	; Copy directory name into new directory
       AND #&7F
       CMP #&22
       BEQ L9620
       CMP #&21
       BCS L9622
.L9620 LDA #&0D
.L9622 STA &CDD9-WS,X
       STA &CDCC-WS,X
       INY
       INX
       CPX #&0A
       BNE L9614
       LDA #&0D
       STA &CDD9-WS,X
       JSR L8A42	; Save the parent directory
       JMP L8F8B	; Create the new directory

; Control block to create a directory
; -----------------------------------
; Saves block of memory, then munges access bit to make it into a directory
;
.L9639 EQUB &00		; Load=&00000000
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00		; Exec=&00000000
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &00		; Start=&FFFFC900
       EQUB &C9-WS/256
       EQUB &FF
       EQUB &FF
       EQUB &00		; End=&FFFFCE00
       EQUB &CE-WS/256
       EQUB &FF
       EQUB &FF
;;
.L9649 LDA &C22F-WS
       CMP &C317-WS
       BEQ L9654
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
       BNE L966C
.L9654 LDY #&02
.L9656 LDA &C2A2-WS,Y
       CMP &C22C-WS,Y
       BNE L966C
       DEY
       BPL L9656
       LDY #&02
.L9663 LDA &C2A8-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L9663
.L966C LDA &C31B-WS
       CMP &C317-WS
       BNE L968C
       LDY #&02
.L9676 LDA &C2A2-WS,Y
       CMP &C318-WS,Y
       BNE L968C
       DEY
       BPL L9676
       LDY #&02
.L9683 LDA &C2A8-WS,Y
       STA &C318-WS,Y
       DEY
       BPL L9683
.L968C LDA &C31F-WS
       CMP &C317-WS
       BNE L96AC
       LDY #&02
.L9696 LDA &C2A2-WS,Y
       CMP &C31C-WS,Y
       BNE L96AC
       DEY
       BPL L9696
       LDY #&02
.L96A3 LDA &C2A8-WS,Y
       STA &C31C-WS,Y
       DEY
       BPL L96A3
.L96AC LDA &CD
       AND #&08
       BNE L96B8
       JSR L8F91
       JSR LA992
.L96B8 LDA &C2A7-WS
       ORA &C2A6-WS
       ORA &C2A5-WS
       BNE L96C4
       RTS
;;
.L96C4 LDA &C2A7-WS
       ORA &C2A6-WS
       BNE L96D4
       LDA &C2A5-WS
       CMP &C261-WS
       BCC L96D7
.L96D4 LDA &C261-WS
.L96D7 STA &C21E-WS
       LDA &C260-WS
       STA &C217-WS
       LDX #&00
       STX &C216-WS
       DEX
       STX &C218-WS
       STX &C219-WS
.L96EC SEC
       LDA &C2A5-WS
       SBC &C261-WS
       STA &C2A5-WS
       LDA &C2A6-WS
       SBC #&00
       STA &C2A6-WS
       LDA &C2A7-WS
       SBC #&00
       STA &C2A7-WS
       BCS L9711
       LDA &C2A5-WS
       ADC &C261-WS
       STA &C21E-WS
.L9711 LDA #&08
       STA &C21A-WS
       LDA &C2A2-WS
       STA &C21D-WS
       LDA &C2A3-WS
       STA &C21C-WS
       LDA &C2A4-WS
       STA &C21B-WS
       JSR L82AA
       LDA #&0A
       STA &C21A-WS
       LDA &C2A8-WS
       STA &C21D-WS
       LDA &C2A9-WS
       STA &C21C-WS
       LDA &C2AA-WS
       STA &C21B-WS
       JSR L82AA
       LDA &C2A5-WS
       ORA &C2A6-WS
       ORA &C2A7-WS
       BEQ L9783
       LDA &C21E-WS
       CMP &C261-WS
       BNE L9783
       CLC
       LDA &C2A2-WS
       ADC &C261-WS
       STA &C2A2-WS
       BCC L976C
       INC &C2A3-WS
       BNE L976C
       INC &C2A4-WS
.L976C CLC
       LDA &C2A8-WS
       ADC &C261-WS
       STA &C2A8-WS
       BCC L9780
       INC &C2A9-WS
       BNE L9780
       INC &C2AA-WS
.L9780 JMP L96EC
;;
.L9783 LDA &CD		;; Check ADFS status byte
       AND #&08		;; Check bit 3
       BEQ L978A	;; If clear, do something
       RTS
;;
.L978A	LDA #&C4-WS/256
	STA &C217-WS
	LDA #&08	; Change action to 'Read'
IF OPTIMISE<6
	STA &C21A-WS
	LDA &C314-WS
	STA &C21D-WS
	LDA &C315-WS
	STA &C21C-WS
	LDA &C316-WS
	STA &C21B-WS
ELSE
	JSR SectorToControl
ENDIF
	LDA #&05
	STA &C21E-WS
	JMP L82AE

.L97AE
IF USE65C12
       STZ &C2AB-WS
       STZ &C2AC-WS
       STZ &C2AD-WS
ELSE
       LDA #&00
       STA &C2AB-WS
       STA &C2AC-WS
       STA &C2AD-WS
ENDIF
.L97B9 LDA #&FF
       STA &C2A2-WS
       STA &C2A3-WS
       STA &C2A4-WS
       JSR L93CC
.L97C7
IF USE65C12
	LDA (&B6)	; Get first byte of directory entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Get first byte of directory entry
ENDIF
	BNE L97DC	; Not &00, not end of directory
.L97CD LDA &C2A2-WS
       AND &C2A3-WS
       AND &C2A4-WS
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
       BNE L981E
       JMP L8F91
;;
.L97DC LDY #&16
       LDX #&02
       SEC
.L97E1 LDA &C295-WS,Y
       SBC (&B6),Y
       INY
       DEX
       BPL L97E1
       BCS L9811
       LDY #&16
       LDX #&02
       SEC
.L97F1 LDA &C28C-WS,Y
       SBC (&B6),Y
       INY
       DEX
       BPL L97F1
       BCC L9811
       LDY #&16
       LDX #&02
.L9800 LDA (&B6),Y
       STA &C28C-WS,Y
       INY
       DEX
       BPL L9800
       LDA &B6
       STA &B4
       LDA &B7
       STA &B5
.L9811
IF OPTIMISE<2
	LDA &B6		;; Step to next entry
	CLC		;; &B6/7=&B6/7+26
	ADC #&1A
	STA &B6
	BCC L97C7
	INC &B7
	BCS L97C7
ELSE
	JSR NextEntry	; Step to next entry
IF USE65C12
	BRA L97C7	; Loop back
ELSE
	JMP L97C7	; Loop back
ENDIF
ENDIF
.L981E LDA &B4
       STA &B6
       LDA &B5
       STA &B7
       LDY #&02
.L9828 LDA &C2A2-WS,Y
       STA &C2AB-WS,Y
       DEY
       BPL L9828
       LDX #&00
       STX &B2
.L9835 CPX &C1FE-WS
       BCC L983D
       JMP L97B9
;;
.L983D INX
       INX
       INX
       STX &B2
       LDY #&02
.L9844 DEX
       LDA &C000-WS,X
       CMP &C2A2-WS,Y
       BCS L9851
       LDX &B2
IF USE6502
	BNE L9835
ELSE
	BRA L9835
ENDIF
;;
.L9851 BNE L9856
       DEY
       BPL L9844
.L9856 LDX &B2
       CPX #&06
       BCC L986E
       LDY #&00
       CLC
       PHP
.L9860 PLP
       LDA &BFFA-WS,X
       ADC &C0FA-WS,X
       PHP
       CMP &C2A2-WS,Y
       BEQ L9871
       PLP
.L986E JMP L97B9
;;
.L9871 INX
       INY
       CPY #&03
       BNE L9860
       PLP
       LDX #&02
       LDY #&12
       LDA (&B6),Y
       CMP #&01
.L9880 INY
       LDA (&B6),Y
       ADC #&00
       STA &C292-WS,Y
       STA &C22A-WS,Y
       STA &C224-WS,Y
       LDA &C2A2-WS,X
       STA &C234-WS,X
       DEX
       BPL L9880
       JSR L84E1
       JSR L865B
       LDX #&02
       LDY #&18
.L98A1 LDA &C23A-WS,X
       STA (&B6),Y
       STA &C2A8-WS,X
       DEY
       DEX
       BPL L98A1
       JSR L9649
       JMP L97AE
;;
.L98B3 LDA #&00
       STA &C0
       STA &C253-WS
       STA &C254-WS
       LDA #&02
       STA &C252-WS
       LDA #&CD-WS/256
       STA &C1
       LDA #<L9941
       STA &B4
       LDA #>L9941
       STA &B5
.L98CE JSR L9486
       LDY #&02
.L98D3 LDA &C252-WS,Y
       STA &C8D6-WS,Y
       DEY
       BPL L98D3
       JSR L97AE
       JSR L93CC
.L98E2
IF USE65C12
	LDA (&B6)	; Check first byte of directory entry
ELSE
	LDY #&00
	LDA (&B6),Y	; Check first byte of directory entry
ENDIF
	BEQ L9913	; &00 - end of directory
.L98E8 LDY #&03
       LDA (&B6),Y	;; Check 'D' bit
       BPL L9930	;; Not a directory
       LDA &C0
       CMP #&FE
       BEQ L9913
       LDY #&00
       LDA &B6
       STA &B4
       STA (&C0),Y
       INC &C0
       LDA &B7
       STA &B5
       STA (&C0),Y
       INC &C0
       LDX #&02
.L9908 LDA &C314-WS,X
       STA &C252-WS,X
       DEX
       BPL L9908
       BMI L98CE
.L9913 LDA &C0
       BEQ L993D
       LDA #<L9940
       STA &B4
       LDA #>L9940
       STA &B5
       JSR L9486
       LDY #&00
       DEC &C0
       LDA (&C0),Y
       STA &B7
       DEC &C0
       LDA (&C0),Y
       STA &B6
.L9930
IF OPTIMISE<2
	CLC		; Step to next entry
	LDA &B6		; &B6/7=&B6/7+26
	ADC #&1A
	STA &B6
	BCC L98E2
	INC &B7
IF USE6502
	BCS L98E2
ELSE
	BRA L98E2
ENDIF
ELSE
	JSR NextEntry
IF USE65C12
	BRA L98E2	; Loop back
ELSE
	JMP L98E2	; Loop back
ENDIF
ENDIF
.L993D JMP L89D8
;
.L9940 EQUS "^"		;; Path for *BACK
.L9941 EQUB 13
;;
;; *ACCESS
;; =======
.L9942 JSR L8FE8        ;; Search for object
       BEQ L9956        ;; Jump forward if found
       JMP L8BD3        ;; Jump to 'Not found'/'Bad name'
;;
.L994A LDY #&02         ;; Clear existing LWR bits
.L994C LDA (&B6),Y	;; Clear access bit
       AND #&7F
       STA (&B6),Y
       DEY
       BPL L994C
       RTS
;;
.L9956 JSR L994A        ;; Clear existing LWR bits, preserve ED bits
       LDY #&04
       LDA (&B6),Y	;; Check 'E' bit
IF FULL_ACCESS
;       BMI L999E        ;; Jump if 'E' file
;       DEY
        JSR L999E
ELSE
       BMI L996A        ;; Jump if 'E' file
       DEY
ENDIF
       LDA (&B6),Y      ;; Get 'D' bit
       AND #&80
IF USE65C12
       ORA (&B6)	; Copy 'D' bit into 'R' bit
       STA (&B6)	; Forces dirs to always have 'R'
ELSE
       LDY #&00
       ORA (&B6),Y	; Copy 'D' bit into 'R' bit
       STA (&B6),Y	; Forces dirs to always have 'R'
ENDIF

.L996A STA &C22B-WS	;; Store 'E' or 'D'+'R' bit
       LDY #&00         ;; Step past filename
.L996F LDA (&B4),Y	;; Get filename character
       CMP #&20
       BCC L99C0
       BEQ L997E
       CMP #&22
       BEQ L997E
       INY
       BNE L996F
.L997E LDA (&B4),Y
       CMP #&20
       BCC L99C0
       BEQ L998A
       CMP #&22
       BNE L998D
.L998A INY
       BNE L997E
;;
.L998D LDA (&B4),Y      ;; Get access character
       AND #&DF         ;; Force to upper case
       BIT &C22B-WS     ;; Check 'E'/'D' flag
       BMI L99AA        ;; Jump past if already 'E' or 'D'
       CMP #&45		;; Is character 'E'?
       BNE L99AA        ;; Jump past if not setting 'E'
IF FULL_ACCESS
       LDX #4
       BNE L99CE
.L999E LDA (&B6),Y
       AND #&7F
       STA (&B6),Y
       DEY
       RTS
       EQUB 0,0,0,0
ELSE
       JSR L994A        ;; Clear all other bits
       LDY #&04		;; Point to 'E' bit
IF OPTIMISE<2
	LDA (&B6),Y	; Set 'E' attribute bit
	ORA #&80
	STA (&B6),Y
ELSE
	JSR SetAttr	; Set 'E' attribute bit
ENDIF
	STA &C22B-WS	; Set 'E/D has been used' flag
	BMI L99BD
ENDIF
;;
.L99AA LDX #&02         ;; Check if access character
.L99AC CMP L931D,X
       BEQ L99CE        ;; Matching character
       BIT &C22B-WS
       BMI L99B9        ;; If 'E/D used' only check for setting 'L'
       DEX
       BPL L99AC        ;; Otherwise check all access characters
.L99B9 CMP #&21
       BCC L99C0
.L99BD INY
       BNE L998D
.L99C0 JSR L9501
       JSR L8964
       BEQ L9956
       JSR L8F91
       JMP L89D8
;;
.L99CE
IF USE6502
	TYA
	PHA
ELSE
	PHY
ENDIF
       TXA
       TAY
IF OPTIMISE<2
       LDA (&B6),Y	; Set access bit
       ORA #&80
       STA (&B6),Y
ELSE
       JSR SetAttr	; Set access bit
ENDIF
IF USE6502
	PLA
	TAY
	BNE L99BD
ELSE
	PLY
	BRA L99BD
ENDIF

IF OPTIMISE>=2
.SetAttr
       LDA (&B6),Y	;; Set access bit
       ORA #&80
       STA (&B6),Y
       RTS
ENDIF

;;
.L99DA
IF TARGETOS>2
	JSR LA03A
ELSE
	JSR OSNEWL
ENDIF
       JSR L836B
       EQUB &92         ;; ERR=146
       EQUS "Aborted"
       EQUB &00
;;
.L99E9 LDA &B4		;; Save filename pointer
       PHA
       LDA &B5
       PHA
IF OPTIMISE<2
	LDA #&40	; &B8/9=>&C240
	STA &B8
	LDA #&C2-WS/256
	STA &B9
ELSE
	JSR PointToCtrl	; &B8/9=>&C240
ENDIF
       JSR L94EE
       PLA
       STA &B5
       PLA
       STA &B4
       JSR L92A8
IF OPTIMISE<1
	EQUS "Destroy ?", &A0
ELSE
	EQUS "Destroy?", &A0
ENDIF
       LDX #&03
.L9A0F JSR OSRDCH
       CMP #&20
       BCC L9A19
IF TARGETOS>2
	JSR LA03C
ELSE
	JSR OSASCI
ENDIF
.L9A19 AND #&DF		; Force to upper case
       CMP L84D8,X	; Compare with 'YES'
       BNE L99DA
       DEX
       BPL L9A0F
IF TARGETOS>2
	JSR LA03A
ELSE
	JSR OSNEWL
ENDIF
IF USE6502
	INX
	STX &C2D5-WS
ELSE
	STZ &C2D5-WS
ENDIF
.L9A29 LDA &B4
       PHA
       LDA &B5
       PHA
IF TARGETOS>2
       BIT &FF
       BPL L9A36
       JMP L82CC	;; Jump to give 'Escape' error
ENDIF
;;
.L9A36 JSR L8FE8
       BNE L9A47
       JSR L9131
       PLA
       STA &B5
       PLA
       STA &B4
IF USE65C12
       BRA L9A29
ELSE
       JMP L9A29
ENDIF
;;
.L9A47 PLA
       PLA
       JMP L89D8
;;
.L9A4C JMP (&021E)
;;
;;
;; Default context
;; ===============
.L9A4F EQUS &24         ;; csd="$"
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUS &24         ;; lib="$"
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &20
       EQUB &02         ;; csd=2
       EQUB &00
       EQUB &00
       EQUB &00
       EQUB &02         ;; lib=2
.L9A68 EQUB &00
       EQUB &00
       EQUB &00
       EQUB &02         ;; back=2


; Check if hard drive hardware present
; ====================================
; On entry: none
; On exit:  EQ  - hard drive present
;           NE  - no hard drive present
;           A,X,Y allowed to be corrupted
IF HD_MMC
.L9A6C	STZ mmcstate%	; mark the mmc system as un-initialized
	JMP initializeDriveTable
	; Returns EQ=Ok, NE=not present or no ADFS partitions
ENDIF
IF HD_IDE
.L9A6C LDX HDDBASE+7	;; &FF - absent, <>&FF - present
       INX              ;; &00 - absent, <>&00 - present
       BEQ DriveNotPresent
       LDA #0           ;; EQ - present
       RTS
.DriveNotPresent
       DEX              ;; NE - absent
       RTS
       EQUB 0,0,0,0,0,0,0,0
ENDIF
IF HD_SCSI
.L9A6C LDA #&5A
       JSR L9A75
       BNE L9A7E
       LDA #&A5
.L9A75 STA HDDBASE+0
IF USE6502
	LDX #&00
	STX HDDBASE+3
ELSE
	STZ HDDBASE+3
ENDIF
       CMP HDDBASE+0
.L9A7E RTS
ENDIF
;;
;;
IF TARGETOS>2
.L9A7F LDA #&A1         ;; Read CMOS
       LDX #&0B         ;; Location 11 - ADFS settings
       JSR &FFF4        ;; Read CMOS byte
       TYA              ;; Transfer CMOS byte to A
       RTS
;;
;; ADFS CMOS byte
;; --------------
;; b7    Floppy/Hard
;; b6    NoDir/Dir
;; b5    (Caps)
;; b4    (NoCaps)
;; b3    (ShCaps)
;; b2-b0 FDrive
;;
;;
.L9A88 LDA #&FD
       JSR L84C4        ;; Read BREAK type
       TXA
       RTS
ENDIF
;;
;; Boot command offset bytes
;; -------------------------
.L9A8F EQUB <L9A92      ;; Option 1 at L9A92
       EQUB <L9A94      ;; Option 2 at L9A94
       EQUB <L9A9C      ;; Option 3 at L9A9C
;;
;; Boot commands - these must be within the same page
;; --------------------------------------------------
IF (L9A8F AND &FF)>&F8
	EQUS "PADX"
ENDIF
.L9A92 EQUS "L."        	;; Start of *Load option
.L9A94 EQUS "$.!BOOT"   	;; *Run option and end of *Load option
       EQUB &0D
.L9A9C
IF TARGETOS>2
	EQUS "E.-ADFS-$.!BOOT"	;; *Exec option
ELSE
	EQUS "E.$.!BOOT"	;; *Exec option
ENDIF
       EQUB &0D
IF (L9A92 AND &FF00)<>(L9A9C AND &FF00)
;	ERROR "Boot strings run over page boundary"
ENDIF
;;
;;
;; SERVICE CALL HANDLERS
;; =====================
;;
;; The following tables hold addresses pushed onto the stack to call
;; service routines. Consequently, they are one byte less than the
;; actual routine addresses as the RTS opcode increments the address
;; popped from the stack
;;
;; Low service call routines address-1 low bytes
;; ---------------------------------------------
.L9AAC
IF TARGETOS>2
	EQUB <(L9AD5-1)		; Serv0 - L9AD5 - Null
	EQUB <(L9AD5-1)		; Serv1 - L9AD5 - Null
ELSE
	EQUB <(L9ABB-1)		; Serv0 - L9AD5 - Null
	EQUB <(SERV1-1)		; Serv1 - L9AD5 - Null
ENDIF
       EQUB <(L9AFF-1)		; Serv2 - L9AFF - Low w/s
       EQUB <(L9B54-1)		; Serv3 - L9B54 - Boot FS
       EQUB <(L9D23-1)		; Serv4 - L9D23 - Commands
       EQUB <(LAB89-1)		; Serv5 - LAB89 - Interrupt
IF TARGETOS>2
       EQUB <(L9AD5-1)		; Serv6 - L9AD5 - Null
       EQUB <(L9AD5-1)		; Serv7 - L9AD5 - Null
ELSE
       EQUB <(L9ABB-1)		; Serv6 - L9AD5 - Null
       EQUB <(L9ABB-1)		; Serv7 - L9AD5 - Null
ENDIF
       EQUB <(L9D5E-1)		; Serv8 - L9D5E - Osword
       EQUB <(L9E0D-1)		; Serv9 - L9E0D - Help
;;
;; Low service call routines address-1 high bytes
;; ----------------------------------------------
.L9AB6
IF TARGETOS>2
	EQUB >(L9AD5-1)
	EQUB >(L9AD5-1)
ELSE
	EQUB >(L9ABB-1)
	EQUB >(SERV1-1)
ENDIF
       EQUB >(L9AFF-1)
       EQUB >(L9B54-1)
       EQUB >(L9D23-1)
       EQUB >(LAB89-1)
IF TARGETOS>2
       EQUB >(L9AD5-1)
       EQUB >(L9AD5-1)
ELSE
       EQUB >(L9ABB-1)
       EQUB >(L9ABB-1)
ENDIF
       EQUB >(L9D5E-1)
       EQUB >(L9E0D-1)
;;
IF TARGETOS>2
;; High service call routines address-1 low bytes
;; ----------------------------------------------
.L9AC0 EQUB <(L9CD9-1)		; Serv21 - L9CD9 - High abs
       EQUB <(L9CE0-1)		; Serv22 - L9CE0 - High w/s
       EQUB <(L9AD5-1)		; Serv23 - L9AD5 - Null
       EQUB <(L9CE8-1)		; Serv24 - L9CE8 - Hazel count
       EQUB <(L9CEA-1)		; Serv25 - L9CEA - FS Info
       EQUB <(L9D05-1)		; Serv26 - L9D05 - *SHUT
       EQUB <(L9AD5-1)		; Serv27 - L9AD5 - Null
;;
;; High service call routines address-1 high bytes
;; -----------------------------------------------
.L9AC7 EQUB >(L9CD9-1)
       EQUB >(L9CE0-1)
       EQUB >(L9AD5-1)
       EQUB >(L9CE8-1)
       EQUB >(L9CEA-1)
       EQUB >(L9D05-1)
       EQUB >(L9AD5-1)
ENDIF
;;
;; SERVICE CALL HANDLER
;; ====================
;;
.L9ACE
IF TARGETOS>2
	BIT &0DF0,X      ;; Check ROM w/s byte
	BPL L9AD6        ;; &00-&7F -> Check bit6
	BVS L9AD8        ;; &C0-&FF -> ROM enabled
;;
;; Service quit - jump here with calls not used
;; --------------------------------------------
.L9AD5 RTS              ;; &80-&BF -> ROM disabled
.L9AD6 BVS L9AD5        ;; &40-&7F -> ROM disabled
;;
;; Workspace is allowed to be at &00xx-&3Fxx or &C0xx-&FFxx. If the
;; ROM workspace byte is set to %01xxxxxx or %10xxxxxx, implying
;; workspace somewhere in &40xx-&BFxx, then the ROM is disabled.
;;
.L9AD8 CMP #&12         ;; Select filing system?
       BEQ L9B4C        ;; Jump to check FS
       CMP #&0A         ;; Service call 10 or higher?
       BCS L9AED        ;; Jump forward with higher calls
ELSE
PHA                  :\ 9AA6 48          H
CMP #&01             :\ 9AA7 C9 01       I.
BNE L9AB3            :\ 9AA9 D0 08       P.
.L9AAB
LDA &0DF0,X          :\ 9AAB BD F0 0D    =p.
AND #&BF             :\ 9AAE 29 BF       )?
STA &0DF0,X          :\ 9AB0 9D F0 0D    .p.
.L9AB3
LDA &0DF0,X          :\ 9AB3 BD F0 0D    =p.
CMP #&40             :\ 9AB6 C9 40       I@
BCC L9ABC            :\ 9AB8 90 02       ..
PLA                  :\ 9ABA 68          h
.L9ABB
RTS                  :\ 9ABB 60          `
.L9ABC
PLA                  :\ 9ABC 68          h
CMP #&12             :\ 9ABD C9 12       I.
BNE L9AC4            :\ 9ABF D0 03       P.
JMP L9B4A            :\ 9AC1 4C 48 9B    LH.
.L9AC4
CMP #&0A             :\ 9AC4 C9 0A       I.
BCS L9ABB            :\ 9AC6 B0 F3       0s
ENDIF
;
       TAX              ;; Pass service number into X
       LDA L9AB6,X      ;; Index into address table
       PHA              ;; Push service routine address
       LDA L9AAC,X      ;; onto stack
.L9AE8 PHA
       TXA              ;; Pass service number back into A
       LDX &F4          ;; Get ROM number back into X
       RTS              ;; Jump to service routine
;;
IF TARGETOS>2
;; Service calls &21 to &27
;; ------------------------
.L9AED CMP #&21         ;; Check against the lowest value
       BCC L9AD5        ;; Quit with calls <&21
       CMP #&28
       BCS L9AD5        ;; Quit with calls >&27
       TAX              ;; Pass service call into X
       LDA L9AC7-&21,X  ;; Index into address table
       PHA              ;; Push service routine address
       LDA L9AC0-&21,X  ;; onto stack
       BRA L9AE8        ;; Jump back to jump to service routine
ENDIF
;;
IF TARGETOS<3
.SERV1
.L9AD5                                        ; extra code
JSR LBA11            :\ 9AD5 20 11 BA     .:  ; Test for FDD
INX                  :\ 9AD8 E8          h    
BPL L9AD5            :\ 9AD9 10 FA       .z   
BCC L9AEC            :\ 9ADB 90 0F       ..   
JSR L9A6C            :\ 9ADD 20 66 9A     f.  ; Test for HDD
BEQ L9AEC            :\ 9AE0 F0 0A       p.   
LDA #&40             :\ 9AE2 A9 40       )@   ; No FDD, no HDD
LDX &F4              :\ 9AE4 A6 F4       &t
STA &0DF0,X          :\ 9AE6 9D F0 0D    .p.
LDA #&01             :\ 9AE9 A9 01       ).
RTS                  :\ 9AEB 60          `
 
.L9AEC
LDA #&01             :\ 9AEC A9 01       ).
LDX &F4              :\ 9AEE A6 F4       &t
CPY #&CE-WS/256      :\ 9AF0 C0 1C       @.
BCS L9AF6            :\ 9AF2 B0 02       0.
LDY #&CE-WS/256      :\ 9AF4 A0 1C        .
.L9AF6
RTS                  :\ 9AF6 60          `
ENDIF
;;
;; Serv2 - Low workspace claim
;; ===========================
;; If insufficient workspace was available in high memory, ADFS claims
;; a page of workspace from low memory. ADFS also does some initialisation
;; on this call.
;;
.L9AFF
IF TARGETOS>2
       LDA &0DF0,X      ;; Get workspace pointer
       CMP #&DC         ;; Is it set to <&DC00?
       BCC L9B0A        ;; Use existing value if it is
       TYA
       STA &0DF0,X      ;; Use low workspace
.L9B0A PHY              ;; Save current pointer
IF PRESERVE_CONTEXT
       JSR ReadBreak
ELSE
       JSR L9A88        ;; Read BREAK type
ENDIF
ELSE
       TYA
       STA &0DF0,X      ;; Use low workspace
       PHA
IF PRESERVE_CONTEXT
       JSR ReadBreak
ELSE
       LDA &028D	;; Read BREAK type
ENDIF
ENDIF
;;
;; Now do some initialisation. Look for a hard drive.
;;
       BEQ L9B3B        ;; Soft BREAK, jump ahead
       JSR LA744        ;; Find workspace
       TAY              ;; Y=0
.L9B14 LDA L9A4F,Y      ;; Initialise workspace
       CPY #&1D         ;; First 29 bytes set to dir="$",
       BCC L9B1D        ;; lib="$", csd=2, lib=2, back=2.
       LDA #&00         ;; Rest of workspace set to zero
.L9B1D STA (&BA),Y      ;; Store byte into workspace
       INY
       BNE L9B14        ;; Loop for all workspace
IF TARGETOS>2
       JSR L9A6C        ;; Check if hard drive present
       BNE L9B38        ;; Not present, jump ahead
       JSR L9A7F        ;; Read Config HARD/FLOPPY setting
       AND #&80         ;; Keep bit 7
       LDY #&17
       STA (&BA),Y      ;; Set w/s byte &17
       LDY #&1B
       STA (&BA),Y      ;; Set w/s byte &1B
       LDY #&1F
       STA (&BA),Y      ;; Set w/s byte &1F
ENDIF
.L9B38 JSR LA761        ;; Set workspace checksum
.L9B3B
IF TARGETOS>2
	JSR LA767        ;; Check workspace checksum
	PLY              ;; Get pointer back
	LDX &F4          ;; Get ROM number back into X
	BIT &0DF0,X      ;; Check w/s pointer
	BMI L9B47        ;; Exit if using high workspace
	INY              ;; Claim one page of low workspace
.L9B47	LDA #&02         ;; Restore A to &02
ELSE
JSR LA750		;; Check workspace checksum
CMP (&BA),Y          :\ 9B19 D1 BA       Q:   |
BEQ L9B23            :\ 9B1B F0 06       p.   |
TYA                  :\ 9B1D 98          .    |
STA &0DF0,X          :\ 9B1E 9D F0 0D    .p.  |
BNE L9B40            :\ 9B21 D0 1D       P.   |
.L9B23
INY                  :\ 9B23 C8          H
LDA (&BA),Y          :\ 9B24 B1 BA       1:
CMP #&FF             :\ 9B26 C9 FF       I.
BNE L9B32            :\ 9B28 D0 08       P.
ROR &CD              :\ 9B2A 66 CD       fM
CLC                  :\ 9B2C 18          .
ROL &CD              :\ 9B2D 26 CD       &M
JSR LA96D            :\ 9B2F 20 3F A9     ?)
.L9B32
LDX #&00             :\ 9B32 A2 00       ".
LDA #&15             :\ 9B34 A9 15       ).
JSR OSBYTE           :\ 9B36 20 F4 FF     t. clear input buffers
LDA #&8A             :\ 9B39 A9 8A       ).
LDY #&CA             :\ 9B3B A0 CA        J
JSR OSBYTE           :\ 9B3D 20 F4 FF     t. put f10 into kbd buffer
.L9B40
PLA                  :\ 9B40 68          h
TAY                  :\ 9B41 A8          (
LDX &F4              :\ 9B42 A6 F4       &t
INY                  :\ 9B44 C8          H
LDA #&02             :\ 9B45 A9 02       ).
ENDIF
.L9B49 RTS
;;
;;
;; Select ADFS
;; ===========
.L9B4A
IF TARGETOS>2
	LDY #&08         ;; Y=8 to select ADFS
ENDIF
;;
;;
;; Serv12 - Select filing system
;; =============================
.L9B4C CPY #&08
       BNE L9B49        ;; No, quit
.L9B50
IF USE6502
	TYA
	PHA
	PHA
	BNE L9B94
ELSE
       PHY
       PHY
       BRA L9B94
ENDIF
;;
;;
;; Serv3 - Boot filing system
;; ==========================
.L9B54
IF USE65C12
       PHY
ELSE
       TYA
       PHA              ;; Save Boot flag
ENDIF
       LDA #&7A
       JSR OSBYTE       ;; Scan keyboard
       INX              ;; No key pressed?
IF TARGETOS>2
       BEQ L9B74        ;; Yes, jump to select FS
ELSE
BNE L9B67            :\ 9B59 D0 0C       P.
JSR L9A6C            :\ 9B5B 20 66 9A     f.  | test for HDD
BEQ L9B74            :\ 9B5E F0 1E       p.
IF PRESERVE_CONTEXT
       JSR ReadBreak
ELSE
       LDA &028D	;; Read BREAK type
ENDIF
BEQ L9B74            :\ 9B63 F0 19       p.
LDX #&44             :\ 9B65 A2 44       "D
.L9B67
ENDIF
       DEX
IF NOT(TRIM_REDUNDANT)
       CPX #&79         ;; '->' pressed?
       BEQ L9B74        ;; Yes
ENDIF
       CPX #&41         ;; 'A' pressed?
       BEQ L9B74        ;; Yes
       CPX #&43         ;; 'F' pressed?
       BEQ L9B72        ;; Yes, jump to select FS
IF USE65C12
       PLY
ELSE
       PLA
       TAY              ;; Restore Boot flag
ENDIF
       LDX &F4          ;; Restore ROM number
       LDA #&03         ;; Restore A=FSBoot
       RTS              ;; Return unclaimed
;;
.L9B72	PLA		;; Replace boot flag with 'F'-Break
IF USE6502
	TXA
	PHA		;; ...flag to prevent booting
ELSE
	PHX		;; ...flag to prevent booting
ENDIF
.L9B74 CLI              ;; Enable IRQs
IF USE6502
	TXA
	PHA		;; Save keycode
ELSE
	PHX		;; Save keycode
ENDIF
;;
;; Stack now holds:
;;   top-1: Key pressed, &FF=none, &41='A', &43='F', &79='->'
;;   top-2: Boot flag, &00=boot, <>&00=no boot
;;
IF TARGETOS>2
       JSR L9A7F        ;; Read CMOS settings
       ASL A            ;; Move NoDir/Dir into bit7
       BPL L9B85        ;; Jump forward with NoDir
IF PRESERVE_CONTEXT
       JSR ReadBreak
ELSE
       JSR L9A88        ;; Read BREAK type
ENDIF
       BEQ L9B85        ;; Jump forward if soft BREAK
       PLA              ;; With Hard BREAK and power on
       LDA #&43         ;; ...change key pressed to 'fadfs'
       PHA
ELSE
LDY #&00             :\ 9B81 A0 00        .   | subroutine
LDA #&78             :\ 9B83 A9 78       )x   |
JSR OSBYTE           :\ 9B85 20 F4 FF     t.  |
ENDIF
.L9B85 JSR L92A8        ;; Print FS banner
       EQUS "Acorn ADFS", &0D, &8D
;;
;; Select ADFS
;; ===========
;; Stack now holds:
;;   top-1: Key pressed, &FF=none or *adfs, &41='A', &43='F' or *fadfs or
;;                       Serv08+Dir+Hard/PowerBreak, &79='->', &00/&08=Serv12
;;   top-2: Boot flag, &00=boot, <>&00=no boot
;;
.L9B94 LDA #&06
       JSR L9A4C        ;; Tell current FS new FS taking over
IF TARGETOS<3
LDA #&8F             :\ 9B9C A9 8F       ).
LDX #&0A             :\ 9B9E A2 0A       ".
LDY #&FF             :\ 9BA0 A0 FF        .
JSR OSBYTE           :\ 9BA2 20 F4 FF     t.
ENDIF
       LDA #&10
       STA &C200-WS
IF TARGETOS>2
       STZ &C2D7-WS
       JSR L9A7F        ;; Get ADFS CMOS byte
       STA &C2D8-WS     ;; Store in workspace
ENDIF
       LDY #&0D         ;; Initialise vectors
.L9BA9 LDA L9CB6,Y
       STA &0212,Y
       DEY
       BPL L9BA9
       LDA #&A8
       JSR L84C4        ;; Find extended vector table
       STX &B4
       STY &B5
       LDY #&2F
       LDX #&14
.L9BBF LDA L9CC4,X      ;; Initialise extended vectors
       CMP #&FF
       BNE L9BC8
       LDA &F4
.L9BC8 STA (&B4),Y
       DEY
       DEX
       BPL L9BBF
       LDA #&8F
       LDX #&0F
       LDY #&FF
       JSR OSBYTE       ;; Claim Vectors
       JSR LBA57	;; Set a flag
       JSR LA767        ;; Check workspace checksum
IF USE6502
       LDX #&00
       STX &C208-WS
       STX &C20C-WS
       STX &C210-WS
       STX &C214-WS
       INX
       STX &C204-WS
ELSE
       STZ &C208-WS
       STZ &C20C-WS
       STZ &C210-WS
       STZ &C214-WS
       LDA #&01
       STA &C204-WS
ENDIF
       LDY #&FB         ;; Copy workspace to &C300
.L9BF0 LDA (&BA),Y
       STA &C300-WS,Y
       DEY
       BNE L9BF0        ;; Loop for 252 bytes
       LDA (&BA),Y      ;; Do zeroth byte
       STA &C300-WS,Y
       LDA &C320-WS	;; Get *OPT1 setting
       AND #&04
       STA &CD          ;; Put into &CD
       JSR LA7D4        ;; Check some settings
       JSR L9A6C        ;; Check if hard drive hardware present
       BNE L9C10        ;; No hard drive, jump forward
IF USE6502
       LDA &CD
       ORA #&20
       STA &CD          ;; Signal hard drive present
ELSE
       LDA #&20
       TSB &CD          ;; Signal hard drive present
ENDIF
.L9C10
IF TARGETOS<3
DEY                  :\ 9C16 88          .    |
TYA                  :\ 9C17 98          .
STA (&BA),Y          :\ 9C18 91 BA       .:
ENDIF
       PLA              ;; Get selection flag from stack
       CMP #&43         ;; '*fadfs'/F-Break type of selection?
       BNE L9C18        ;; No, jump to keep context
       JSR L849A        ;; Set context to &FFFFFFFF when *fadfs
.L9C18 LDY #&03         ;; Copy current context to backup context
.L9C1A LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL L9C1A
       JSR L89D8        ;; Get FSM and root from :0 if context<>-1
       LDX &C317-WS     ;; Get current drive
       INX              ;; If &FF, no directory loaded
       BEQ L9C7D        ;; No drive (eg *fadfs), jump ahead
       JSR LB4CD
IF PRESERVE_CONTEXT
       LDA &C31B-WS     ;; Lib not unset, jump ahead
       CMP #&FF
       BNE L9C7A
       LDA &CD          ;; If HD, look for $.Library
       AND #32
       BEQ L9C7A
       BNE L9C41
IF NOT(TRIM_REDUNDANT)
;       EQUB &41		; leftover bytes
;       EQUB &1B		; leftover bytes
;       EQUB &C3
;       BNE L9C7A        ; leftover bytes
       EQUB 0,0,0
ENDIF
ELSE
       LDA &C318-WS	;; Is LIB set to ":0.$"?
       CMP #&02
       BNE L9C7A
       LDA &C319-WS
       ORA &C31A-WS
       ORA &C31B-WS
       BNE L9C7A        ;; No, don't look for Library
ENDIF
.L9C41 LDA #<L9CAE
       STA &B4
       LDA #>L9CAE
       STA &B5          ; Point to ":0.LIB*"
       JSR L8FE8	; Search for it
       BNE L9C7A	; Not found, skip
.L9C4E LDY #&03
       LDA (&B6),Y	; Check 'D' bit
       BMI L9C5B	; Directory, set LIB to it
       JSR L8964	; Step to next entry
       BNE L9C7A	; No more 'LIB*' entries, skip
       BEQ L9C4E	; Loop back to see if this is a directory
.L9C5B LDX #&02
       LDY #&18
.L9C5F LDA (&B6),Y	; Copy this entry's SECT to LIB
       STA &C318-WS,X
       DEY
       DEX
       BPL L9C5F
       LDA &C317-WS
       STA &C31B-WS
       LDY #&09
.L9C70 LDA (&B6),Y	; Copy directory's name to LIBNAME
       AND #&7F
       STA &C30A-WS,Y
       DEY
       BPL L9C70
.L9C7A JSR L89D8
.L9C7D LDA #&EA
       JSR L84C4
IF USE6502
LDA &CD              :\ 9C8C A5 CD       %M
AND #&7F             :\ 9C8E 29 7F       ).
INX                  :\ 9C90 E8          h
BNE L9C95            :\ 9C91 D0 02       P.
ORA #&80             :\ 9C93 09 80       ..
.L9C95
STA &CD              :\ 9C95 85 CD       .M
ELSE
       LDA #&80
       TRB &CD
       INX
       BNE L9C8B
       TSB &CD
ENDIF
.L9C8B PLA              ;; Get boot flag
       PHA
       BNE L9CA8        ;; No boot, jump forward
       LDX &C317-WS	;; Get current drive
       INX              ;; If &FF, no directory loaded
       BNE L9C9B
       STX &C26F-WS
       JSR LA1A1
.L9C9B LDY &C1FD-WS	;; Get boot option
       BEQ L9CA8        ;; Zero, jump to finish
       LDX L9A8F-1,Y    ;; Get low byte of boot command address
       LDY #>L9A8F	;; Get high byte of boot command address
       JSR &FFF7        ;; Do *Load/*Run/*Exec
.L9CA8 LDX &F4          ;; Restore ROM number
IF USE6502
       PLA
       TAY              ;; Rebalance stack
ELSE
       PLY              ;; Rebalance stack
ENDIF
       LDA #&00         ;; Claim the call
       RTS
;;
.L9CAE EQUS ":0.LIB*", &0D
;;
;;
;; Vector Table
;; ============
.L9CB6 EQUW &FF1B
       EQUW &FF1E
       EQUW &FF21
       EQUW &FF24
       EQUW &FF27
       EQUW &FF2A
       EQUW &FF2D
;;
;; Extended Vector Table
;; =====================
.L9CC4 EQUW L9247:EQUB &FF    ;; OSFILE
       EQUW LA97A:EQUB &FF    ;; OSARGS
       EQUW LAD72:EQUB &FF    ;; OSBGET
       EQUW LB0EC:EQUB &FF    ;; OSBPUT
       EQUW LB5CB:EQUB &FF    ;; OSGBPB
       EQUW LB213:EQUB &FF    ;; OSFIND
       EQUW L9E9D:EQUB &FF    ;; FSCV
;;
;;
IF TARGETOS>2
;; Serv21 - Claim High Absolute Workspace
;; ======================================
.L9CD9 CPY #&CE         ;; ADFS needs up to &CE00-1
       BCS L9CDF        ;; Exit if Y>&CE
       LDY #&CE         ;; ADFS needs up to &CE00-1
.L9CDF RTS
;;
;; Serv22 - Claim High Private Workspace
;; =====================================
.L9CE0 TYA              ;; Pass w/s pointer to A
       STA &0DF0,X      ;; Store in w/s byte
       LDA #&22         ;; Restore A to &22
       INY              ;; ADFS needs one page
       RTS
;;
;; Serv24 - State how much high workspace needed
;; =============================================
.L9CE8 DEY              ;; ADFS needs one page
       RTS
;;
;; Serv25 - Return filing system information
;; =========================================
.L9CEA LDX #&0A
.L9CEC LDA L9CFA,X      ;; Copy information
       STA (&F2),Y
       INY
       DEX
       BPL L9CEC
       LDA #&25         ;; Restore A to &25
.L9CF7 LDX &F4          ;; Get ROM number back to X
       RTS
;;
;; Filing system information
;; -------------------------
.L9CFA EQUB &08         ;; Filing system number
       EQUB &39         ;; Highest handle used
       EQUB &30         ;; Lowest handle used
       EQUS "    "
ENDIF
.L9D01 EQUS "sfda"      ;; "adfs" filing system name
;;
IF TARGETOS>2
;; Serv26 - *SHUT
;; ==============
.L9D05 PHY
       JSR LA744
       LDY #&AC
       LDX #&09
       LDA #&00
.L9D0F ORA (&BA),Y
       INY
       DEX
       BPL L9D0F
       TAX
       BEQ L9D1E
       JSR L9B4A
       JSR LB210
.L9D1E PLY
       LDA #&26
       BRA L9CF7
ENDIF
;;
;; Serv04 - *Commands
;; ==================
.L9D23
IF USE6502
	TYA
	PHA
ELSE
	PHY		;; Save command pointer
ENDIF
       LDA #&FF         ;; Flag not '*fadfs'
       PHA
       LDA (&F2),Y      ;; Get first character
       ORA #&20         ;; Force to lower case
       CMP #&66         ;; Is it 'f' of 'fadfs'?
       BNE L9D34        ;; No, jump past
       PLA              ;; Lose previous flag
       LDA #&43         ;; Change flags to indicate '*fadfs'
       PHA
       INY              ;; Point to next character
.L9D34 LDX #&03         ;; 'adfs' is 3+1 characters
.L9D36 LDA (&F2),Y      ;; Get character
       INY              ;; Move to next
       CMP #&2E         ;; Is it '.'?
       BEQ L9D47        ;; Jump to match abbreviated command
       ORA #&20         ;; Force to lower case
       CMP L9D01,X      ;; Compare with 'adfs' in FSInfo block
       BNE L9D57        ;; No match, abandon scanning
       DEX              ;; Decrease length/pointer
       BPL L9D36        ;; Loop for all four characters
.L9D47 LDA (&F2),Y      ;; Get next character
       INY              ;; Move to next character
       CMP #&20         ;; Check if it was a space
       BEQ L9D47        ;; Loop to skip spaces
       BCS L9D57        ;; Non-space found, jump to abandon
IF USE6502
       PLA
       TAX              ;; Get adfs/fadfs flag back
       PLA              ;; Get command pointer back
       TXA
       PHA              ;; Add extra byte to stack
       PHA              ;; Save adfs/fadfs flag
ELSE
       PLX              ;; Get adfs/fadfs flag back
       PLA              ;; Get command pointer back
       PHX              ;; Add extra byte to stack
       PHX              ;; Save adfs/fadfs flag
ENDIF
       JMP L9B94        ;; Jump to select FS 8
;;
;; Not *fadfs/*adfs or command has extra characters after it
;; ---------------------------------------------------------
.L9D57 PLA              ;; Drop fadfs/adfs flag
IF USE6502
	PLA
	TAY		;; Get command pointer back
ELSE
	PLY		;; Get command pointer back
ENDIF
       LDA #&04         ;; Restore A to '*Command'
       LDX &F4          ;; Restore ROM number
       RTS              ;; Exit
;;
;;
;; Serv8 - OSWORD calls
;; ====================
.L9D5E
IF USE6502
	TYA
	PHA
ELSE
	PHY		;; Save Y
ENDIF
IF TARGETOS>2
       LDA &EF          ;; Get OSWORD number
       CMP #&70
       BCC L9DBA        ;; If <&70, exit unclaimed
       CMP #&74
       BCS L9DBA        ;; If >&73, exit unclaimed
;;
;; The following code is VERY annoying, as it means that if you call the
;; sector access calls with another filing system selected, ADFS selects
;; itself as the current filing system, thereby trampling all over any
;; memory you may be using.
;;
       LDA #&00
       TAY
       JSR &FFDA        ;; Get current filing system
       CMP #&08         ;; Is is ADFS?
       BEQ L9D76        ;; Yes, jump to continue
       JSR L9B4A        ;; Select ADFS if ADFS not selected, and *BANG* Bad map if not ADFS format
                        ;; **%%"$$$££!!@@@!!@@@@"""***&&STUPID***!*!**"*&"&&"^%"
                        ;; HTAF do you access disk sectors if there's no ADFS map on ths disk?
ELSE
       LDA #&00
       TAY
       JSR &FFDA        ;; Get current filing system
       CMP #&08         ;; Is is ADFS?
       BNE L9DBA        ;; No, ignore
ENDIF
.L9D76 LDA &EF          ;; Get OSWORD number
       CMP #&72         ;; Is it &72?
       BNE L9DC0        ;; No, jump ahead
;;
;;
;; OSWORD &72 - SCSI API for Device Access (Sector Read/Write/Etc)
;; ===============================================================
       LDA &F0          ;; Copy block pointer to &BA/B
       STA &BA
       LDA &F1
       STA &BB
       LDY #&0F         ;; Copy control block to &C215
.L9D86 LDA (&BA),Y
       STA &C215-WS,Y
       DEY
       BPL L9D86
;;
;; The control block is copied to ADFS filing system workspace:
;;    Addr Ctrl
;;   &C215  0  Returned result
;;   &C216  1  Addr0
;;   &C217  2  Addr1
;;   &C218  3  Addr2
;;   &C219  4  Addr3
;;   &C21A  5  Command
;;   &C21B  6  Drive+Sector b16-19
;;   &C21C  7  Sector b8-b15
;;   &C21D  8  Sector b0-b7
;;   &C21E  9  Sector Count
;;   &C21F 10  -
;;   &C220 11  Length0
;;   &C221 12  Length1
;;   &C222 13  Length2
;;   &C223 14  Length3
;;   &C224 15
;;
       LDA &C21A-WS	;; Get command
       AND #&FD         ;; Mask out bit 1
       CMP #&08         ;; Is it &08 or &0A, Read or Write?
       BEQ L9DA8        ;; Jump forward with Read and Write
;;
.L9D97 LDX #&15
       LDY #&C2-WS/256
       INC &C317-WS	;; Increment current drive
       BEQ L9DA3	;; EQ, drive=&FF, nothing mounted
       DEC &C317-WS	;; Restore current drive
.L9DA3 JSR L80A2
       BPL L9DB0        ;; Jump to exit
;;
.L9DA8 LDA &C21E-WS	;; Get Sector Count
       BNE L9D97        ;; If not zero jump back to use it
       JSR L8A4A        ;; Do the SCSI call
;;
;; Store result value and claim call
;; ---------------------------------
.L9DB0
IF USE65C12
	STA (&BA)	; Store result in control block
ELSE
	LDY #&00	; Point to result byte
	STA (&BA),Y	; Store result in control block
ENDIF
IF OPTIMISE<2
; Claim OSWORD service call
; -------------------------
.L9DB4	LDX &F4		; Restore ROM number to X
IF USE6502
	PLA
	TAY		; Restore Y
ELSE
	PLY		; Restore Y
ENDIF
	LDA #&00	; A=0 to claim OSWORD
	RTS

; Exit from OSWORD service call
; -----------------------------
.L9DBA	LDX &F4		; Restore ROM number to X
IF USE6502
	PLA
	TAY		; Restore Y
ELSE
	PLY		; Restore Y
ENDIF
	LDA #&08	; A=8 to exit with OSWORD unclaimed
	RTS
ELSE
; Claim OSWORD service call
; -------------------------
.L9DB4
IF USE6502
	PLA
	TAY		; Restore Y
ENDIF
	LDA #&00	; A=0 to claim OSWORD
	BEQ L9DBC

; Exit from OSWORD service call
; -----------------------------
.L9DBA
IF USE6502
	PLA
	TAY		; Restore Y
ENDIF
	LDA #&08	; A=8 to exit with OSWORD unclaimed
.L9DBC	LDX &F4		; Restore ROM number to X
IF USE6502
ELSE
	PLY		; Restore Y
ENDIF
	RTS
ENDIF

.L9DC0 CMP #&73
       BNE L9DD0
       LDY #&04
.L9DC6 LDA &C2D0-WS,Y
       STA (&F0),Y
       DEY
       BPL L9DC6
       BMI L9DB4
.L9DD0 CMP #&70
       BNE L9DE3
       LDA &C8FA-WS
       LDY #&00
       STA (&F0),Y
       LDA &CD
       INY
       STA (&F0),Y
IF USE65C12
       BRA L9DB4
ELSE
       JMP L9DB4
ENDIF
;;
.L9DE3 CMP #&71
       BNE L9DBA
       JSR LA1EA
       LDY #&03
.L9DEC LDA &C215-WS,Y
       STA (&F0),Y
       DEY
       BPL L9DEC
IF USE6502
       BMI L9DB4
ELSE
       BRA L9DB4
ENDIF
;;
.L9DF6 JSR L92A8
IF OPTIMISE<6
	EQUS &0D, "Advanced DFS "	; Help string
ELSE
	EQUS &0D, "Acorn ADFS "		; Help string
ENDIF
	EQUB (VERSION DIV 256)+48	; Version string
	EQUB "."
	EQUB ((VERSION AND &F0)DIV 16)+48
	EQUB (VERSION AND &0F)+48
IF (WSBASE AND &C000)=&8000
	EQUS "-E00"
ENDIF
	EQUB &8D
	RTS
.L9E0D
IF USE65C12
       PHY
ELSE
       TYA
       PHA
ENDIF
       LDA (&F2),Y
       CMP #&20
       BCS L9E3E
       JSR L9DF6
       JSR L92A8
       EQUS "  ADFS", &8D
.L9E22
IF USE65C12
       PLY
ELSE
       PLA
       TAY
ENDIF
       LDX &F4
       LDA #&09
.L9E28 RTS
;;
.L9E29 INY
       LDA (&F2),Y
       CMP #&20
       BCS L9E28
       PLA
       PLA
       BCC L9E22
.L9E34 JSR L9E29
       BNE L9E34
.L9E39 JSR L9E29
       BEQ L9E39
.L9E3E LDX #&03
.L9E40 LDA (&F2),Y
       CMP #&2E
       BEQ L9E57
       ORA #&20
       CMP L9D01,X
       BNE L9E34
       INY
       DEX
       BPL L9E40
       LDA (&F2),Y
       CMP #&21
       BCS L9E34
.L9E57 JSR L9DF6
       LDX #&00
.L9E5C LDA L9F2D,X
       BMI L9E22
       JSR L92A8
       EQUB &20, &A0	; Two spaces
       LDY #&09
.L9E68 LDA L9F2D,X	; Get character from command table
       BMI L9E74
IF TARGETOS>2
	JSR LA03C
ELSE
	JSR OSASCI
ENDIF
       INX
       DEY
       BPL L9E68
.L9E74 JSR LA036
       DEY
       BPL L9E74
IF USE6502
       TXA
       PHA
ELSE
       PHX
ENDIF
       LDA L9F2D+2,X
       PHA
       LSR A
       LSR A
       LSR A
       LSR A
       JSR L9283
       PLA
       AND #&0F
       JSR L9283
IF TARGETOS>2
	JSR LA03A
ELSE
	JSR OSNEWL
ENDIF      
IF USE6502
       PLA
       TAX
ELSE
       PLX
ENDIF
       INX
       INX
       INX
IF USE6502
       BNE L9E5C
ELSE
       BRA L9E5C
ENDIF
;;
;; Low byte of address of help strings
;; -----------------------------------
.L9E95 EQUB <L9FFB
       EQUB <L9FB1
       EQUB <L9FBD
       EQUB <L9FC7
       EQUB <L9FD3
       EQUB <L9FDD
       EQUB <L9FE7
       EQUB <L9FF4
IF TARGETOS<3
;       EQUB <L9FF4
;       EQUB <L9FF4
;       EQUB <L9FF4
ENDIF
;;
;;
;; FSC - Filing System Control
;; ===========================
.L9E9D STX &B4          ;; Store X and Y in &B4/5
       STY &B5
IF TARGETOS>2
       STA &C2D6-WS     ;; Store function
ENDIF
       TAX
       BMI L9EBA        ;; Function<0 - exit
IF TARGETOS>2
       CMP #&0C        ;; Function>11 - exit
ELSE
       CMP #&09        ;; Function>8 - exit
ENDIF
       BCS L9EBA
IF USE6502
       LDA #&00
       STA &C2D5-WS	;; Clear
ELSE
       STZ &C2D5-WS	;; Clear
ENDIF
       LDA L9EC7,X      ;; Push routine address onto stack
       PHA
       LDA L9EBB,X
       PHA
       LDX &B4          ;; Retrieve X and Y
       LDY &B5
.L9EBA RTS              ;; Jump to routine
;;
;; FSC Routine Low Bytes
;; ---------------------
.L9EBB EQUB <(LA001-1)    ;;  *OPT
       EQUB <(LAD49-1)    ;;  =EOF
       EQUB <(LA3DB-1)    ;;  */
       EQUB <(L9ED3-1)    ;;  *command
       EQUB <(LA3DB-1)    ;;  *RUN
       EQUB <(L93D5-1)    ;;  *CAT
       EQUB <(LA96D-1)    ;;  NewFS taking over
       EQUB <(L9FFC-1)    ;;  File Handle Request
       EQUB <(LA0DC-1)    ;;  OSCLI being processed
IF TARGETOS>2
       EQUB <(L943A-1)    ;;  *EX
       EQUB <(L94EE-1)    ;;  *INFO
       EQUB <(LA3DB-1)    ;;  *RUN from library
ENDIF
;;
;; FSC Routine High Bytes
;; ----------------------
.L9EC7 EQUB >(LA001-1)
       EQUB >(LAD49-1)
       EQUB >(LA3DB-1)
       EQUB >(L9ED3-1)
       EQUB >(LA3DB-1)
       EQUB >(L93D5-1)
       EQUB >(LA96D-1)
       EQUB >(L9FFC-1)
       EQUB >(LA0DC-1)
IF TARGETOS>2
       EQUB >(L943A-1)
       EQUB >(L94EE-1)
       EQUB >(LA3DB-1)
ENDIF
;;
;; FSC 3 - *command
;; ================
.L9ED3 JSR L8328
       LDA #&A2		;; &B8/9=>&C2A2
       STA &B8
       LDA #&C2-WS/256
       STA &B9
       JSR LA50D        ;; Skip spaces, etc
       LDX #&FD         ;; Point to table start minus 3
.L9EE3 INX
       INX
       LDY #&FF         ;; Point to text line minus 1
.L9EE7 INX
       INY
       LDA L9F2D,X      ;; Get byte from command table
       BMI L9F08        ;; End of entry
       CMP (&B4),Y      ;; Compare with current character
       BEQ L9EE7        ;; Jump with match
       ORA #&20         ;; Force to lower case
       CMP (&B4),Y      ;; Compare again
       BEQ L9EE7        ;; Jump with match
       DEX
.L9EF9 INX              ;; Loop to end of entry
       LDA L9F2D,X
       BPL L9EF9
       LDA (&B4),Y      ;; Get current character
       CMP #&2E         ;; Is it a '.'?
       BNE L9EE3        ;; No, jump to check next entry
       INY              ;; Move past '.'
       BNE L9F17        ;; Jump to update line pointer
.L9F08 TYA              ;; Check line pointer
       BEQ L9F24        ;; If zero, doesn't need updating
       LDA (&B4),Y      ;; Get terminating character
       AND #&5F         ;; Force to upper case
       CMP #&41         ;; If more letters, jump to check again
       BCC L9F17
       CMP #&5B
       BCC L9EE3
.L9F17 TYA              ;; Update &B4/5 to point to params
       CLC
       ADC &B4
       STA &B4
       BCC L9F21
       INC &B5
.L9F21 JSR LA50D        ;; Skip spaces, etc.
IF TARGETOS<3
	LDA &B4
	STA &C2D6-WS
	LDA &B5
	STA &C2D7-WS
ENDIF
.L9F24 LDA L9F2D+0,X    ;; Get command address
       PHA              ;; Stack it
       LDA L9F2D+1,X
       PHA
       RTS              ;; Jump indirectly to routine
;;
;;     Command           Addr-1Hi    Addr-1Lo   Help
.L9F2D	EQUS "ACCESS",   >(L9942-1), <(L9942-1), &16
	EQUS "BACK",     >(LA4D5-1), <(LA4D5-1), &00
	EQUS "BYE",      >(LA103-1), <(LA103-1), &00
	EQUS "CDIR",     >(L9577-1), <(L9577-1), &20
IF TARGETOS<3
	EQUS "CLOSE",    >(LB210-1), <(LB210-1), &00
ENDIF
	EQUS "COMPACT",  >(LA2B6-1), <(LA2B6-1), &50
	EQUS "COPY",     >(LA849-1), <(LA849-1), &13
IF TARGETOS<3
	EQUS "DELETE",   >(LA0DA-1), <(LA0DA-1), &20
ENDIF
	EQUS "DESTROY",  >(L99E9-1), <(L99E9-1), &10
	EQUS "DIR",      >(L9546-1), <(L9546-1), &20
	EQUS "DISMOUNT", >(LA151-1), <(LA151-1), &40
IF TARGETOS<3
	EQUS "EX",       >(L943A-1), <(L943A-1), &30
ENDIF
	EQUS "FREE",     >(LA063-1), <(LA063-1), &00
IF TARGETOS<3
	EQUS "INFO",     >(L94EE-1), <(L94EE-1), &10
ENDIF
.cmdLC	EQUS "LCAT",     >(LA4BD-1), <(LA4BD-1), &00
.cmdLE	EQUS "LEX",      >(LA4C9-1), <(LA4C9-1), &00
	EQUS "LIB",      >(LA482-1), <(LA482-1), &30
	EQUS "MAP",      >(LA092-1), <(LA092-1), &00
IF PRESERVE_CONTEXT AND (HD_SCSI=0)
	EQUS "MOUNT",    >(MountCheck-1), <(MountCheck-1), &40
ELSE
	EQUS "MOUNT",    >(LA19E-1), <(LA19E-1), &40
ENDIF
IF TARGETOS<3
	EQUS "REMOVE",   >(L910C-1), <(L910C-1), &20
ENDIF
	EQUS "RENAME",   >(LA541-1), <(LA541-1), &22
	EQUS "TITLE",    >(LA292-1), <(LA292-1), &70
	EQUS "",         >(LA3DB-1), <(LA3DB-1)

; The next set of strings must not straddle a page boundary because
; code indexes into it with the MSB constant. See code at L9283
IF (P% AND &FF) > (256-&4B)
	PRINT "***WARNING: Help string table runs over page boundary"
	ORG (P% AND &FF00)+256
ENDIF
.L9FB1 EQUS "<List Spec>"
       EQUB &00
.L9FBD EQUS "<Ob Spec>"
       EQUB &00
.L9FC7 EQUS "<*Ob Spec*>"
       EQUB &00
.L9FD3 EQUS "(<Drive>)"
       EQUB &00
.L9FDD EQUS "<SP> <LP>"
       EQUB &00
.L9FE7 EQUS "(L)(W)(R)(E)"
       EQUB &00
.L9FF4 EQUS "<Title>"
.L9FFB EQUB &00


; FSC 7 - Handle Request
; ======================
.L9FFC LDX #&30         ;; Lowest handle=&30
       LDY #&39         ;; Highest handle=&39
       RTS
;
; FSC 0 - *OPT
; ============
.LA001 LDX &B4
       BEQ LA00F
       DEX
       BNE LA016
IF TARGETOS<3
	TYA
	BEQ L9FFD
ENDIF
IF USE6502
LDA &CD              :\ 9FF7 A5 CD       %M   ;| subroutine
ORA #&04             :\ 9FF9 09 04       ..   ;|
BNE XA001            :\ 9FFB D0 04       P.   ;|
.LA00F
.L9FFD                                        ;|
LDA &CD              :\ 9FFD A5 CD       %M   ;|
AND #&FB             :\ 9FFF 29 FB       ){   ;|
.XA001                                        ;|
STA &CD              :\ A001 85 CD       .M   ;|
ELSE
       LDA #&04
       TSB &CD
       TYA
       BNE LA013
.LA00F LDA #&04
       TRB &CD
ENDIF
.LA013 JMP L89D8
;;
.LA016 CPX #&03
       BNE LA02A
       JSR L8FF3
       JSR LB546
       LDA &B5
       AND #&03
       STA &C1FD-WS
       JMP L8F91
;;
.LA02A JSR L836B
       EQUB &CB         ;; ERR=203
       EQUS "Bad opt"
       EQUB &00

; Print a character with non-ADFS SPOOLing disabled
; -------------------------------------------------
; Prevents another filing system swapping in in the middle of doing ADFS text output
;
.LA036	LDA #&20		; Print a space
IF TARGETOS<3
	JMP OSWRCH
ELSE
       BRA LA03C
.LA03A LDA #&0D		; Print a newline
.LA03C PHX		; Print a character
       PHY
       PHA
       LDA #&C7
       LDY #&00		; Do OSBYTE &C7,0,0
       JSR L84C6	; Set SPOOL handle to 0, returning X=SPOOL, Y=Escape/Break flags
       CPX #&30
       BCC LA053	; Not an ADFS handle
       CPX #&3A
       BCS LA053	; Not an ADFS handle
			; This looks like we need a LDY #0 here as if *FX200,<>0, Y will be <>0
       JSR &FFF4	; Restore SPOOL handle, we can safely SPOOL to ourself
       LDX #&00		; Don't need to restore again
.LA053 PLA
       PHA
       JSR &FFE3	; Write the character without SPOOLing
       LDA #&C7
       LDY #&FF		; Preserve handle if already restored
       JSR &FFF4	; Restore SPOOL handle with OSBYTE &C7,handle or &00,&FF
       PLA
       PLY
       PLX
       RTS
ENDIF
;;
.LA063 JSR LA1EA
       JSR LA206
       JSR L92A8
       EQUS "Free", &8D
       JSR LA1EA
       LDY #&01
       LDX #&02
       SEC
.LA079 LDA &C0FB-WS,Y
       SBC &C215-WS,Y
       STA &C215-WS,Y
       INY
       DEX
       BPL LA079
       JSR LA206
       JSR L92A8
       EQUS "Used", &8D
.LA091 RTS

IF TARGETOS>2
.LA092 JSR L92A8
       EQUS "Address :  Length", &8D
       LDX #&00
.LA0A9 CPX &C1FE-WS
       BEQ LA091
       INX
       INX
       INX
       STX &C6
       LDY #&02
.LA0B5 DEX
       LDA &C000,X
       JSR L9322
       DEY
       BPL LA0B5
       JSR L92A8
       EQUS "  : ", &A0
       LDX &C6
       LDY #&02
.LA0CB DEX
       LDA &C100,X
       JSR L9322
       DEY
       BPL LA0CB
       JSR LA03A
       LDX &C6
       BRA LA0A9
ENDIF
;;
;; FSC 8 - OSCLI being processed
;; =============================
.LA0DC
IF TARGETOS=0
	LDX &C2D8-WS
ELSE
	LDX &C2D9-WS
ENDIF
       BNE LA091        ;; Exit
       LDX &C1FE-WS     ;; Get FSM size
       CPX #&E1
       BCC LA091        ;; If FSM not filling up, exit
       JSR L92A8        ;; Print message
       EQUB "Compaction recommended", &8D
.LA102 RTS

IF TARGETOS<3
.LA092 JSR L92A8
       EQUS "Address :  Length", &8D
       LDX #&00
.LA0A9 CPX &C1FE-WS
       BEQ LA091
       INX
       INX
       INX
       STX &B2
       LDY #&02
.LA0B5 DEX
       LDA &C000-WS,X
       JSR L9322
       DEY
       BPL LA0B5
       JSR L92A8
       EQUS "  : ", &A0
       LDX &B2
       LDY #&02
.LA0CB DEX
       LDA &C100-WS,X
       JSR L9322
       DEY
       BPL LA0CB
       JSR OSNEWL
       LDX &B2
BNE LA0A9            :\ A0C9 D0 CD       PM
.LA0DA
JSR L910C            :\ A0CB 20 0C 91     ..
BNE LA091            :\ A0CE D0 89       P.
JMP L8BE2            :\ A0D0 4C D2 8B    LR.
ENDIF
;;
;;
;; *BYE
;; ====
.LA103
IF HD_MMC
       LDX &C317-WS	;; Get current drive
       INX
       BEQ LA102        ;; No drive selected
       JMP LB210        ;; Do CLOSE#0
ELSE
       LDA &C317-WS	;; Get current drive
       PHA              ;; Save current drive
IF TARGETOS>2
       TAX
       INX
       BEQ LA10E        ;; No drive selected
ENDIF
       JSR LB210        ;; Do CLOSE#0
.LA10E LDA #&60
       STA &C317-WS	;; Set drive to 3
.LA113 LDX #<LA12A
       LDY #>LA12A      ;; Point to control block
       JSR L80A2        ;; Do command &1B - park heads
       LDA &C317-WS	;; Get current drive
       SEC
       SBC #&20         ;; Step back one
       STA &C317-WS
       BCS LA113        ;; Loop for drives 3 to 0
       PLA
       STA &C317-WS	;; Restore current drive
       RTS
ENDIF
;;
IF NOT(HD_MMC)
.LA12A EQUB &00		; Result=&00, Ok
       EQUB &00		; Address=&FFFFC900, dummy address
       EQUB &C9-WS/256
       EQUB &FF
       EQUB &FF
       EQUB &1B		; Action=Park
       EQUB &00		; Sector=&000000
       EQUB &00
       EQUB &00
       EQUB &00		; &00=Park
       EQUB &00		; &00=use sector count
ENDIF
;;
.LA135 JSR LA50D
       LDY &C317-WS
       INY
       BEQ LA13F
       DEY
.LA13F STY &C26F-WS
       LDY #&00		;; Caller may need this
       LDA (&B4),Y	;; Check first character of filename
       CMP #&20
       BCC LA150
       JSR L8847
       STA &C26F-WS	;; Set drive number
.LA150 RTS
;;
.LA151 JSR LA135
       LDX #&09
.LA156 LDA &C3AC-WS,X
       BEQ LA16F
       LDA &C3B6-WS,X
       AND #&E0
       CMP &C26F-WS
       BNE LA16F
       CLC
       TXA
       ADC #&30
       TAY
       LDA #&00
       JSR LB213
.LA191
.LA16F DEX
       BPL LA156
       LDA &C317-WS
       CMP &C26F-WS
       BNE LA1B9
       LDA #&FF
       STA &C317-WS
       STA &C316-WS
       LDX #&00
       JSR LA189
IF USE6502
       BMI LA1B9
ELSE
       BRA LA1B9
ENDIF
;;
.LA189 LDY #&09
.LA18B LDA LA196-2,Y
       STA &C300-WS,X
       INX
       DEY
       BPL LA18B
       RTS
;;
.LA196 EQUS &0D, &22, "tesnU", &22
;;
;; *MOUNT
;; ======
.LA19E JSR LA135        ;; Scan drive number parameter
.LA1A1 LDA &C26F-WS	;; Get drive
       STA &C317-WS	;; Set current drive
IF NOT(HD_MMC)
       LDX #<LA1DF	;; Point to 'unpark' control block
       LDY #>LA1DF
       JSR L80A2        ;; Do SCSI command &1B - UnPark
ENDIF
       LDA #<(LA2EA)	;; B4/5=>&00 - null string
       STA &B4
       LDA #>(LA2EA)
       STA &B5
       JSR L9546        ;; Do something
.LA1B9 LDA &C31F-WS	;; Get previous drive
       CMP &C26F-WS	;; Compare with ???
       BNE LA1C9        ;; If different, jump past
       LDA #&FF
       STA &C31E-WS	;; Set previous directory to &FFFFxxxx
       STA &C31F-WS
.LA1C9 LDA &C31B-WS	;; Get library drive
       CMP &C26F-WS	;; Compare with ???
       BNE LA1DE        ;; If different, jump past
       LDA #&FF
       STA &C31A-WS	;; Set library to &FFFFxxxx
       STA &C31B-WS
       LDX #&0A
       JSR LA189	;; Set library name to "Unset"
.LA1DE RTS
;;
IF NOT(HD_MMC)
.LA1DF EQUB &00		; Result=&00, Ok
       EQUB &00		; Address=&FFFFC900, dummy address
       EQUB &C9-WS/256
       EQUB &FF
       EQUB &FF
       EQUB &1B		; Action=Park
       EQUB &00		; Sector=&000000
       EQUB &00
       EQUB &00
       EQUB &01         ; &01=unpark
       EQUB &00		; &00=use sector count
ENDIF
;;
.LA1EA LDA #&00
       LDX #&03
.LA1EE STA &C215-WS,X
       STA &C227-WS,X
       DEX
       BPL LA1EE
       JSR L8632
       LDX #&02
.LA1FC LDA &C25D-WS,X
       STA &C216-WS,X
       DEX
       BPL LA1FC
       RTS
;;
.LA206 LDA &C218-WS
       JSR L9322
       LDA &C217-WS
       JSR L9322
       LDA &C216-WS
       JSR L9322
       JSR L92A8
       EQUS " Sectors =", &A0
       LDX #&1F
       STX &C233-WS
       LDA #&00
       LDX #&09
.LA22F STA &C240-WS,X
       DEX
       BPL LA22F
.LA235 ASL &C215-WS
       ROL &C216-WS
       ROL &C217-WS
       ROL &C218-WS
       LDX #&00
       LDY #&09
.LA245 LDA &C240-WS,X
       ROL A
       CMP #&0A
       BCC LA24F
       SBC #&0A
.LA24F STA &C240-WS,X
       INX
       DEY
       BPL LA245
       DEC &C233-WS
       BPL LA235
       LDY #&20
       LDX #&08
.LA25F BNE LA263
       LDY #&2C
.LA263 LDA &C240-WS,X
       BNE LA270
       CPY #&2C
       BEQ LA270
       LDA #&20
       BNE LA275
.LA270 LDY #&2C
       CLC
       ADC #&30
.LA275
IF TARGETOS>2
	JSR LA03C
ELSE
	JSR OSWRCH
ENDIF
       CPX #&06
       BEQ LA280
       CPX #&03
       BNE LA284
.LA280 TYA
IF TARGETOS>2
	JSR LA03C
ELSE
	JSR OSWRCH
ENDIF
.LA284 DEX
       BPL LA25F
       JSR L92A8
       EQUS " Bytes",&A0
       RTS
.LA292 JSR LB546
       JSR L8FF3
       JSR LA50D
       LDY #&00
.LA29D LDA (&B4),Y
       AND #&7F
       CMP #&22
       BEQ LA2A9
       CMP #&20
       BCS LA2AB
.LA2A9 LDA #&0D
.LA2AB STA &C8D9-WS,Y
       INY
       CPY #&13
       BNE LA29D
       JMP L8F91
;;
.LA2B6 JSR LA50D
       LDY #&00		;; Y=0 needed for later
       LDA (&B4),Y	;; Check first character of filename
       CMP #&21
       BCS LA2EB
       LDA #&84
       JSR OSBYTE
       TXA
       BNE LA2DB
       TYA
       BMI LA2DB
       STA &C260-WS
       LDA #&80
       SEC
       SBC &C260-WS
       STA &C261-WS
       JMP LA377
;;
.LA2DB JSR L836B
       EQUB &94         ;; ERR=148
       EQUS "Bad compact"
.LA2EA EQUB &00		;; Null string used in *MOUNT
;;
.LA2EB STA &C215-WS
       INY
       LDA (&B4),Y
       STA &C216-WS
       INY
       LDA (&B4),Y	;; Get current character
       CMP #&20		;; space
       BEQ LA2FF
       CMP #&2C		;; comma
       BNE LA2DB
.LA2FF INY
       LDA (&B4),Y	;; Get current character
       CMP #&20		;; space
       BEQ LA2FF
       STA &C217-WS
       INY
       LDA (&B4),Y
       STA &C218-WS
       CMP #&21
       BCS LA31F
       LDA &C217-WS
       STA &C218-WS
       LDA #&30
       STA &C217-WS
       DEY
.LA31F INY
       LDA (&B4),Y	;; Get current character
       CMP #&20		;; space
       BEQ LA31F
       BCS LA2DB
       LDX #&03
.LA32A LDA &C215-WS,X
       CMP #&30
       BCC LA2DB
       CMP #&3A
       BCS LA33D
       SEC
       SBC #&30
       STA &C215-WS,X
       BPL LA34C
.LA33D AND #&5F
       CMP #&41
       BCC LA2DB
       CMP #&47
       BCS LA2DB
       SBC #&36
       STA &C215-WS,X
.LA34C DEX
       BPL LA32A
       INX
       JSR LA389
       BMI LA2DB
       STA &C260-WS
       LDX #&02
       JSR LA389
       BPL LA362
.LA35F JMP LA2DB
;;
.LA362 BEQ LA35F
       STA &C261-WS
IF TARGETOS<3
LDX &F4              :\ A333 A6 F4       &t
LDA &0DF0,X          :\ A335 BD F0 0D    =p.
CMP &C260-WS         :\ A338 CD 60 10    M`.
BCC LA340            :\ A33B 90 03       ..
JMP LA2DB            :\ A33D 4C A7 A2    L'"
.LA340
ENDIF
       CLC
       LDA &C260-WS
       ADC &C261-WS
       BPL LA377
       CMP #&80
       BEQ LA377
       JMP LA2DB
;;
.LA377 JSR LB210
       JSR L8328
IF USE6502
       LDA &CD
       ORA #&08
       STA &CD
       JSR L98B3
       LDA &CD
       AND #&F7
       STA &CD
ELSE
       LDA #&08
       TSB &CD
       JSR L98B3
       LDA #&08
       TRB &CD
ENDIF
       RTS
;;
.LA389 LDA &C215-WS,X
       ASL A
       ASL A
       ASL A
       ASL A
       ORA &C216-WS,X
       RTS
;;
.LA394 JSR LA4F5
       LDA &B5
       PHA
       LDA &B4
       PHA
       JSR LA4F5
       LDY #&00		;; Caller may need this
       LDA (&B4),Y	;; Check first character of filename
       CMP #&20
       BCS LA3CB
       PLA
       STA &B4
       STA &C240-WS
       PLA
       STA &B5
       STA &C241-WS
       RTS
;;
.LA3B5 JSR LA4B1
IF TARGETOS>2
       JSR L89D8
       LDA &C2D6-WS	;; Get FSC function
       CMP #&0B         ;; Was this Run from libfs?
       BEQ LA3CB        ;; Yes, jump to error
       LDA #&0B         ;; Otherwise, pass on to libfs
       LDX &C0
       LDY &C1
       JMP L9A4C        ;; Pass on to FSC to call libfs
ENDIF
;;
.LA3CB JSR L836B        ;; Generate error
       EQUB &FE         ;; ERR=254
       EQUS "Bad command"
       EQUB &00
;;
;; FSC 2,4,11 - */, *RUN, *RUN from library
;; ========================================
.LA3DB LDA &B4
       STA &C0
       LDA &B5
       STA &C1
       JSR L8BBE
       BEQ LA3FE
       JSR L89D8
       LDA &C0
       STA &B4
       LDA &C1
       STA &B5
       JSR LA49E
       JSR L8BBE
       BNE LA3B5
       JSR LA4B1
.LA3FE LDA &B4
       STA &C2A2-WS
       LDA &B5
       STA &C2A3-WS
       LDY #&0E
       LDA (&B6),Y
       LDX #&02
.LA40E INY
       AND (&B6),Y
       DEX
       BPL LA40E
IF USE6502
       CMP #&FF
ELSE
       INC A
ENDIF
       BNE LA42A
       LDX &B6
       LDY &B7
       LDA #&40
       JSR LB213
       STA &C332-WS
       LDX #<L9A9C         ;; Point to E.-ADFS-$.!BOOT
       LDY #>L9A9C
       JMP &FFF7
;;
.LA42A LDY #&0B
       LDA (&B6),Y
       INY
       AND (&B6),Y
       INY
       AND (&B6),Y
IF USE6502
       CMP #&FF
ELSE
       INC A
ENDIF
       BNE LA43F
       JSR L836B
       EQUB &93         ;; ERR=147
IF TARGETOS>2
       EQUS "No!"
ELSE
       EQUS "Won't"
ENDIF
       EQUB &00
;;
.LA43F LDA #&A5
       STA &C2A8-WS
       LDX #&A2
       LDY #&C2-WS/256
       STX &B8
       STY &B9
       JSR L8BBE
       LDY #&04
       LDA (&B6),Y	;; Get 'E' bit
       LDY #&00
       ORA (&B6),Y	;; Merge with 'R' bit
       BMI LA45C	;; 'E' or 'R' present, run it
       JMP L8BFB	;; No 'E' or 'R', can't run
;;
.LA45C JSR L8C1B
       LDA &C2AB-WS
       CMP #&FF
       BNE LA472
       LDA &C2AA-WS
       CMP #&FE
       BCC LA472
.LA46D LDA #&01
       JMP (&C2A8-WS)
;;
.LA472 BIT &CD		;; Get ADFS status byte
       BPL LA46D	;; No Tube, enter I/O address
       JSR L8032
       LDX #&A8
       LDY #&C2-WS/256
       LDA #&04
       JMP &0406

;; *LIB <dir>
;; ==========
.LA482 JSR L9486	;; Search for directory
       LDY #&09
.LA487 LDA &C8CC-WS,Y	;; Copy name to LIBNAME
       STA &C30A-WS,Y
       DEY
       BPL LA487
       LDY #&03
.LA492 LDA &C314-WS,Y	;; Copy CURRENT to LIB
       STA &C318-WS,Y
       DEY
       BPL LA492
.LA49B JMP L89D8        ;; Finish by loading $
;;
.LA49E LDY #&03
.LA4A0 LDA &C314-WS,Y
       STA &C230-WS,Y
       LDA &C318-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL LA4A0
       BMI LA49B
.LA4B1 LDY #&03
.LA4B3 LDA &C230-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL LA4B3
       RTS

IF OPTIMISE<6
; *LCAT
; =====
.LA4BD	JSR LA49E
	JSR LA4B1
	JSR L93DB	; CAT the library
	JMP L89D8

; *LEX
; ====
.LA4C9	JSR LA49E
	JSR LA4B1
	JSR L943D	; EX the library
	JMP L89D8
ELSE
; *LCAT, *LEX
; ===========
.LA4BD
.LA4C9
IF USE6502
	TXA
	PHA
ELSE
	PHX		; Save index into command table
ENDIF
	JSR LA49E
	JSR LA4B1
	PLA
	EOR #cmdLC-L9F2D+4
	JSR CatOrEx	; CAT or EX the library
	JMP L89D8	; Reload current directory
ENDIF

.LA4D5 LDY #&03
.LA4D7 LDA &C31C-WS,Y
       STA &C22C-WS,Y
       LDA &C314-WS,Y
       STA &C31C-WS,Y
       DEY
       BPL LA4D7
       JSR L89D8
       LDY #&09
.LA4EB LDA &C8CC-WS,Y
       STA &C300-WS,Y
       DEY
       BPL LA4EB
       RTS
;;
.LA4F5 LDY #&00
.LA4F7 JSR L8743
       BEQ LA4FF
.LA4FC INY
       BNE LA4F7
.LA4FF CMP #&2E
       BEQ LA4FC
       TYA
       CLC		;; &B4/5=&B4/5+Y
       ADC &B4
       STA &B4
       BCC LA50D
       INC &B5
;;
.LA50D 
       LDY #&00
       CLC
       PHP
.LA511 LDA (&B4),Y	;; Get current character
       CMP #&20		;; Is it a space?
       BCC LA528        ;; Control character,
       BEQ LA525        ;; Space,
       CMP #&22         ;; Is it a quote?
       BNE LA528
       PLP
       BCC LA523
       JMP L8760
;;
.LA523 SEC
       PHP
.LA525 INY
       BNE LA511
.LA528 TYA
       PLP
       CLC
       ADC &B4
       STA &B4
       BCC LA533
       INC &B5
.LA533 RTS
;;
.LA534 
       LDY #&00		; Caller may need this
       LDA (&B4),Y	; Check first character of filename
       AND #&7F
       CMP #&3A		; Can't rename to '*'
       BNE LA533	; Not '*', exit as ok
.LA53E JMP L8988	; Jump to 'Bad rename'
;;
.LA541 LDA &B4
       PHA
       LDA &B5
       PHA
       JSR LA534
       JSR L8DC8
       JSR L8BF0
       BEQ LA555
       JMP L8BD3
;;
.LA555 LDY #&03
       LDA (&B6),Y	; Check 'D' bit
       JSR L89D8	; Load FSM
       BPL LA580	; Not a directory
IF USE6502
	PLA
	TAX
	PLA
	STA &B4
	PHA
	TXA
	STA &B5
	PHA
ELSE
	PLX
	PLA
	STA &B4
	STX &B5
	PHA
	PHX
ENDIF
       LDY #&00		; Caller may need this
       LDA (&B4),Y	; Get first character
IF TARGETOS>2
       AND #&7D
       CMP #&24		; Is it '$' or '&'
       BEQ LA53E	; If ROOT or URD, jump to 'Bad rename'
ELSE
IF OPTIMISE<6
 AND #&7F             :\ A53A 29 7F       ).
 CMP #&24             :\ A53C C9 24       I$
 BEQ LA53E            :\ A53E F0 CC       pL
 CMP #&26             :\ A540 C9 26       I&
 BEQ LA53E            :\ A542 F0 C8       pH   | code changed
ELSE
 AND #&7D             :\ A53A 29 7F       ).
 CMP #&24             :\ A53C C9 24       I$
 BEQ LA53E            :\ A542 F0 C8       pH
ENDIF
LDY #&00             :\ A544 A0 00        .
ENDIF
.LA570 JSR L8743	; Get character
       BEQ LA57C
       CMP #&5E
       BEQ LA53E	; Can't rename '^', jump to 'Bad rename'
.LA579 INY
       BNE LA570
.LA57C CMP #&2E
       BEQ LA579
.LA580 JSR LA394
       JSR LA534
IF OPTIMISE<2
	LDA #&40	; &B8/9=>&C240, control block in workspace
	STA &B8
	LDA #&C2-WS/256
	STA &B9
ELSE
	JSR PointToCtrl	; &B8/9=>&C240, control block in workspace
ENDIF
       JSR L8CED
IF TARGETOS>2
       JSR L8E01
       PLP
       BNE LA5A5
       LDA &B6
       LDY #&03
.LA59C STA &C234-WS,Y
       LDA &C313-WS,Y
       DEY
       BPL LA59C
.LA5A5 LDA &C22E-WS
       BPL LA5B5
       LDY #&02
ELSE
       JSR L8E01	; Check
LDA &102E            :\ A56A AD 2E 10    -..
BPL LA5B5            :\ A56D 10 0B       ..
LDY #&02             :\ A56F A0 02        .   | subroutine
ENDIF
.LA5AC LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL LA5AC
.LA5B5 JSR L89D8
IF TARGETOS>2
       PLX
       PLA
       STA &B4
       STX &B5
       PHA
       PHX
       JSR L8FE8
       JSR L8D1B
       LDY #&03
       LDA &B6
.LA5CA CMP &C234-WS,Y
       BNE LA625	; Set bit 9
       LDA &C313-WS,Y
       DEY
       BPL LA5CA
ELSE
PLA                  :\ A57D 68          h
STA &B5              :\ A57E 85 B5       .5
TAX                  :\ A580 AA          *
PLA                  :\ A581 68          h
STA &B4              :\ A582 85 B4       .4
PHA                  :\ A584 48          H
TXA                  :\ A585 8A          .
PHA                  :\ A586 48          H
       JSR L8FE8
       JSR L8D1B
LDY #&18             :\ A58D A0 18        .
LDX #&02             :\ A58F A2 02       ".
.LA591
LDA (&B6),Y          :\ A591 B1 B6       16
CMP &C234-WS,X       :\ A593 DD 34 10    ]4.
BNE LA625            :\ A596 D0 56       PV
DEY                  :\ A598 88          .
DEX                  :\ A599 CA          J
BPL LA591            :\ A59A 10 F5       .u
ENDIF
;
       PLA
       STA &B5
       PLA
       STA &B4
       JSR LA394
.LA5DE LDY #&00
.LA5E0 LDA (&B4),Y
       CMP #&2E
       BEQ LA5EF
IF TARGETOS>2
       AND #&7D
       CMP #&21
       BCC LA5FA
ELSE
	CMP #&22             :\ A5AD C9 22       I"
	BEQ LA5FA            :\ A5AF F0 12       p.
	CMP #&21             :\ A5B1 C9 21       I!
	BCC LA5FA            :\ A5B3 90 0E       ..
ENDIF
       INY
IF USE6502
       BNE LA5E0
ELSE
       BRA LA5E0
ENDIF
;;
.LA5EF TYA
       ADC &B4
       STA &B4
       BCC LA5DE
       INC &B5
       BNE LA5DE
;
.LA5FA
IF TARGETOS>2
	LDY #&09
ELSE
LDY #&00             :\ A5C3 A0 00        .
LDX #&09             :\ A5C5 A2 09       ".
ENDIF
.LA5FC LDA (&B6),Y
       AND #&80
       STA &C22B-WS
       LDA (&B4),Y	;; Get filename character
       AND #&7F
       CMP #&22
       BEQ LA60F
       CMP #&21
       BCS LA611
.LA60F LDA #&0D
.LA611 ORA &C22B-WS
       STA (&B6),Y
IF TARGETOS>2
       DEY
ELSE
INY                  :\ A5E1 C8          H
DEX                  :\ A5E2 CA          J
ENDIF
       BPL LA5FC
       JSR L8F91
       JSR LA6BB
       JMP L89D8
;;
IF TARGETOS>2
.LA622 JMP L95AB	; Error 'Already exists'
ENDIF
;;
.LA625
IF TARGETOS>2
	LDA &C237-WS
	BNE LA622	; <>&00, jump to 'Already exists'
ENDIF
	LDY #&09	; What uses access bit 9?
IF OPTIMISE<2
	LDA (&B6),Y	; Set attribute bit
	ORA #&80
	STA (&B6),Y
ELSE
	JSR SetAttr	; Set attribute bit
ENDIF
	JSR L8F91
	LDY #&0A
	LDX #&07
.LA639 LDA (&B6),Y
       STA &C238-WS,Y
       INY
       DEX
       BPL LA639
IF USE6502
       LDA #0
       STA &C24A-WS
       STA &C24B-WS
       STA &C24C-WS
       STA &C24D-WS
ELSE
       STZ &C24A-WS
       STZ &C24B-WS
       STZ &C24C-WS
       STZ &C24D-WS
ENDIF
       LDX #&03
.LA650 LDA (&B6),Y
       STA &C23C-WS,Y
       INY
       DEX
       BPL LA650
       LDY #&00
.LA65B LDA (&B6),Y
       ROL A
       ROL &C25D-WS
       INY
       CPY #&04
       BNE LA65B
       JSR LA394
       LDY #&18
       LDX #&02
.LA66D LDA (&B6),Y
       STA &C23A-WS,X
       DEY
       DEX
       BPL LA66D
       JSR L89D8
IF OPTIMISE<2
	LDA #&40	; &B8/9=>&C240
	STA &B8
	LDA #&C2-WS/256
	STA &B9
ELSE
	JSR PointToCtrl	; &B8/9=>&C240
ENDIF
       JSR L8DFE
       JSR L8E7A
       LDY #&03
.LA689 LDA (&B6),Y
       ASL A
       ROR &C25D-WS
       ROR A
       STA (&B6),Y
       DEY
       BPL LA689
       JSR L8E96
       JSR L8F63
       JSR L8F91
       JSR LA6BB
       JSR L89D8
       PLA
       STA &B5
       PLA
       STA &B4
       JSR L8FE8
       LDX #&05
IF USE6502
	LDA #0
.LA6AF	STA &C234-WS,X
ELSE
.LA6AF	STZ &C234-WS,X
ENDIF
       DEX
       BPL LA6AF
       JSR L921B
       JMP L89D8
;;
.LA6BB 
       LDY #&03
       LDA (&B6),Y	;; Check 'D' bit
       BMI LA6C2	;; Jump if directory
       RTS		;; Not directory, return
;;
.LA6C2 LDY #&02
.LA6C4 LDA &C314-WS,Y
       STA &C270-WS,Y
       DEY
       BPL LA6C4
       LDY #&09
.LA6CF LDA (&B6),Y	;; Get character from directory entry
       AND #&7F
       STA &C274-WS,Y
       DEY
       BPL LA6CF
       LDA #&74
       STA &B4
       LDA #&C2-WS/256
       STA &B5
       JSR L9486
       LDY #&09
.LA6E6 LDA &C274-WS,Y
       STA &C8CC-WS,Y
       DEY
       BPL LA6E6
       LDY #&02
.LA6F1 LDA &C270-WS,Y
       STA &C8D6-WS,Y
       DEY
       BPL LA6F1
       JMP L8F91
;;
;; Check loaded directory
;; ----------------------
.LA6FD LDX &C317-WS     ;; Get current drive
       INX              ;; If &FF, no directory loaded
       BNE LA72E        ;; Directory loaded, exit
       JSR L8372        ;; Generate error
       EQUB &A9         ;; ERR=169
       EQUS "No directory"
       EQUB &00
;;
.LA714 JSR LA6FD        ;; Check if directory loaded
       LDX #&00         ;; Point to first character to check
IF TARGETOS<3
	LDY #&04
ENDIF
       LDA &C8FA-WS     ;; Get initial character
.LA71C CMP &C400-WS,X   ;; Check "Hugo" string at start of dir
       BNE LA72F        ;; Jump to give broken dir error
       CMP &C8FA-WS,X   ;; Check "Hugo" string at end of dir
       BNE LA72F        ;; Jump to give broken dir error
       INX              ;; Move to next char
       LDA L84DC,X      ;; Get byte from "Hugo" string
IF TARGETOS>2
       CPX #&05
       BNE LA71C        ;; Loop for 4 characters
ELSE
	DEY
	BPL LA71C
ENDIF
.LA72E RTS
;;
.LA72F JSR L834E        ;; Generate error
       EQUB &A8         ;; ERR=168
       EQUS "Broken directory"
       EQUB &00
;;
;; Get pointer to workspace into &BA/B, return A=&00
;; =================================================
.LA744 LDX &F4
       LDA &0DF0,X
       STA &BB
       LDA #&00
       STA &BA
       RTS
;;
;;
;; Calculate workspace checksum
;; ----------------------------
.LA750 JSR LA744        ;; Find workspace
       LDY #&FD
       TYA
       CLC
.LA757 ADC (&BA),Y      ;; Add up contents of workspace
       DEY
       BNE LA757        ;; Loop for 252 bytes
       ADC (&BA),Y      ;; Add zeroth byte
       LDY #&FE         ;; Point to checksum
       RTS
;;
;; Set workspace checksum
;; ----------------------
.LA761 JSR LA750        ;; Calculate workspace checksum
       STA (&BA),Y      ;; Store checksum
.LA766 RTS
;;
;; Check workspace checksum
;; ------------------------
.LA767 JSR LA750        ;; Calculate workspace checksum
       CMP (&BA),Y      ;; Does it match?
       BEQ LA766        ;; Exit if it does
.LA76E LDA #&0F
       STA &C2CE-WS
       JSR L8372        ;; Generate error
       EQUB &AA         ;; ERR=170
       EQUS "Bad sum"
       EQUB &00
;;
.LA77F PHP              ;; Save all registers
       PHA
IF USE6502
	TYA
	PHA
	TXA
	PHA
ELSE
       PHY
       PHX
ENDIF
       LDA &C2CE-WS     ;; Get workspace checksum
       BNE LA76E        ;; If nonzero, generate 'Bad sum' error
       JSR L8FF3        ;; Check FSM checksum
       CLC
       LDX #&10
.LA78E LDA &C204-WS,X
       AND #&21
       BEQ LA79B
       BCS LA76E
       CMP #&01
       BNE LA76E
.LA79B DEX
       DEX
       DEX
       DEX
       BPL LA78E
       BCC LA76E
       JSR LA7C9
       CMP &C2C1-WS
       BNE LA76E
       PHA              ;; Create two spaces on stack
       PHA
       LDY #&05         ;; Move stack down two bytes
       TSX
.LA7B0 LDA &0103,X
       STA &0101,X
       INX
       DEY
       BPL LA7B0
       LDA #<(LA7D4-1)
       STA &0101,X
       LDA #>(LA7D4-1)
       STA &0102,X      ;; Change return address to LA7D4
IF OPTIMISE<6
IF USE6502
	PLA
	TAX
	PLA
	TAY
ELSE
       PLX
       PLY
ENDIF
       PLA
       PLP
       RTS
ELSE
IF USE6502
       JMP LA7E7
ELSE
       BRA LA7E7
ENDIF
ENDIF
;;
.LA7C9 LDX #&78
       TXA
       CLC
.LA7CD ADC &C383-WS,X
       DEX
       BNE LA7CD
       RTS
;;
.LA7D4 PHP              ;; Save all registers
       PHA
IF USE6502
	TYA
	PHA
	TXA
	PHA
ELSE
       PHY
       PHX
ENDIF
       JSR LA7C9
       STA &C2C1-WS
IF USE6502
       LDA #0
IF TARGETOS=0
       STA &C2D8-WS
       STA &C2CE-WS
       STA &C2D5-WS
ELSE
       STA &C2CE-WS
       STA &C2D5-WS
       STA &C2D9-WS
ENDIF
ELSE
       STZ &C2CE-WS
       STZ &C2D5-WS
       STZ &C2D9-WS
ENDIF
.LA7E7
IF USE6502
	PLA
	TAX
	PLA
	TAY
ELSE
       PLX
       PLY
ENDIF
       PLA
       PLP
       RTS
;;
.LA7EC
IF OPTIMISE<6
	LDA &C291-WS	; Copy &C291-4 to &B4-7
	STA &B4
	LDA &C292-WS
	STA &B5
	LDA &C294-WS
	STA &B7
	LDA &C293-WS
	STA &B6
ELSE
	LDX #3
.LA7EE	LDA &C291-WS,X	; Copy &C291-4 to &B4-7
	STA &B4,X
	DEX
	BPL LA7EE
ENDIF
IF OPTIMISE<6
IF TARGETOS>2
	LDX #&0B
.LA802	LDA L883C-1,X	; Copy 'load $' control block
	STA &C214-WS,X
	DEX
	BNE LA802
	LDY #&03
ELSE
	LDY #&0A
.LA7D5	LDA L883C,Y
	STA &C215-WS,Y
DEY                  :\ A7DB 88          .
BPL LA7D5            :\ A7DC 10 F7       .w
LDX #&00             :\ A7DE A2 00       ".
LDY #&03             :\ A7E0 A0 03        .
ENDIF
ELSE
	JSR RootControl	; Copy 'load $' control block
ENDIF
.LA80D LDA &C26C-WS,Y
       STA &C314-WS,Y
       CPX #&00
       BEQ LA81A
       STA &C21A-WS,X
.LA81A INX
       DEY
       BPL LA80D
       JMP L82AA

IF OPTIMISE>=6
.RootControl
	LDX #&0B
.RootCtrlLp
	LDA L883C-1,X	; Copy 'load $' control block
	STA &C214-WS,X
	DEX
	BNE RootCtrlLp
	LDY #&03
	RTS
ENDIF

.LA821
IF OPTIMISE<6
IF TARGETOS>2
	LDX #&0B
.LA823	LDA L883C-1,X	; Copy 'load $' control block
	STA &C214-WS,X
	DEX
	BNE LA823
	LDY #&03
ELSE
LDY #&0A             :\ A7F6 A0 0A        .
.LA7F8
LDA L883C,Y          :\ A7F8 B9 12 88    9..
STA &C215-WS,Y       :\ A7FB 99 15 10    ...
DEY                  :\ A7FE 88          .
BPL LA7F8            :\ A7FF 10 F7       .w
LDX #&00             :\ A801 A2 00       ".
LDY #&03             :\ A803 A0 03        .
ENDIF
ELSE
	JSR RootControl	; Copy 'load $' control block
ENDIF
.LA82E LDA &C270-WS,Y
       STA &C314-WS,Y
       CPX #&00
       BEQ LA83B
       STA &C21A-WS,X
.LA83B INX
       DEY
       BPL LA82E
       JSR L82AA
.LoadFSM
       LDX #<L8831	; Point to 'load FSM' control block
       LDY #>L8831
       JMP L82AE        ; Load FSM

.LA849 LDA #&7F		;; &B8/9=>&C27F
       STA &B8
       LDA #&C2-WS/256
       STA &B9
       LDA #&74		;; &C37F/0=>&C274
       STA &C27F-WS
       LDA #&C2-WS/256
       STA &C280-WS
       JSR L8BBE
       BEQ LA863
       JMP L8BD3
;;
.LA863
IF OPTIMISE<6
	LDA &B6		; Copy &B6/7 to &C293/4
	STA &C293-WS
	LDA &B7
	STA &C294-WS
	LDA &B4		; Copy &B4/5 to &C291/2
	STA &C291-WS
	LDA &B5
	STA &C292-WS
	LDY #&03
ELSE
	LDY #&FF
.LA865	INY
	LDA &B4,Y	; Copy &B4-7 to &C291-4
	STA &C291-WS,Y
	CPY #3
	BNE LA865
ENDIF
.LA879 LDA &C314-WS,Y
       STA &C26C-WS,Y
       DEY
       BPL LA879
       JSR L89D8
       LDY #&03
.LA887 LDA &C314-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL LA887
       JSR LA394
       JSR L8743
       BNE LA89B
       JMP L8760
;;
.LA89B JSR L9486
       JSR L8FF3
       LDY #&03
.LA8A3 LDA &C314-WS,Y
       STA &C270-WS,Y
       DEY
       BPL LA8A3
       JSR LA7EC
.LA8AF LDY #&04
       LDA (&B6),Y	;; Get 'E' bit
       DEY
       ORA (&B6),Y	;; Merge with 'D' bit
       BPL LA8C7	;; Not 'E' and not 'D'
.LA8B8
IF TARGETOS>2
	BIT &FF
	BPL LA8BF
	JMP L82CC	;; Jump to give 'Escape' error
ENDIF
;;
.LA8BF JSR L8964
       BEQ LA8AF
       JMP L89D8
;;
.LA8C7 LDA &B6		;; Copy &B6/7 to &C293/4
       STA &C293-WS
       LDA &B7
       STA &C294-WS
       JSR L8C6D
       LDY #&16
       LDA (&B6),Y
       STA &C2A2-WS
       INY
       LDA (&B6),Y
       STA &C2A3-WS
       INY
       LDA (&B6),Y
       ORA &C317-WS
       STA &C2A4-WS
       LDX #&00
       LDY #&03
.LA8EE LDA &C289-WS,Y
       STA &C28D-WS,Y
       TXA
       STA &C289-WS,Y
       DEY
       BPL LA8EE
       LDY #&09
.LA8FD LDA (&B6),Y	;; Get character from directory entry
       AND #&7F
       STA &C274-WS,Y
       DEY
       BPL LA8FD
       LDA #&0D
       STA &C27E-WS
       JSR LA821
       JSR L8DFE
       JSR L8E7A
       JSR L8F5D
       LDY #&02
.LA91A LDA &C23A-WS,Y
       STA &C2A8-WS,Y
       LDA &C23D-WS,Y
       STA &C2A5-WS,Y
       DEY
       BPL LA91A
       LDA #&83
       JSR &FFF4	;; Read bottom of memory
       STY &C260-WS
       LDA #&84
       JSR &FFF4	;; Read top of memory
       TYA
       SEC
       SBC &C260-WS
       STA &C261-WS
IF USE6502
       LDA &CD
       ORA #&08
       STA &CD
ELSE
       LDA #&08
       TSB &CD
ENDIF
       LDA &C26F-WS
       ORA &C2A4-WS
       STA &C2A4-WS
       LDA &C273-WS
       ORA &C2AA-WS
       STA &C2AA-WS
       LDA &C317-WS
       PHA
       LDA #&00
       STA &C317-WS
       JSR L96AC
       PLA
       STA &C317-WS
       JSR L8F91
       JSR LA7EC
       JMP LA8B8
;;
;; FSC 6 - New FS taking over
;; ==========================
.LA96D LDX &C317-WS	;; Get current drive
       INX              ;; If &FF, no directory loaded
       BEQ LA983
IF TARGETOS>2
       JSR L89D8
       LDA #&FF         ;; Continue into OSARGS &FF,0
       LDY #&00         ;;  to ensure all files
ELSE
	LDA #&77
	JSR OSBYTE
	JSR L89D8
	JSR LA744
	LDY #&FF
	LDA #&00
	STA (&BA),Y
	TYA
	INY
ENDIF
;;
;; OSARGS
;; ======
.LA97A CPY #&00
       BNE LA9A8        ;; Jump with OSARGS Y<>0, info on channel
       TAY
       BNE LA984        ;; Jump with OSARGS Y=0, A<>0, info on filing system
       LDA #&08         ;; OSARGS 0,0 - return filing system number
.LA983 RTS
;;
;; OSARGS Y=0, A<>0 - Info on filing system
;; ----------------------------------------
.LA984 JSR LA77F        ;; Check FSM
       STX &C3          ;; Store X, pointer to data word in zero page
       DEY              ;; Y=&FF
       BNE LA992        ;; Jump forward
IF TARGETOS<3
	LDA &C2D6-WS	:\ Get command line address
	STA &00,X
	LDA &C2D7-WS
	STA &01,X
	DEY
	STY &02,X
	STY &03,X
ENDIF
;;
;; Exit OSARGS Y=0
;; ---------------
.LA98C LDX &C3          ;; Restore X
       LDA #&00         ;; A=0
       TAY              ;; Y=0
       RTS
;;
;; OSARGS Y=0 - implement all calls as ENSURE (A=&FF)
;; --------------------------------------------------
.LA992 LDX #&10
.LA994 JSR LAB06        ;; Check things
IF USE6502
	LDA #0
	STA &C204-WS,X
ELSE
       STZ &C204-WS,X
ENDIF
       DEX
       DEX
       DEX
       DEX
       BPL LA994
       INC &C204-WS
       JSR L8328        ;; Wait for ensuring to complete
IF USE6502
       JMP LA98C        ;; Exit
ELSE
       BRA LA98C        ;; Exit
ENDIF
;;
;; OSARGS Y<>0 - Info on open channel
;; ----------------------------------
.LA9A8 JSR LA77F        ;; Check FSM
.LA9AB STX &C3          ;; Store X, pointer to data word in zero page
       PHA
       JSR LAD0D        ;; Check channel and channel flags
       JSR LB1E9
       PLA              ;; Get action back
       LDY &CF          ;; Y=offset to channel info
       TAX
       BNE LA9DA        ;; Jump if not 0, not =PTR
;;
;; OSARGS 0,Y - Read PTR
;; ---------------------
       LDX &C3		;; Get pointer to data word
       LDA &C37A-WS,Y	;; Copy PTR to data word
       STA &00,X
       LDA &C370-WS,Y
       STA &01,X
       LDA &C366-WS,Y
       STA &02,X
       LDA &C35C-WS,Y
       STA &03,X
.LA9D0 JSR LB19C
       LDA #&00         ;; A=0 - action done
       LDX &C3          ;; Restore X,Y
       LDY &C2
       RTS

;;
;; OSARGS 1,Y - Write PTR
;; ----------------------
.LA9DA DEX
       BNE LAA59        ;; Jump if not 1, not PTR=
       LDA &C3AC-WS,Y
       BPL LAA16
.LA9E2 LDX &C3
IF OPTIMISE<4
       LDA &00,X
       STA &C29A-WS
       LDA &01,X
       STA &C29B-WS
       LDA &02,X
       STA &C29C-WS
       LDA &03,X
       STA &C29D-WS
       JSR LAE68
       LDX &C3
       LDY &CF
ELSE
       JSR ArgsData	; Copy data to channel info
ENDIF
.LA9FF LDA &00,X
       STA &C37A-WS,Y
       LDA &01,X
       STA &C370-WS,Y
       LDA &02,X
       STA &C366-WS,Y
       LDA &03,X
       STA &C35C-WS,Y
IF USE65C12
       BRA LA9D0
ELSE
       JMP LA9D0
ENDIF
;;
.LAA16 LDX &C3
       LDY &CF
       SEC
       LDA &C352-WS,Y
       SBC &00,X
       LDA &C348-WS,Y
       SBC &01,X
       LDA &C33E-WS,Y
       SBC &02,X
       LDA &C334-WS,Y
       SBC &03,X
       BCC LAA48
IF OPTIMISE<4
       LDA &00,X
       STA &C37A-WS,Y
       LDA &01,X
       STA &C370-WS,Y
       LDA &02,X
       STA &C366-WS,Y
       LDA &03,X
       STA &C35C-WS,Y
       JMP LA9D0
ELSE
       BCS LA9FF
ENDIF

;;
.LAA48 JSR L836B
       EQUB &B7         ;; ERR=183
       EQUS "Outside file"
       EQUB &00

; OSARGS 2,Y - Read EXT
; ---------------------
.LAA59 DEX
       BNE LAA75
       LDX &C3
       LDA &C352-WS,Y
       STA &00,X
       LDA &C348-WS,Y
       STA &01,X
       LDA &C33E-WS,Y
       STA &02,X
       LDA &C334-WS,Y
       STA &03,X
.LAA72 JMP LA9D0

; OSARGS 3,Y - Write EXT
; ----------------------
.LAA75 DEX
       BNE LAAB9
       LDX &C3
       LDA &C3AC-WS,Y
       BMI LAA82
       JMP LB0FA
;;
.LAA82
IF OPTIMISE<4
       LDA &00,X
       STA &C29A-WS
       LDA &01,X
       STA &C29B-WS
       LDA &02,X
       STA &C29C-WS
       LDA &03,X
       STA &C29D-WS
       JSR LAE68
       LDX &C3
       LDY &CF
ELSE
       JSR ArgsData	; Copy data to channel info
ENDIF
       LDA &00,X
       STA &C352-WS,Y
       LDA &01,X
       STA &C348-WS,Y
       LDA &02,X
       STA &C33E-WS,Y
       LDA &03,X
       STA &C334-WS,Y
       JSR LAD25
       BCS LAA72
       JMP LA9E2

IF OPTIMISE>=4
.ArgsData
       LDA &00,X
       STA &C29A-WS
       LDA &01,X
       STA &C29B-WS
       LDA &02,X
       STA &C29C-WS
       LDA &03,X
       STA &C29D-WS
       JSR LAE68
       LDX &C3
       LDY &CF
       RTS
ENDIF

;; OSARGS 4+,Y - treat as OSARGS &FF,Y - Ensure File
;; -------------------------------------------------
.LAAB9 LDX #&10
.LAABB LDA &C204-WS,X
       LSR A
       AND #&0F
       CMP &CF
       BNE LAAD0
       JSR LAB06
       LDA &C204-WS,X
       AND #&01
       STA &C204-WS,X
.LAAD0 DEX
       DEX
       DEX
       DEX
       BPL LAABB
       JMP LA98C
;;
;; Set up a hard drive command for for BGET/BPUT
;; ---------------------------------------------
.LAAD9
IF HD_MMC
	CMP #&09	; C=0 for read, C=1 for write
	PHP
	JSR MMC_BEGIN	; Initialize the card, if not already initialized
	BNE LAAE8	; Couldn't initialise, return error
	PLP
	JSR MMC_SetupRW	; Set up SD card command block
	JMP setRandomAddress ;; Set the sector address from &C201,X .. &C203,X        
.LAAE8	PLP		; Drop RD/WR flag in Carry
	ORA #&00	; Set NE from result
	RTS
ENDIF
IF HD_IDE
       PHA
       JSR L8328        ;; Wait for ensuring to complete
       NOP              ;; Pause for PanOS
       NOP              ;; Calling SetGeometry stops PanOS working
       NOP
       JSR WaitNotBusy
       LDA &C201,X  
       JSR SetSecLow    ;; Set sector b0-b5, count=1
       LDA &C202,X
       STA &FC44        ;; Set sector b8-b15
       LDA &C203,X
       STA &C333        ;; Set active drive
       JSR SetCylinder  ;; Set sector b16-b21
       EOR &C201,X      ;; Merge Drive and Head
       AND #&02
       EOR &C201,X
       JMP SetRandom    ;; Set sector b16-b21
ENDIF
IF HD_SCSI
       PHA
       JSR L8328        ;; Wait for ensuring to complete
       JSR L8080        ;; Set SCSI to command mode
       PLA
       JSR L831E        ;; Send command
       LDA &C203-WS,X
       STA &C333-WS
       JSR L831E        ;; Send sector address
       LDA &C202-WS,X
       JSR L831E
       LDA &C201-WS,X
       JSR L831E
       LDA #&01         ;; Send '1 sector'
       JSR L831E
       LDA #&00
       JMP L831E
ENDIF
;;
.LAB03 JSR LACE6        ;; Check checksum
.LAB06
IF NOT(HD_MMC)
       JSR LABB4        ;; Check for IRQ flagging data lost
ENDIF
       LDA &C204-WS,X
       CMP #&C0
       BCC LAB88	;; Exit
.LAB10 TXA
       LSR A
       LSR A
       ADC #&C9-WS/256	;; &BC/D=>&C900
       STA &BD
       LDA #&00
       STA &BC
       LDA &C204-WS,X
       AND #&BF
       STA &C204-WS,X
       AND #&1E
       ROR A
       ORA #&30
       STA &C2D4-WS	; Save channel number for error message
       LDA &C201-WS,X
       STA &C2D0-WS
       LDA &C202-WS,X
       STA &C2D1-WS
       LDA &C203-WS,X
       STA &C2D2-WS
       JSR LB56C        ;; ?
       JSR L8099        ;; Set default retries
       STX &C1
IF FLOPPY
       LDA &CD		;; Get ADFS status byte
       AND #&20		;; Is hard drive present?
       BEQ LAB50        ;; No hard drive, jump forward to do floppy
       LDA &C203-WS,X	;; Get drive
       BPL LAB5E        ;; Hard drive, jump ahead
.LAB50 LDX &C1
       JSR LBA51
       BEQ LAB86
       DEC &CE
       BPL LAB50
ENDIF
.LAB5B JMP L82BD        ;; Generate disk error
;;
;; BPUT to hard drive
;; --------------------
.LAB5E	LDX &C1		; Get offset to current channel info
	LDA #&0A	; &0A - Write
	JSR LAAD9	; Send command block to SCSI/IDE/SD
IF HD_MMC
	BNE LAB5B	; Error, generate a disk error
			; Fall through to write
ENDIF
IF HD_IDE
       LDY #&00
       JSR L8332        ;; Wait for IDE not busy
       JMP LAB76        ;; Always jump to write
.ResultCodes
       EQUB &12
       EQUB &06
       EQUB &2F
       EQUB &02
       EQUB &10
       EQUB &28
       EQUB &11
       EQUB &19
       EQUB &03
ENDIF
IF HD_SCSI
       LDY #&00
       JSR L8332        ;; Wait for SCSI not busy
       BPL LAB76        ;; Jump ahead with writing
       JSR L81AD        ;; Release Tube, get SCSI status
       DEC &CE          ;; Decrease retries
       BPL LAB5E        ;; Loop to try again
       JMP L82BD        ;; Generate a disk error
ENDIF
;;
;; Write a BPUT buffer to hard drive
;; ---------------------------------
IF HD_MMC
.LAB76 LDA &B2
       PHA
       LDA &B3
       PHA
       LDA &BC
       STA &B2
       LDA &BD
       STA &B3
       JSR MMC_StartWrite
       BNE LAB5B	; Error occured
       JSR MMC_Write256
       JSR MMC_EndWrite
       BNE LAB5B	; Error occured
       PLA
       STA &B3
       PLA
       STA &B2
ELSE
.LAB76 LDA (&BC),Y      ;; Get byte from buffer
       STA HDDBASE+0	;; Send to hard drive
       INY
       BNE LAB76        ;; Loop for 256 bytes
ENDIF
       LDA #&01
IF USE6502
       ORA &CD		;; Reset 'files being updated' bit
       STA &CD
ELSE
       TSB &CD		;; Reset 'files being updated' bit
ENDIF
       DEY
IF HD_SCSI
       STY HDDBASE+3	;; Set &FC43 to &FF
ENDIF
IF HD_IDE
       NOP              ;; Don't trample on IDE register
       NOP
       NOP
ENDIF
.LAB86 LDX &C1		;; Restore X, offset to channel info
;IF HD_MMC
;.LAB89			;; Null IRQ routine
;ENDIF
.LAB88 RTS
;;
;; Service 5 - Interupt occured
;; ============================
.LAB89
IF NOT(HD_SCSI)
	RTS		;; Remove IRQ routine
ENDIF
IF HD_IDE
.UpdateDrive
       LDA &85          ;; Merge with current drive
       ORA &C317
       STA &85
       STA &C333        ;; Store for any error
       LDA #&7F
       RTS
.GetResult
       LDA &FC47        ;; Get IDE result
       AND #&21
       BEQ GetResOk
       LDA &FC41        ;; Get IDE error code, CS already set
       LDX #&FF
.GetResLp
       INX              ;; Translate result code
       ROR A
       BCC GetResLp
       LDA ResultCodes,X
.GetResOk
       RTS
       EQUB 0
       EQUD 0,0
ENDIF
IF HD_SCSI
IF IRQFIX
	CPX &0DBC	;; Check XFILEV ROM number
	BNE LAB9A	;; I'm not current filing system, don't trample on w/s
ENDIF
       LDA &CD          ;; Get flags
       AND #&21         ;; Check for hard drive+files being ensured
       CMP #&21
       BNE LAB98        ;; No hard drive or no files being ensured
       JSR L806F        ;; Get SCSI status
       CMP #&F2
       BEQ LAB9B
.LAB98 LDA #&05         ;; Return from service call
.LAB9A RTS
;;
.LAB9B
IF USE6502
	TYA
	PHA
ELSE
	PHY
ENDIF
       LDA #&00
       STA HDDBASE+3	; Send something to SCSI
IF USE6502
	ROR &CD
	CLC
	ROL &CD		; Clear 'files being ensured'
ELSE
	LDA #&01
	TRB &CD		; Clear 'files being ensured'
ENDIF
       LDA HDDBASE+0
       JSR L8332
       ORA HDDBASE+0	; Get SCSI result
       STA &C331-WS	; Save for error handler later
       JMP L9DB4        ; Restore Y,X, claim call
ENDIF


; Check for data loss
; ===================
; IDE and MMC don't have IRQ handlers, this never happens
IF NOT(HD_MMC)
.LABB4 LDA &C331-WS	; Get SCSI result from IRQ handler
       BEQ LABE6        ; Ok, jump forward to exit
       LDA #&00
       STA &C331-WS	; Clear the flag
       LDX &C2D4-WS	; Get channel being used
IF OPTIMISE<3
	JSR L8374	; Generate 'Data lost' error with X=channel
	EQUB &CA	; ERR=202
	EQUS "Data lost, channel"
	EQUB &00
ELSE
	STX &C2D5-WS	; Store channel for error generation
	JSR L8372	; Generate 'Data lost' error +' on channel NNN'
	EQUB &CA	; ERR=202
	EQUS "Data lost"
	EQUB &00
ENDIF
ENDIF

; Get pointer to channel buffer
; -----------------------------
.LABD8 TXA
       STX &C2A1-WS
       LSR A
       LSR A
       ADC #&C9-WS/256
       STA &BF		; &BE/F=>buffer at &C900+256*handle
       LDA #&00
       STA &BE
.LABE6 RTS
;;
;;
.LABE7 LDX #&10
       STX &C295-WS
       TAY
.LABED LDA &C204-WS,X
       AND #&01
       BEQ LABF7
       STX &C295-WS
.LABF7 LDA &C204-WS,X
       BPL LAC71
       LDA &C201-WS,X
       CMP &C296-WS
       BNE LAC71
       LDA &C202-WS,X
       CMP &C297-WS
       BNE LAC71
       LDA &C203-WS,X
       CMP &C298-WS
       BNE LAC71
       JSR LABD8
.LAC17 TYA
       LSR A
       AND #&40
       ORA &C204-WS,X
       ROR A
       AND #&E0
       ORA &CF
       PHP
       CLC
       ROL A
       STA &C204-WS,X
       PLP
       BCC LAC4A
       LDY #&10
.LAC2E LDA &C204-WS,Y
       BNE LAC3A
       LDA #&01
       STA &C204-WS,Y
       BNE LAC6E
.LAC3A DEY
       DEY
       DEY
       DEY
       BPL LAC2E
       JSR LAD04
       ROR &C204-WS,X
       SEC
       ROL &C204-WS,X
.LAC4A INX
       INX
       INX
       INX
       CPX #&11
       BCC LAC54
       LDX #&00
.LAC54 LDA &C204-WS,X
       LSR A
       BEQ LAC6E
       BCC LAC6E
       CLC
       ROL A
       STA &C204-WS,X
       JSR LAD04
       JSR LAD04
       ROR &C204-WS,X
       SEC
       ROL &C204-WS,X
.LAC6E JMP LAB03
;;
.LAC71 DEX
       DEX
       DEX
       DEX
       BMI LAC7A
       JMP LABED
;;
.LAC7A LDX &C295-WS
       LDA &C296-WS
       STA &C201-WS,X
       STA &C2D0-WS
       LDA &C297-WS
       STA &C202-WS,X
       STA &C2D1-WS
       LDA &C298-WS
       STA &C203-WS,X
       STA &C2D2-WS
       JSR LABD8
       LDA &C298-WS
       JSR LB56C
       STY &B1
       STX &B0
       JSR L8099
.LACA8 LDX &B0
IF FLOPPY
       LDA &CD		;; Get ADFS status byte
       AND #&20		;; Is hard drive present?
       BEQ LACB5
ENDIF
       LDA &C203-WS,X
       BPL LACC1
IF FLOPPY
.LACB5 JSR LBA54
       BEQ LACDA
ENDIF
.LACBA DEC &CE          ;; Decrement retries
       BPL LACA8        ;; Loop to rey again
       JMP L82BD        ;; Generate a disk error
;;
;; BGET from hard drive
;; --------------------
.LACC1 LDA #&08         ;; &08 - READ
       JSR LAAD9        ;; Send command block to hard drive
IF HD_IDE
       JSR L8332        ;; Wait for hard drive not busy
       NOP
       NOP
       LDY #&00
ENDIF
IF HD_SCSI
       JSR L8332        ;; Wait for hard drive not busy
       BMI LACD5        ;; If SCSI is writing, finish
       LDY #&00
ENDIF
IF HD_MMC     
       BNE LACD5	; Error
       LDA &B2
       PHA
       LDA &B3
       PHA
       LDA &BE
       STA &B2
       LDA &BF
       STA &B3
       JSR MMC_StartRead
       BNE LACD5	; Error
       JSR MMC_Read256
       JSR MMC_16Clocks	;; ignore CRC
       PLA
       STA &B3
       PLA
       STA &B2
ENDIF
IF HD_SCSI OR HD_IDE
.LACCD LDA HDDBASE+0	;; Get byte from hard drive
       STA (&BE),Y      ;; Store to buffer
       INY
       BNE LACCD        ;; Loop for 256 bytes
ENDIF
.LACD5 JSR L81AD        ;; Release, get result
       BNE LACBA        ;; Retry if error occured
.LACDA LDX &B0          ;; Restore X & Y
       LDY &B1
       LDA #&81
       STA &C204-WS,X
       JMP LAC17
;;
.LACE6 LDX #&10
.LACE8 LDA &C204-WS,X
       AND #&01
       BNE LAD24
       DEX
       DEX
       DEX
       DEX
       BPL LACE8
       JMP LA76E
;;
.LACF8 JSR L836B
       EQUB &DE         ;; ERR=222
       EQUS "Channel"
       EQUB &00
;;
.LAD04 DEX
       DEX
       DEX
       DEX
       BPL LAD0C
       LDX #&10
.LAD0C RTS
;;
;; Check channel and get channel flags
;; -----------------------------------
.LAD0D STY &C2          ;; Save channel
       STY &C2D5-WS
       CPY #&3A         ;; Check channel is in range
       BCS LACF8        ;; Too high - error
       TYA
       SEC
       SBC #&30
       BCC LACF8        ;; Too low - error
       STA &CF          ;; Store channel offset
       TAX
       LDA &C3AC-WS,X	;; Get channel flags
       BEQ LACF8        ;; Channel not open - error
.LAD24 RTS
;;
;; &C3AC,X channel flags
;; &C334,X
;; &C33E,X
;; &C348,X
;; &C352,X
;; &C35C,X
;; &C366,X
;; &C370,X
;; &C37A,X
;;
;; Compare something
;; -----------------
.LAD25 LDX &CF          ;; Get channel offset
       LDA &C334-WS,X
       CMP &C35C-WS,X	;; Compare something
       BNE LAD48        ;; Different, so end with NE+CC/CS
       LDA &C33E-WS,X
       CMP &C366-WS,X	;; Compare something
       BNE LAD48        ;; Different, so end with NE+CC/CS
       LDA &C348-WS,X
       CMP &C370-WS,X	;; Compare something
       BNE LAD48        ;; Different, so end with NE+CC/CS
       LDA &C352-WS,X
       CMP &C37A-WS,X	;; Compare something
       BNE LAD48        ;; Different, so end with NE+CC/CS
       CLC              ;; All same, set EQ+CC
.LAD48 RTS
;;
;; FSC 1 - Read EOF
;; ================
.LAD49 LDY &B4
       JSR LAD0D
       ROR A
       BCS LAD5A
       JSR LA77F
       JSR LB1E9
       JSR LAD25
.LAD5A LDX #&00
       BCS LAD5F
       DEX
.LAD5F
IF TARGETOS>2
	LDY &B5
ENDIF
       RTS
;;
.LAD62 LDA &C3AC-WS,X
       AND #&C8
       STA &C3AC-WS,X	; Clear 'pending EOF' flag
       JSR L836B	; Generate an error
       EQUB &DF		; ERR=223
       EQUS "EOF"
       EQUB &00
;;
;; OSBGET
;; ======
.LAD72 STX &C3          ;; Save X
       JSR LAD0D        ;; Check channel and get flags
       ROR A
       BCS LAD9C
       AND #&04         ;; Gone past EOF?
       BNE LAD62        ;; Generate EOF error
       JSR LAD25        ;; Compare something
       BCS LAD9C        ;; CS+NE, ok to read byte
       BNE LAD62        ;; Not same, so generate 'EOF' error
       JSR LA77F        ;; Check various checksums
       LDX &CF          ;; Get offset to channel
       LDA &C3AC-WS,X	;; Get channel flag
       AND #&C0
       ORA #&08         ;; Set 'pending EOF' flag, next call will error
       STA &C3AC-WS,X
IF OPTIMISE<6
	LDY &C2		; Restore Y
	LDX &C3		; Restore X
	SEC		; Return 'EOF met'
	LDA #&FE	; EOF value
	RTS		; Return
ELSE
	LDA #&FE	; EOF value
	SEC		; Return 'EOF met'
	BCS LADCE	; Restore X,Y and return
ENDIF

;;
;; Read byte from channel
;; ----------------------
.LAD9C LDX &CF          ;; Get channel offset
IF OPTIMISE<4
       CLC
       LDA &C3CA-WS,X
       ADC &C370-WS,X
       STA &C296-WS
       LDA &C3C0-WS,X
       ADC &C366-WS,X
       STA &C297-WS
       LDA &C3B6-WS,X
       ADC &C35C-WS,X
       STA &C298-WS	; &C296/7/8=&C3CA/B/C,X+&C370/1/2,X
       LDA #&40
       JSR LABE7	; Manipulate various things
       LDX &CF
       LDY &C37A-WS,X	; Y=low byte of PTR, offset into buffer
ELSE
       LDA #&40
       JSR ChannelUpdate
ENDIF
       LDA #&00
       STA &C2CF-WS
       JSR LB180
       LDA (&BE),Y      ;; Get byte from buffer
IF OPTIMISE>=6
	CLC		; Clear EOF flag
ENDIF
.LADCE	LDY &C2		; Restore Y
	LDX &C3		; Restore X
IF OPTIMISE<6
	CLC		; Return 'EOF not met'
ENDIF
	RTS		; Return

.LADD4 LDY #&02
.LADD6 LDA &C314-WS,Y
       STA &C230-WS,Y
       DEY
       BPL LADD6
       LDA &C317-WS
       STA &C233-WS
       LDX &CF
       LDA &C3B6-WS,X
       AND #&E0
       STA &C22F-WS
       LDA &C3E8-WS,X
       STA &C22C-WS
       LDA &C3DE-WS,X
       STA &C22D-WS
       LDA &C3D4-WS,X
       STA &C22E-WS
       JSR L89D8
       LDY #&02
.LAE06 LDA &C230-WS,Y
       STA &C22C-WS,Y
       DEY
       BPL LAE06
       LDA &C233-WS
       STA &C22F-WS
       JSR LB4DF
       LDX &CF
       LDA &C3CA-WS,X
       STA &C234-WS
       LDA &C3C0-WS,X
       STA &C235-WS
       LDA &C3B6-WS,X
       AND #&1F
       STA &C236-WS
       LDA #&05
       STA &B8
       LDA #&C4-WS/256
       STA &B9
       LDX &CF
.LAE38
IF USE65C12
	LDA (&B8)
ELSE
	LDY #&00
	LDA (&B8),Y
ENDIF
	BNE LAE44	; Not &00, exit
	STA &C3AC-WS,X
	JMP LA76E	; Jump to 'Bad sum' error
;;
.LAE44 LDY #&19
       LDA (&B8),Y
       CMP &C3F2-WS,X
       BNE LAE5B
       DEY
.LAE4E LDA (&B8),Y
       CMP &C21E-WS,Y
       BNE LAE5B
       DEY
       CPY #&16
       BCS LAE4E
       RTS
;;
.LAE5B LDA &B8
       CLC
       ADC #&1A
       STA &B8
       BCC LAE38
       INC &B9
       BCS LAE38

.LAE68
IF USE65C12
       STZ &C2B5-WS
ELSE
       LDA #&00
       STA &C2B5-WS
ENDIF
.LAE6D LDA &C22F-WS
       STA &C2BF-WS
       LDX #&02
.LAE75 LDA &C22C-WS,X
       STA &C2BC-WS,X
       DEX
       BPL LAE75
       LDA #&FF
       STA &C22E-WS
       STA &C22F-WS
       LDX &CF
       LDA &C384-WS,X
       CMP &C29D-WS
       BNE LAEA6
       LDA &C38E-WS,X
       CMP &C29C-WS
       BNE LAEA6
       LDA &C398-WS,X
       CMP &C29B-WS
       BNE LAEA6
       LDA &C3A2-WS,X
       CMP &C29A-WS
.LAEA6
IF TARGETOS=0
	BCC LAEC2
ELSE
	BCC LAED0
ENDIF
       LDA &C334-WS,X
       CMP &C29D-WS
       BNE LAECB
       LDA &C33E-WS,X
       CMP &C29C-WS
       BNE LAECB
       LDA &C348-WS,X
       CMP &C29B-WS
       BNE LAECB
       LDA &C352-WS,X
       CMP &C29A-WS
       BNE LAECB
.LAEC8 JMP LB0DA
;;
.LAECB BCS LAEC8
       JMP LAFE4

IF TARGETOS<3
.LAEC2
SEC                  :\ AEC2 38          8
LDA #&00             :\ AEC3 A9 00       ).
ADC &C29C-WS         :\ AEC5 6D 9C 10    m..
STA &C29E-WS         :\ AEC8 8D 9E 10    ...
LDA #&00             :\ AECB A9 00       ).
ADC &C29D-WS         :\ AECD 6D 9D 10    m..
STA &C29F-WS         :\ AED0 8D 9F 10    ...
BCC LAED0            :\ AED3 90 03       ..
JMP L867F            :\ Disk full error
ENDIF
;;
.LAED0 JSR LADD4
       LDA &C3A2-WS,X
       CMP #&01
       LDA &C398-WS,X
       ADC #&00
       STA &C237-WS
       LDA &C38E-WS,X
       ADC #&00
       STA &C238-WS
       LDA &C384-WS,X
       ADC #&00
       STA &C239-WS
IF TARGETOS>2
       JSR L84E1
IF USE6502
       LDA #0
       STA &C23D-WS
       STA &C23E-WS
       STA &C23F-WS
ELSE
       STZ &C23D-WS
       STZ &C23E-WS
       STZ &C23F-WS
ENDIF
       LDX &C1FE-WS
.LAEFF LDA &C23F-WS
       CMP &C0FF-WS,X
       BCC LAF1B
       BNE LAF2A
       LDA &C23E-WS
       CMP &C0FE-WS,X
       BCC LAF1B
       BNE LAF2A
       LDA &C23D-WS
       CMP &C0FD-WS,X
       BCS LAF2A
.LAF1B LDY #&02
.LAF1D LDA &C0FF-WS,X
       STA &C23D-WS,Y
       DEX
       DEY
       BPL LAF1D
       TXA
IF USE6502
       JMP LAF2D
ELSE
       BRA LAF2D
ENDIF
;;
.LAF2A DEX
       DEX
       DEX
.LAF2D BNE LAEFF
       LDX #&03
.LAF31 LDA &C23C-WS,X
       CMP &C29A-WS,X
       BNE LAF3F
       DEX
       BNE LAF31
       CPX &C29A-WS
.LAF3F LDA &C29C-WS
       LDY &C29D-WS
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
       BNE LAF4E
       INY
       BNE LAF4E
       JMP L867F
;;
.LAF4E BCC LAF5E
       CPY &C23F-WS
       BCC LAF5E
       BNE LAF67
       CMP &C23E-WS
       BCC LAF5E
       BNE LAF67
.LAF5E STY &C23F-WS
       STA &C23E-WS
IF USE6502
	LDA #0
	STA &C23D-WS
ELSE
	STZ &C23D-WS
ENDIF
ELSE
       LDA #0
       STA &C23D-WS
       LDA &C29E-WS
       STA &C23E-WS
       LDA &C29F-WS
       STA &C23F-WS
       JSR L84E1
ENDIF

.LAF67 JSR L865B
       LDY #&12
       LDA #&00
       LDX &CF
       STA (&B8),Y
       STA &C3A2-WS,X
       INY
IF TARGETOS>2
       LDA &C23D-WS
ENDIF
       STA (&B8),Y
       STA &C398-WS,X
IF TARGETOS=0
       LDA &C29E-WS
ELSE
       LDA &C23E-WS
ENDIF
       INY
       STA (&B8),Y
       STA &C38E-WS,X
IF TARGETOS=0
       LDA &C29F-WS
ELSE
       LDA &C23F-WS
ENDIF
       INY
       STA (&B8),Y
       STA &C384-WS,X
       LDA &C23A-WS
       INY
       STA (&B8),Y
       STA &C3CA-WS,X
       LDA &C23B-WS
       INY
       STA (&B8),Y
       STA &C3C0-WS,X
       LDA &C23C-WS
       INY
       STA (&B8),Y
       ORA &C317-WS
       STA &C3B6-WS,X
       JSR L8F91
IF USE6502
       LDA &CD
       AND #&F7
       STA &CD
ELSE
       LDA #&08
       TRB &CD
ENDIF
       LDA #&C4-WS/256
       STA &C260-WS
       LDA #&09
       STA &C261-WS
       LDX #&00
       LDY #&02
.LAFC3 LDA &C234-WS,Y
       STA &C2A2-WS,Y
       CMP &C23A-WS,Y
       BEQ LAFD2
       INX
       LDA &C23A-WS,Y
.LAFD2 STA &C2A8-WS,Y
       LDA &C237-WS,Y
       STA &C2A5-WS,Y
       DEY
       BPL LAFC3
       TXA
       BEQ LAFE4
       JSR L96AC
.LAFE4 LDA &C2B5-WS
       BEQ LAFEC
       JMP LB0BD
;;
.LAFEC LDX &CF
       CLC
       LDA &C348-WS,X
       ADC &C3CA-WS,X
       STA &C296-WS
       LDA &C33E-WS,X
       ADC &C3C0-WS,X
       STA &C297-WS
       LDA &C334-WS,X
       ADC &C3B6-WS,X
       STA &C298-WS
       LDA #&C0
       JSR LABE7
       LDX &CF
       LDY &C352-WS,X
       LDA #&00
.LB016 STA (&BE),Y
       INY
       BNE LB016
       LDA &C29B-WS
       CLC
       ADC &C3CA-WS,X
       STA &C234-WS
       LDA &C29C-WS
       ADC &C3C0-WS,X
       STA &C235-WS
       LDA &C29D-WS
       ADC &C3B6-WS,X
       STA &C236-WS
       LDA &C29A-WS
       BNE LB04F
       LDA &C234-WS
       BNE LB04C
       LDA &C235-WS
       BNE LB049
       DEC &C236-WS
.LB049 DEC &C235-WS
.LB04C DEC &C234-WS
.LB04F LDA &C234-WS
       CMP &C296-WS
       BNE LB06A
       LDA &C235-WS
       CMP &C297-WS
       BNE LB06A
       LDA &C236-WS
       CMP &C298-WS
       BNE LB06A
       JMP LB0BD
;;
.LB06A JSR L8328
       INC &C296-WS
       BNE LB07A
       INC &C297-WS
       BNE LB07A
       INC &C298-WS
.LB07A LDA #&40
       JSR LABE7
       LDY #&00
       TYA
.LB082 STA (&BE),Y
       INY
       BNE LB082
.LB087 LDX &C2A1-WS
       LDA #&C0
       ORA &C204-WS,X
       STA &C204-WS,X
       JSR LAB06
       LDA &C234-WS
       CMP &C201-WS,X
       BNE LB0AD
       LDA &C235-WS
       CMP &C202-WS,X
       BNE LB0AD
       LDA &C236-WS
       CMP &C203-WS,X
       BEQ LB0BD
.LB0AD INC &C201-WS,X
       BNE LB087
       INC &C202-WS,X
       BNE LB087
       INC &C203-WS,X
IF USE65C12
       BRA LB087
ELSE
       JMP LB087
ENDIF
;;
.LB0BD LDX &CF
       LDA &C29A-WS
       STA &C352-WS,X
       LDA &C29B-WS
       STA &C348-WS,X
       LDA &C29C-WS
       STA &C33E-WS,X
       LDA &C29D-WS
       STA &C334-WS,X
       JSR L89D8
.LB0DA LDA &C2BF-WS
       STA &C22F-WS
       LDX #&02
.LB0E2 LDA &C2BC-WS,X
       STA &C22C-WS,X
       DEX
       BPL LB0E2
       RTS
;;
;; OSBPUT
;; ======
.LB0EC STX &C3          ;; Save X
       PHA              ;; Save output byte
       JSR LAD0D        ;; Check channel and get flags
       LDY #&00
       STY &C2CF-WS
       TAY
       BMI LB112	;; Channel is writable
.LB0FA JSR L836B
       EQUB &C1         ;; ERR=193
       EQUS "Not open for update"
       EQUB &00
;;
.LB112 LDA &C3AC-WS,X
       AND #&07
       CMP #&06
       BCS LB14D
       CMP #&03
       BEQ LB14D
       LDA &C37A-WS,X
       SEC
       ADC #&00
       STA &C29A-WS
       LDA &C370-WS,X
       ADC #&00
       STA &C29B-WS
       LDA &C366-WS,X
       ADC #&00
       STA &C29C-WS
       LDA &C35C-WS,X
       ADC #&00
       STA &C29D-WS
       PLA
       JSR LA77F
       PHA
       DEC &C2CF-WS
       JSR LAE68
       LDX &CF
.LB14D
IF OPTIMISE<4
       CLC
       LDA &C3CA-WS,X
       ADC &C370-WS,X
       STA &C296-WS
       LDA &C3C0-WS,X
       ADC &C366-WS,X
       STA &C297-WS
       LDA &C3B6-WS,X
       ADC &C35C-WS,X
       STA &C298-WS
       LDA #&C0
       JSR LABE7
       LDX &CF
       LDY &C37A-WS,X
ELSE
       LDA #&C0
       JSR ChannelUpdate
ENDIF
       PLA
       STA (&BE),Y	; Store byte in buffer
       PHA
       JSR LB180
       PLA
       LDY &C2
       LDX &C3
.LB17F RTS

IF OPTIMISE>=4
.ChannelUpdate
       PHA
       CLC
       LDA &C3CA-WS,X
       ADC &C370-WS,X
       STA &C296-WS
       LDA &C3C0-WS,X
       ADC &C366-WS,X
       STA &C297-WS
       LDA &C3B6-WS,X
       ADC &C35C-WS,X
       STA &C298-WS	; &C296/7/8=&C3CA/B/C,X+&C370/1/2,X
       PLA
       JSR LABE7	; Manipulate various things
       LDX &CF
       LDY &C37A-WS,X	; Y=low byte of PTR, offset into buffer
       RTS
ENDIF

.LB180 LDX &CF
       INC &C37A-WS,X
       BNE LB17F
       BIT &C2CF-WS
       BMI LB18F
       JSR LA77F
.LB18F INC &C370-WS,X
       BNE LB19C
       INC &C366-WS,X
       BNE LB19C
       INC &C35C-WS,X
.LB19C JSR LB1E9
       PHA
       SEC
       LDA &C370-WS,X
       SBC &C348-WS,X
       LDA &C366-WS,X
       SBC &C33E-WS,X
       LDA &C35C-WS,X
       SBC &C334-WS,X
       BCC LB1DE
       LDA &C37A-WS,X
       CMP &C352-WS,X
       BNE LB1C1
       PLA
       ORA #&04
       PHA
.LB1C1 SEC
       LDA &C348-WS,X
       SBC &C398-WS,X
       LDA &C33E-WS,X
       SBC &C38E-WS,X
       LDA &C334-WS,X
       SBC &C384-WS,X
       BCC LB1D9
       PLA
       BNE LB1E1
.LB1D9 PLA
       ORA #&02
       BNE LB1E1
.LB1DE PLA
       ORA #&03
.LB1E1 BMI LB1E5
       AND #&F9
.LB1E5 STA &C3AC-WS,X
       RTS
;;
.LB1E9 LDX &CF          ;; Get channel offset
       LDA &C3AC-WS,X
       PHA
       AND #&04
       BEQ LB20B
       LDA &C37A-WS,X
       STA &C352-WS,X
       LDA &C370-WS,X
       STA &C348-WS,X
       LDA &C366-WS,X
       STA &C33E-WS,X
       LDA &C35C-WS,X
       STA &C334-WS,X
.LB20B PLA
       AND #&C0
       BNE LB1E5
.LB210 LDA #&00         ;; A=0 for CLOSE
       TAY              ;; CLOSE#0 - close all open channels
;;
;;
;; OSFIND - Open a file or close a channel
;; =======================================
.LB213 JSR LA77F        ;; Check checksums
       STX &C240-WS
       STX &B4
       STX &C5          ;; Store X -> filename
       STY &C4
       STY &C241-WS
       STY &B5          ;; Store Y -> filename
       AND #&C0         ;; Open or close?
       LDY #&00
       STY &C2D5-WS
       TAY              ;; Zero A and Y
       BNE LB231        ;; Jump ahead for open
       JMP LB3E0        ;; Jump to close
;;
;; OPEN
;; ----
.LB231 LDA &C332-WS        ;; Handle stored from *RUN?
       BEQ LB23E        ;; No, do a real OPEN
       LDY #&00
       STY &C332-WS        ;; Clear stored handle
       LDY &B5          ;; Restore Y
       RTS              ;; Return handle from *RUN
;;
;; Open a file
;; -----------
.LB23E LDX #&09         ;; Look for a spare channel
.LB240 LDA &C3AC-WS,X      ;; Check channel flags
       BEQ LB260        ;; Found a spare channel
       DEX              ;; Loop to next channel
       BPL LB240        ;; Keep going until run out of channels
       JSR L836B        ;; Generate an error
       EQUB &C0         ;; ERR=192
       EQUS "Too many open files"
       EQUB &00
;;
;; Found a spare channel
;; ---------------------
.LB260 STX &CF          ;; Store channel offset
       STY &C2A0-WS
       TYA
       BPL LB26B
       JMP LB33E
;;
.LB26B JSR L8FE8
       BEQ LB275
       LDA #&00
       JMP LB336
;
.LB275
IF OPTIMISE<4
       LDX #&09
.LB277 LDA &C3AC-WS,X
       BPL LB2AA
       LDA &C3B6-WS,X
       AND #&E0
       CMP &C317-WS
       BNE LB2AA
       LDA &C3E8-WS,X
       CMP &C314-WS
       BNE LB2AA
       LDA &C3DE-WS,X
       CMP &C315-WS
       BNE LB2AA
       LDA &C3D4-WS,X
       CMP &C316-WS
       BNE LB2AA
       LDY #&19
       LDA (&B6),Y
       CMP &C3F2-WS,X
       BNE LB2AA
       JMP L8D5E

.LB2AA DEX
       BPL LB277
ELSE
	LDA #&80	; Only check b7 of channel flags
	JSR CheckOpen	; Check if file not open
ENDIF
IF USE65C12
       LDA (&B6)	;; Check 'R' bit
ELSE
       LDY #&00
       LDA (&B6),Y	;; Check 'R' bit
ENDIF
       BMI LB2B6	;; 'R' set, file can be opened
       JMP L8BFB	;; 'R' not set, jump to error
.LB2B6 LDY #&12
       LDX &CF
       LDA (&B6),Y
       STA &C352-WS,X
       INY
       LDA (&B6),Y
       STA &C348-WS,X
       INY
       LDA (&B6),Y
       STA &C33E-WS,X
       INY
       LDA (&B6),Y
       STA &C334-WS,X
.LB2D1 LDY #&12
       LDX &CF
       LDA (&B6),Y
       STA &C3A2-WS,X
       INY
       LDA (&B6),Y
       STA &C398-WS,X
       INY
       LDA (&B6),Y
       STA &C38E-WS,X
       INY
       LDA (&B6),Y
       STA &C384-WS,X
       INY
       LDA (&B6),Y
       STA &C3CA-WS,X
       INY
       LDA (&B6),Y
       STA &C3C0-WS,X
       INY
       LDA (&B6),Y
       ORA &C317-WS
       STA &C3B6-WS,X
       INY
       LDA (&B6),Y
       STA &C3F2-WS,X
       LDA &C314-WS
       STA &C3E8-WS,X
       LDA &C315-WS
       STA &C3DE-WS,X
       LDA &C316-WS
       STA &C3D4-WS,X
       LDA #&00
       STA &C37A-WS,X
       STA &C370-WS,X
       STA &C366-WS,X
       STA &C35C-WS,X
       LDA &C2A0-WS
       STA &C3AC-WS,X
       TXA
       CLC
       ADC #&30
       PHA
       JSR LB19C
       PLA
.LB336 JSR L89D8
       LDX &C5
       LDY &C4
       RTS
;;
.LB33E BIT &C2A0-WS
       BVC LB35B
       JSR L8FE8
       PHP
       LDA #&00
       PLP
       BNE LB336
       JSR L8D2C	; Check if file is open
       LDY #&01
       LDA (&B6),Y	; Check 'W' bit
       BMI LB358	; 'W' present, can open file for writing
.LB355 JMP L8BFB

.LB358 JMP LB275

.LB35B JSR L8DC8
       JSR L8FE8
       BNE LB36F
       JSR L8D1B
       LDY #&01
       LDA (&B6),Y
       BPL LB355
       JMP LB3CD
;;
.LB36F LDA #&00
       LDX #&0F
.LB373 STA &C242-WS,X
       DEX
       BPL LB373
       LDX &C1FE-WS
       LDA #&00
.LB37E ORA &C0FE-WS,X
       ORA &C0FF-WS,X
       LDY &C0FD-WS,X
       CPY &C24F-WS
       BCC LB38F
       STY &C24F-WS
.LB38F DEX
       DEX
       DEX
       BNE LB37E
       TAY
       BEQ LB39E
       STX &C24F-WS
       INX
       STX &C250-WS
.LB39E LDA #&FF
       STA &C246-WS
       STA &C247-WS
       STA &C248-WS
       STA &C249-WS
       LDX #&40
       STX &B8
       LDY #&C2-WS/256
       STY &B9
       JSR L89D8
       JSR L8F57
       JSR L8F91
       JSR L89D5
       LDA &C240-WS
       STA &B4
       LDA &C241-WS
       STA &B5
       JSR L8FE8
.LB3CD LDA #&00
       LDX &CF
       STA &C352-WS,X
       STA &C348-WS,X
       STA &C33E-WS,X
       STA &C334-WS,X
       JMP LB2D1
;;
;; CLOSE a channel
;; ===============
.LB3E0 LDY &C4          ;; Get handle
       BNE LB406        ;; Nonzero, close just this channel
IF TARGETOS<3
TXA                  :\ B388 8A          .
PHA                  :\ B389 48          H
LDA #&77             :\ B38A A9 77       )w
JSR OSBYTE           :\ B38C 20 F4 FF     t.
PLA                  :\ B38F 68          h
STA &C5              :\ B390 85 C5       .E
ENDIF
       LDX #&09         ;; Loop for all channels
.LB3E6 LDA &C3AC-WS,X	;; Get channel flag
       BNE LB3F7        ;; Jump to close this channel
.LB3EB DEX              ;; Loop for all channels
       BPL LB3E6
       JSR L8328        ;; Wait until ensuring complete
       LDA #&00         ;; Clear A
       LDX &C5          ;; Restore X
       TAY              ;; Clear Y
       RTS              ;; Returns with A and Y preserved
;;
;; Close a channel with X=offset
;; -----------------------------
.LB3F7 TXA
       CLC
       ADC #&30         ;; A=channel number for this offset
       STA &B5
       STX &CF          ;; Save X
       JSR LB409        ;; Close this channel
       LDX &CF          ;; Restore X
       BPL LB3EB        ;; Jump back into close-all loop
;;
;; Close a channel with Y=handle
;; -----------------------------
.LB406 JSR LAD0D        ;; Check channel and get flags
.LB409 JSR LB1E9        ;; Check something and set flags
       LDY &C3AC-WS,X      ;; Get flags
IF USE6502
	LDA #0
	STA &C3AC-WS,X      ;; Clear flags
ELSE
       STZ &C3AC-WS,X      ;; Clear flags
ENDIF
       TYA              ;; Pass flags to A
       BPL LB435        ;; Jump ahead if b7=0
       LDA &C352-WS,X
       CMP &C3A2-WS,X
       BNE LB442
       LDA &C348-WS,X
       CMP &C398-WS,X
       BNE LB442
       LDA &C33E-WS,X
       CMP &C38E-WS,X
       BNE LB442
       LDA &C334-WS,X
       CMP &C384-WS,X
       BNE LB442        ;; Jump ahead with difference
.LB435 JSR LAAB9        ;; Write buffer?
       JSR L89D8        ;; Do something with FSM
       LDA #&00
       LDY &C4
       LDX &C5
       RTS
;;
;; Update directory entry?
;; -----------------------
.LB442 JSR LADD4
       LDA &C352-WS,X
       CMP #&01
       LDA &C234-WS
       ADC &C348-WS,X
       STA &C234-WS
       LDA &C235-WS
       ADC &C33E-WS,X
       STA &C235-WS
       LDA &C236-WS
       ADC &C334-WS,X
       STA &C236-WS
       LDA &C3A2-WS,X
       CMP #&01
       LDA &C398-WS,X
       SBC &C348-WS,X
       STA &C237-WS
       LDA &C38E-WS,X
       SBC &C33E-WS,X
       STA &C238-WS
       LDA &C384-WS,X
       SBC &C334-WS,X
       STA &C239-WS
       LDA &C352-WS,X
       BNE LB497
       INC &C237-WS
       BNE LB497
       INC &C238-WS
       BNE LB497
       INC &C239-WS
.LB497 LDA &C352-WS,X
       LDY #&12
       STA (&B8),Y
       LDA &C348-WS,X
       INY
       STA (&B8),Y
       LDA &C33E-WS,X
       INY
       STA (&B8),Y
       LDA &C334-WS,X
       INY
       STA (&B8),Y
       JSR L84E1        ;; Calculate something in FSM
       JSR L8F91
       JMP LB435        ;; Jump back to write buffer
;;
.LB4B9 LDX #&09
.LB4BB LDA &C3AC-WS,X
       BEQ LB4CA
       LDA &C3B6-WS,X
       AND #&E0
       CMP &C317-WS
       BEQ LB4DF
.LB4CA DEX
       BPL LB4BB
;;
.LB4CD LDA &C317-WS
       JSR LB5C5
       LDA &C1FB-WS
       STA &C321-WS,X
       LDA &C1FC-WS
       STA &C322-WS,X
.LB4DF JSR LB510	; Check elapsed time
.LB4E2 LDA &C317-WS
       JSR LB5C5
       LDA &C1FB-WS
       CMP &C321-WS,X
       BNE LB4FF
       LDA &C1FC-WS
       CMP &C322-WS,X
       BNE LB4FF
       JSR LB560
       STA &C2C2-WS
       RTS
;;
.LB4FF JSR L836B
       EQUB &C8         ;; ERR=200
       EQUS "Disc changed"
       EQUB &00
;;
.LB510 LDA #&01
       LDX #&C8		; XY=>&C2C8
       LDY #&C2-WS/256
       JSR &FFF1	; Read TIME to &C2C8 in workspace
       LDX #&00
       LDY #&04
       SEC
.LB51E LDA &C2C8-WS,X	; Subtract from previous TIME
       PHA
       SBC &C2C3-WS,X
       STA &C2C8-WS,X
       PLA
       STA &C2C3-WS,X
       INX
       DEY
       BPL LB51E
       LDA &C2CC-WS	; Check b24-b39 of difference
       ORA &C2CB-WS
       ORA &C2CA-WS
       BNE LB542	; <>&00, more than &10000cs
       LDA &C2C9-WS	; Get difference b8-b15
       CMP #&02		; &200cs? 5.12s?
       BCC LB545	; <5.12s, return leaving &C2C2 unchanged
.LB542 STY &C2C2-WS	; >5.11s, set &C2C2 to &xx
.LB545 RTS

.LB546 JSR LB510	; Check elapsed time
       LDA &C317-WS
       JSR LB5C5
       JSR LB560
       EOR &C2C2-WS
       BEQ LB545
IF OPTIMISE<5
	LDX #<L8831	; Point to control block to load FSM
	LDY #>L8831
	JSR L82AE	; Load FSM
ELSE
	JSR LoadFSM
ENDIF
IF USE6502
       JMP LB4E2
ELSE
       BRA LB4E2
ENDIF

.LB560 LDA #&FF
       CLC
.LB563 ROL A
       DEX
       DEX
       BPL LB563
       AND &C2C2-WS
       RTS
;;
.LB56C AND #&E0
       STA &C2CD-WS
IF USE6502
	TXA
	PHA
	TYA
	PHA
ELSE
       PHX
       PHY
ENDIF
       JSR LB510	; Check elapsed time
       LDA &C2CD-WS
       JSR LB5C5
       JSR LB560
       EOR &C2C2-WS
       BEQ LB5C2
       LDA &C2CD-WS
IF USE65C12
       PHX
ELSE
       TAX
       PHA
ENDIF
       LDA &C317-WS
       STA &C2CD-WS
       LDY &C22F-WS
       CPY #&FF
       BNE LB59C
       STA &C22F-WS
       STY &C2CD-WS
.LB59C STX &C317-WS
       JSR LB546
       LDY &C2CD-WS
       STY &C317-WS
       CPY #&FF
       BNE LB5B5
       LDA &C22F-WS
       STA &C317-WS
       STY &C22F-WS
.LB5B5 PLA
       CMP &C317-WS
       BEQ LB5C2
IF OPTIMISE<5
	LDX #<L8831	; Point to control block to load FSM
	LDY #>L8831
	JSR L82AE
ELSE
	JSR LoadFSM
ENDIF
.LB5C2
IF USE6502
	PLA
	TAY
	PLA
	TAX
ELSE
	PLY
	PLX
ENDIF
       RTS
;;
.LB5C5 LSR A
       LSR A
       LSR A
       LSR A
       TAX
       RTS
;;
.LB5CB JSR LA77F
       STA &C2B4-WS
       STA &C2B5-WS
       STY &C7
       STX &C6
       LDY #&01
       LDX #&03
.LB5DC LDA (&C6),Y
       STA &C2B7-WS,Y
       INY
       DEX
       BPL LB5DC
       LDA &C2B4-WS
       CMP #&05
       BCC LB5F0
       JMP LB8DA
;;
.LB5EF RTS
;;
.LB5F0 TAY
       BEQ LB5EF
IF USE65C12
       LDA (&C6)
ELSE
       LDY #&00
       LDA (&C6),Y
ENDIF
       TAY
       JSR LAD0D
       PHP
       JSR LB1E9
       LDX &CF
       LDA &C3B6-WS,X
       JSR LB56C
       PLP
       BMI LB614
       LDA &C2B4-WS
       CMP #&03
       BCS LB614
       JMP LB0FA
;;
.LB614 LDA &C2B4-WS
       AND #&01
       BEQ LB629
       LDY #&0C
       LDX #&03
.LB61F LDA (&C6),Y
       STA &C8,X
       DEY
       DEX
       BPL LB61F
       LDA #&01
.LB629 LDY &C2
       LDX #&C8
       JSR LA9AB
       CLC
       LDX #&03
       LDY #&05
.LB635 LDA (&C6),Y
       ADC &00C3,Y
       STA &C295-WS,Y
       INY
       DEX
       BPL LB635
       LDA &C2B4-WS
       STA &C2B5-WS
       CMP #&03
       BCS LB64E
       JSR LAE6D
.LB64E LDY #&09
       LDX &CF
       LDA &C29A-WS
       STA &C37A-WS,X
       STA (&C6),Y
       INY
       LDA &C29B-WS
       STA &C370-WS,X
       STA (&C6),Y
       INY
       LDA &C29C-WS
       STA &C366-WS,X
       STA (&C6),Y
       INY
       LDA &C29D-WS
       STA &C35C-WS,X
       STA (&C6),Y
       LDA &C2B4-WS
       CMP #&03
       BCS LB690
.LB67C LDX #&03
       LDY #&05
.LB680 LDA (&C6),Y
       STA &C23B-WS,Y
       LDA #&00
       STA (&C6),Y
       INY
       DEX
       BPL LB680
       JMP LB6FE
;;
.LB690 JSR LAD25
       BCS LB67C
       BEQ LB67C
IF USE6502
       LDA #0
       STA &C2B5-WS
ELSE
       STZ &C2B5-WS
ENDIF
       LDX &CF
       SEC
       LDA &C352-WS,X
       SBC &C8
       STA &C240-WS
       LDA &C348-WS,X
       SBC &C9
       STA &C241-WS
       LDA &C33E-WS,X
       SBC &CA
       STA &C242-WS
       LDA &C334-WS,X
       SBC &CB
       STA &C243-WS
       LDX #&03
       LDY #&05
       SEC
.LB6C2 LDA (&C6),Y
       SBC &C23B-WS,Y
       STA (&C6),Y
       INY
       DEX
       BPL LB6C2
       LDX &CF
       LDA &C352-WS,X
       STA &C29A-WS
       STA &C37A-WS,X
       STA (&C6),Y
       INY
       LDA &C348-WS,X
       STA &C29B-WS
       STA &C370-WS,X
       STA (&C6),Y
       INY
       LDA &C33E-WS,X
       STA &C29C-WS
       STA &C366-WS,X
       STA (&C6),Y
       INY
       LDA &C334-WS,X
       STA &C29D-WS
       STA &C35C-WS,X
       STA (&C6),Y
.LB6FE LDY #&01
       LDX #&03
       CLC
.LB703 LDA &C23F-WS,Y
       ADC (&C6),Y
       STA (&C6),Y
       INY
       DEX
       BPL LB703
       LDA &C8
       BNE LB715
       JMP LB7A5
;;
.LB715 LDX &CF
       CLC
       LDA &C3CA-WS,X
       ADC &C9
       STA &C296-WS
       LDA &C3C0-WS,X
       ADC &CA
       STA &C297-WS
       LDA &C3B6-WS,X
       ADC &CB
       STA &C298-WS
       LDA #&02
       CMP &C2B4-WS
       LDA #&80
       ROR A
       JSR LABE7
       LDA &C8
       STA &C2B6-WS
IF USE6502
	LDA #0
	STA &C2B7-WS
ELSE
	STZ &C2B7-WS
ENDIF
       LDX #&02
.LB745 LDA &C29B-WS,X
       CMP &C9,X
       BNE LB768
       DEX
       BPL LB745
       LDA &C29A-WS
       STA &C2B7-WS
       JSR LB9CA
.LB758 JSR L89D8
       JSR LB19C
.LB75E LDA #&00
       CMP &C2B5-WS
       LDX &C6
       LDY &C7
       RTS
;;
.LB768 JSR LB9CA
       LDA #&00
       SEC
       SBC &C2B6-WS
       STA &C2B6-WS
       CLC
       ADC &C2B8-WS
       STA &C2B8-WS
       BCC LB78A
       INC &C2B9-WS
       BNE LB78A
       INC &C2BA-WS
       BNE LB78A
       INC &C2BB-WS
.LB78A SEC
       LDA &C240-WS
       SBC &C2B6-WS
       STA &C240-WS
       BCS LB7A5
       LDY #&01
.LB798 LDA &C240-WS,Y
       SBC #&00
       STA &C240-WS,Y
       BCS LB7A5
       INY
       BNE LB798
.LB7A5 LDA &C241-WS
       ORA &C242-WS
       ORA &C243-WS
       BNE LB7B3
       JMP LB82B
;;
.LB7B3 LDA #&01
       STA &C215-WS
       LDY #&03
.LB7BA LDA &C2B8-WS,Y
       STA &C216-WS,Y
       DEY
       BPL LB7BA
       LDA #&02
       CMP &C2B4-WS
       LDA #&02
       ROL A
       ROL A
       STA &C21A-WS
       LDX &CF
       LDA &C8
       CMP #&01
       LDA &C3CA-WS,X
       ADC &C9
       STA &C21D-WS
       LDA &C3C0-WS,X
       ADC &CA
       STA &C21C-WS
       LDA &C3B6-WS,X
       ADC &CB
       STA &C21B-WS
       LDY #&04
.LB7EF LDA &C313-WS,Y
       STA &C22B-WS,Y
       DEY
       BNE LB7EF
       STY &C317-WS
       STY &C21E-WS
       STY &C21F-WS
       STY &C220-WS
       CLC
       LDX #&02
.LB807 LDA &C241-WS,Y
       STA &C221-WS,Y
       ADC &C2B9-WS,Y
       STA &C2B9-WS,Y
       INY
       DEX
       BPL LB807
       JSR LAAB9
       JSR L8A42
       LDA &C22F-WS
       STA &C317-WS
       LDA #&FF
       STA &C22F-WS
       STA &C22E-WS
.LB82B LDA &C29A-WS
       BNE LB833
       JMP LB758
;;
.LB833 LDX &CF
       CLC
       LDA &C3CA-WS,X
       ADC &C29B-WS
       STA &C296-WS
       LDA &C3C0-WS,X
       ADC &C29C-WS
       STA &C297-WS
       LDA &C3B6-WS,X
       ADC &C29D-WS
       STA &C298-WS
       LDA #&02
       CMP &C2B4-WS
       LDA #&80
       ROR A
       JSR LABE7
IF USE6502
       LDA #0
       STA &C2B6-WS
ELSE
       STZ &C2B6-WS
ENDIF
       LDA &C29A-WS
       STA &C2B7-WS
       JSR LB9CA
       JMP LB758

IF OPTIMISE>=6
.CheckAddr
	BIT &CD		; Get ADFS status byte
	BPL ChkNoTube	; Exit with PL if no Tube
	LDA &C2BA-WS	; A=address &xxAAxxxx
	LDX &C2BB-WS	; X=address &AAxxxxxx
	JSR L8053	; Check for shadow screen
	LDA &C2BA-WS	; A=address &xxAAxxxx
	CMP #&FE	; If it &xxFExxxx - shadow screen or I/O?
	BCC ChkTube	; <&xxFExxxx - Tube transfer
	LDA &C2BB-WS	; A=address &AAxxxxxx
IF USE6502
        CMP #&FF	; Is it &FFxxxxxx?
ELSE
	INC A		; Is it &FFxxxxxx?
ENDIF
	BEQ ChkNoTube	; Exit with PL if I/O transfer, no Tube
.ChkTube
	LDA #&FF	; Exit with MI if Tube transfer
.ChkNoTube
	RTS
ENDIF

;;
.LB86B
IF OPTIMISE<6
	BIT &CD		; Get ADFS status byte
	BPL LB898	; Skip past if no Tube
	LDA &C2BA-WS
IF TARGETOS>2
	LDX &C2BB-WS
	JSR L8053	; Check for shadow screen
	LDA &C2BA-WS
	CMP #&FE
	BCC LB885
	LDA &C2BB-WS
	INC A
ELSE
CMP #&FE             :\ B82D C9 FE       I~
BCC LB885            :\ B82F 90 07       ..
LDA &C2BB-WS         :\ B831 AD BB 10    -;.
CMP #&FF             :\ B834 C9 FF       I.
ENDIF
	BEQ LB898
ELSE
	JSR CheckAddr	; Check transfer address
	BPL LB898	; Not a Tube transfer
ENDIF
.LB885 PHP
       SEI
       JSR L8032
IF USE6502
       LDA &CD
       ORA #&40
       STA &CD
ELSE
       LDA #&40
       TSB &CD
ENDIF
       LDA #&01
       LDX #&B8
       LDY #&C2-WS/256
       JSR &0406
       PLP
.LB898
IF USE6502
       LDA #0
       STA &BD
ELSE
       STZ &BD
ENDIF
       LDA &C2B8-WS
       STA &B2
       LDA &C2B9-WS
       STA &B3
       RTS
;;
.LB8A5 BIT &CD
       BVC LB8AD
IF HD_IDE
       JSR TubeStore  ;; Longer delay
ELSE
       STA TUBEIO
ENDIF
       RTS
;;
.LB8AD STY &BC
       LDY &BD
       STA (&B2),Y
       INC &BD
       BNE LB8B9
       INC &B3
.LB8B9 LDY &BC
       RTS
;;
.LB8BC LDA #&0A
       JSR LB8A5
       SEC
       LDX #&09
       LDY #&FF
.LB8C6 INY
       BCC LB8D3
       LDA (&B4),Y
       AND #&7F
       CMP #&21
       BCS LB8D3
       LDA #&20
.LB8D3 JSR LB8A5
       DEX
       BPL LB8C6
       RTS
;;
.LB8DA SBC #&05
       TAY
       BEQ LB8EB
       DEY
       BEQ LB92B
       DEY
       BEQ LB94F
       DEY
       BNE LB925
       JMP LB96A
;;
.LB8EB JSR LB86B
       LDY #&FF
.LB8F0 INY
       LDA &C8D9-WS,Y
       AND #&7F
       CMP #&20
       BCC LB8FE
       CPY #&13
       BNE LB8F0
.LB8FE TYA
       JSR LB8A5
       LDY #&FF
.LB904 INY
       LDA &C8D9-WS,Y
       AND #&7F
       CMP #&20
       BCC LB915
       JSR LB8A5
       CPY #&13
       BNE LB904
.LB915 LDA &C1FD-WS
       JSR LB8A5
       LDA &C317-WS
       ASL A
       ROL A
       ROL A
       ROL A
       JSR LB8A5
.LB925 JSR L803A
       JMP LB75E
;;
.LB92B JSR LB86B
       LDA #&01
       JSR LB8A5
       LDA &C317-WS
       JSR LB946
       LDA #&00		;; &B4/5=>&C300, CSDNAME
       STA &B4
       LDA #&C3-WS/256
       STA &B5
       JSR LB8BC
       BMI LB925
.LB946 ASL A
       ROL A
       ROL A
       ROL A
       ADC #&30
       JMP LB8A5
;;
.LB94F JSR LB86B
       LDA #&01
       JSR LB8A5
       LDA &C31B-WS
       JSR LB946
       LDA #&0A		;; &B4/5=>&C30A, LIBNAME
       STA &B4
       LDA #&C3-WS/256
       STA &B5
       JSR LB8BC
       BMI LB925
.LB96A JSR LB86B
       LDY #&00
       STY &C2B5-WS
       LDA &C8FA-WS
       STA (&C6),Y
       LDY #&05
       LDA (&C6),Y
       STA &B0
       BEQ LB925
       LDY #&09
       LDA (&C6),Y
       STA &B1
       CMP #&2F
       BCS LB925
       TAX
       CLC
       LDA #&05
       LDY #&C4-WS/256
.LB98F DEX
       BMI LB99A
       ADC #&1A
       BCC LB98F
       INY
       CLC
       BCC LB98F
.LB99A STY &B5
       STA &B4
.LB99E
IF USE65C12
	LDA (&B4)	; Check first character of directory entry
ELSE
	LDY #&00
	LDA (&B4),Y	; Check first character of directory entry
ENDIF
       STA &C2B5-WS
       BEQ LB9BB	; &00 - end of directory
       JSR LB8BC
       LDA &B4
       CLC
       ADC #&1A
       STA &B4
       BCC LB9B5
       INC &B5
.LB9B5 INC &B1
       DEC &B0
       BNE LB99E
.LB9BB LDY #&05
       LDA &B0
       STA (&C6),Y
       LDY #&09
       LDA &B1
       STA (&C6),Y
       JMP LB925
;;
.LB9CA LDA &C2B6-WS
       CMP &C2B7-WS
       BNE LB9D3
       RTS
;;
.LB9D3
IF TARGETOS=0
	PHP
	SEI
ENDIF
IF OPTIMISE<6
	BIT &CD		; Check ADFS status byte
	BPL LBA03	; Jump if no Tube present
IF TARGETOS>2
	LDA &C2BA-WS
	LDX &C2BB-WS
	JSR L8053	; Check for screen memory
ENDIF
	LDA &C2BA-WS
	CMP #&FE
	BCC LB9ED
	LDA &C2BB-WS
IF USE6502
	CMP #&FF
ELSE
	INC A
ENDIF
	BEQ LBA03
ELSE
	JSR CheckAddr	; Check transfer address
	BPL LBA03	; Not a Tube transfer
ENDIF
.LB9ED
IF USE6502
	LDA &CD
	ORA #&40
	STA &CD		;; Set bit 6 of status byte
ELSE
	LDA #&40
	TSB &CD		;; Set bit 6 of status byte
ENDIF
       JSR L8032	;; Check for Tube
       LDA &C2B4-WS
       CMP #&03
       LDA #&00
       ROL A
       LDX #&B8
       LDY #&C2-WS/256
       JSR &0406
.LBA03
IF TARGETOS=0
	PLP
ENDIF
	LDA &C2B8-WS
       SEC
       SBC &C2B6-WS
       STA &B2
       LDA &C2B9-WS
       SBC #&00
       STA &B3
       LDA &C2B4-WS
       CMP #&03
       LDY &C2B6-WS
       PHP
.LBA1C PLP
       BIT &CD
       BVS LBA2F
       BCC LBA29
       LDA (&BE),Y
       STA (&B2),Y
       BCS LBA40
.LBA29 LDA (&B2),Y
       STA (&BE),Y
       BCC LBA40
.LBA2F JSR L821B
       BCC LBA3B
       LDA (&BE),Y
       STA TUBEIO
       BCS LBA40
.LBA3B LDA TUBEIO
       STA (&BE),Y
.LBA40 INY
       PHP
       CPY &C2B7-WS
       BNE LBA1C
       PLP
       JMP L803A

IF TARGETOS=0
	BRK
ENDIF

IF FLOPPY
;; ACCESS FLOPPY CONTROLLER
;; ========================

;; Pass SCSI command to floppy controller
;; --------------------------------------
.LBA4B JMP LBB46	;; Do a SCSI action with floppy drive
.LBA4E JMP LBB57	;; Load a partial sector
.LBA51 JMP LBA5D
.LBA54 JMP LBA61
.LBA57 LDA #&FF
       STA &C2E4-WS
IF TARGETOS<3
	.LBA11
	LDA #&5A             :\ BA11 A9 5A       )Z
	STA FDCBASE+1        :\ BA13 8D C5 FC    .E|
	LDA FDCBASE+1        :\ BA16 AD C5 FC    -E|
	CMP #&5A             :\ BA19 C9 5A       IZ
	BNE LBA25            :\ BA1B D0 08       P.
	LDA DRVSEL           :\ BA1D AD C0 FC    -@|
	AND #&03             :\ BA20 29 03       ).
	BEQ LBA25            :\ BA22 F0 01       p.
	CLC                  :\ BA24 18          .
	.LBA25
ENDIF
       RTS
IF TARGETOS=0
	;; Electron floppy setup
	.LBA26
	STA &FCC4            :\ BA26 8D C4 FC    .D|
	LDY #&09             :\ BA29 A0 09        .
	.LBA2B
	DEY                  :\ BA2B 88          .
	BNE LBA2B            :\ BA2C D0 FD       P}
	TXA                  :\ BA2E 8A          .
	BEQ LBA7A            :\ BA2F F0 49       pI
	BIT &A1              :\ BA31 24 A1       $!
	BMI LBA52            :\ BA33 30 1D       0.
	JMP (&0D10)          :\ BA35 6C 10 0D    l..
 
	.LBA38
	LDA &FCC4            :\ BA38 AD C4 FC    -D|
	ROR A                :\ BA3B 6A          j
	BCC LBA4A            :\ BA3C 90 0C       ..
	ROR A                :\ BA3E 6A          j
	BCC LBA38            :\ BA3F 90 F7       .w
	STX &FCC7            :\ BA41 8E C7 FC    .G|
	INY                  :\ BA44 C8          H
	BEQ LBA38            :\ BA45 F0 F1       pq
	JMP (&0D10)          :\ BA47 6C 10 0D    l..
 
	.LBA4A
	ASL A                :\ BA4A 0A          .
	AND &0D15            :\ BA4B 2D 15 0D    -..
	BEQ XBA95            :\ BA4E F0 45       pE
	BNE LBA88            :\ BA50 D0 36       P6
	.LBA52
	LDA &FCC4            :\ BA52 AD C4 FC    -D|
	ROR A                :\ BA55 6A          j
	BCC LBA4A            :\ BA56 90 F2       .r
	ROR A                :\ BA58 6A          j
	BCC LBA52            :\ BA59 90 F7       .w
	LDA &FCC7            :\ BA5B AD C7 FC    -G|
	JMP (&0D10)          :\ BA5E 6C 10 0D    l..

	.XBA61 
	LDA &FCE5            :\ BA61 AD E5 FC    -e|
	TAX                  :\ BA64 AA          *
	JMP LBA38            :\ BA65 4C 38 BA    L8:
 
	.LBA68
	STA &FCE5            :\ BA68 8D E5 FC    .e|
	JMP LBA52            :\ BA6B 4C 52 BA    LR:
 
	.LBA6E
	STA (&CE),Y          :\ BA6E 91 CE       .N
	INY                  :\ BA70 C8          H
	JMP LBA52            :\ BA71 4C 52 BA    LR:
 
	.LBA74
	LDA (&CE),Y          :\ BA74 B1 CE       1N
	TAX                  :\ BA76 AA          *
	JMP LBA38            :\ BA77 4C 38 BA    L8:
 
	.LBA7A
	LDA &FCC4            :\ BA7A AD C4 FC    -D|  | extra code to allow Escape
	ROR A                :\ BA7D 6A          j
	BCS LBA7A            :\ BA7E B0 FA       0z
	ROL A                :\ BA80 2A          *
	AND &0D15            :\ BA81 2D 15 0D    -..
	AND #&FB             :\ BA84 29 FB       ){
	BEQ LBA97            :\ BA86 F0 0F       p.
	.LBA88
	STA &A0              :\ BA88 85 A0       . 
	ROR &A1              :\ BA8A 66 A1       f!
	SEC                  :\ BA8C 38          8
	ROL &A1              :\ BA8D 26 A1       &!
	.LBA8F
	ROR &A2              :\ BA8F 66 A2       f"
	SEC                  :\ BA91 38          8
	ROL &A2              :\ BA92 26 A2       &"
	RTS                  :\ BA94 60          `
 
	.XBA95
	INC &CF              :\ BA95 E6 CF       fO
	.LBA97
	LDA &0D5D            :\ BA97 AD 5D 0D    -].
	AND #&10             :\ BA9A 29 10       ).
	BEQ LBAAE            :\ BA9C F0 10       p.
	BIT &FF              :\ BA9E 24 FF       $.
	BPL LBAAE            :\ BAA0 10 0C       ..
	LDA #&00             :\ BAA2 A9 00       ).
	STA &FCC0            :\ BAA4 8D C0 FC    .@|
	LDA #&6F             :\ BAA7 A9 6F       )o
	STA &A0              :\ BAA9 85 A0       . 
	JMP LBFAE            :\ BAAB 4C AE BF    L.?
 
	.LBAAE
	BIT &A2              :\ BAAE 24 A2       $"
	BVC LBA8F            :\ BAB0 50 DD       P]
	JSR LBE7F            :\ BAB2 20 7F BE     .>  | optimised RTS
	RTS                  :\ BAB5 60          `
 
	.LBCE5
	.LBAB6
	LDX #&00             :\ BAB6 A2 00       ".
	BEQ LBABC            :\ BAB8 F0 02       p.
	.LBABA
	LDX #&FF             :\ BABA A2 FF       ".
	.LBABC
	JSR LBA26            :\ BABC 20 26 BA     &:
	LDA &A2              :\ BABF A5 A2       %"
	ROR A                :\ BAC1 6A          j
	LDA &A6              :\ BAC2 A5 A6       %&
	BCC LBABA            :\ BAC4 90 F4       .t
	.LBAC6
	RTS                  :\ BAC6 60          `
 
	.LBAC7
	BIT &CD              :\ BAC7 24 CD       $M
	BVC LBAF4            :\ BAC9 50 29       P)
	LDA &A1              :\ BACB A5 A1       %!
	AND #&FD             :\ BACD 29 FD       )}
	STA &A1              :\ BACF 85 A1       .!
	ROL A                :\ BAD1 2A          *
	LDA #&00             :\ BAD2 A9 00       ).
	ROL A                :\ BAD4 2A          *
	LDY #&C2-WS/256      :\ BAD5 A0 10        .
	LDX #&27             :\ BAD7 A2 27       "'
	JSR &0406            :\ BAD9 20 06 04     ..
	LDA &A1              :\ BADC A5 A1       %!
	AND #&10             :\ BADE 29 10       ).
	BEQ LBB1F            :\ BAE0 F0 3D       p=
	BIT &A1              :\ BAE2 24 A1       $!
	BMI LBAED            :\ BAE4 30 07       0.
	LDX #<XBA61          :\ BAE6 A2 61       "a
	LDY #>XBA61          :\ BAE8 A0 BA        :
	JMP LBB03            :\ BAEA 4C 03 BB    L.;  | optimised
 
	.LBAED
	LDX #<LBA68          :\ BAED A2 68       "h
	LDY #>LBA68          :\ BAEF A0 BA        :
	JMP LBB03            :\ BAF1 4C 03 BB    L.;  | optimised
 
	.LBAF4
	BIT &A1              :\ BAF4 24 A1       $!
	BMI LBAFF            :\ BAF6 30 07       0.
	LDX #<LBA74          :\ BAF8 A2 74       "t
	LDY #>LBA74          :\ BAFA A0 BA        :
	JMP LBB03            :\ BAFC 4C 03 BB    L.;  | optimised
 
	.LBAFF
	LDX #<LBA6E          :\ BAFF A2 6E       "n
	LDY #>LBA6E          :\ BB01 A0 BA        :
	.LBB03
	STX &0D10            :\ BB03 8E 10 0D    ...
	STY &0D11            :\ BB06 8C 11 0D    ...
	LDY #&01             :\ BB09 A0 01        .
	LDA (&B0),Y          :\ BB0B B1 B0       10
	STA &CE              :\ BB0D 85 CE       .N
	INY                  :\ BB0F C8          H
	LDA (&B0),Y          :\ BB10 B1 B0       10
	STA &CF              :\ BB12 85 CF       .O
	LDX #&1C             :\ BB14 A2 1C       ".
	BIT &A1              :\ BB16 24 A1       $!
	BMI LBB1C            :\ BB18 30 02       0.
	LDX #&5C             :\ BB1A A2 5C       "\
	.LBB1C
	STX &0D15            :\ BB1C 8E 15 0D    ...
	.LBB1F
	RTS                  :\ BB1F 60          `
 
	.LBB20
	PHP                  :\ BB20 08          .
	PLA                  :\ BB21 68          h
	STA &0D16            :\ BB22 8D 16 0D    ...
	SEI                  :\ BB25 78          x
	LDA &CE              :\ BB26 A5 CE       %N
	STA &0D13            :\ BB28 8D 13 0D    ...
	LDA &CF              :\ BB2B A5 CF       %O
	STA &0D14            :\ BB2D 8D 14 0D    ...
	LDX #&01             :\ BB30 A2 01       ".   | blank palette
	LDA #&73             :\ BB32 A9 73       )s   | subroutine
	JSR OSBYTE           :\ BB34 20 F4 FF     t.  |
	LDX #&00             :\ BB37 A2 00       ".   |
	LDY #&FF             :\ BB39 A0 FF        .   |
	LDA #&F2             :\ BB3B A9 F2       )r   |
	JSR OSBYTE           :\ BB3D 20 F4 FF     t.  | copy of ULA screen setting
	TXA                  :\ BB40 8A          .    |
	STA &0D12            :\ BB41 8D 12 0D    ...
	AND #&F9             :\ BB44 29 F9       )y   | drop cassette/sound bits
	TAX                  :\ BB46 AA          *    | save it
	AND #&20             :\ BB47 29 20       )    | check MODE 4/5/6/7
	BNE LBB4F            :\ BB49 D0 04       P.   | skip to keep it
	TXA                  :\ BB4B 8A          .
	ORA #&30             :\ BB4C 09 30       .0   | change MODE 0-3 to 4-7
	TAX                  :\ BB4E AA          *
	.LBB4F
	STX &FE07            :\ BB4F 8E 07 FE    ..~  | change MODE, stop sound
	RTS                  :\ BB52 60          `
 
	.LBB53
	LDA &0D12            :\ BB53 AD 12 0D    -..  | get old screen settings
	STA &FE07            :\ BB56 8D 07 FE    ..~  | restore screen setting
	LDX #&00             :\ BB59 A2 00       ".   | restore palette
	LDA #&73             :\ BB5B A9 73       )s   | subroutine
	JSR OSBYTE           :\ BB5D 20 F4 FF     t.  |
	LDA &0D13            :\ BB60 AD 13 0D    -..
	STA &CE              :\ BB63 85 CE       .N
	LDA &0D14            :\ BB65 AD 14 0D    -..
	STA &CF              :\ BB68 85 CF       .O
	LDA &0D16            :\ BB6A AD 16 0D    -..
	PHA                  :\ BB6D 48          H
	PLP                  :\ BB6E 28          (
	RTS                  :\ BB6F 60          `
	;;;;; Electron setup
ENDIF
;;
.LBA5D LDA #&40
       BNE LBA63
.LBA61 LDA #&C0
.LBA63 STA &C2E0-WS
       TXA
       TSX
       STX &C2E7-WS
       PHA
IF TARGETOS=0
       JSR LBB20
ENDIF
       JSR LBBDE	; Set drive speed
       JSR LBBBE
IF USE6502
	PLA
	TAX
ELSE
       PLX
ENDIF
       BIT &A1
       BMI LBA83
IF TARGETOS=0
		LDA &BC              :\ BB8E A5 BC       %<
		STA &CE              :\ BB90 85 CE       .N
		LDA &BD              :\ BB92 A5 BD       %=
		STA &CF              :\ BB94 85 CF       .O
		BNE LBBA0            :\ BB96 D0 08       P.
		.LBA83
		LDA &BE              :\ BB98 A5 BE       %>
		STA &CE              :\ BB9A 85 CE       .N
		LDA &BF              :\ BB9C A5 BF       %?
		STA &CF              :\ BB9E 85 CF       .O
		.LBBA0
ELSE
	        LDA &BC
	        STA &0D0B
	        LDA &BD
	        STA &0D0C
	        BNE LBA8D
		.LBA83
		LDA &BE
	        STA &0D0E
	        LDA &BF
	        STA &0D0F
ENDIF
.LBA8D LDA &C203-WS,X
       PHA
       AND #&1F
       BEQ LBA99
.LBA95 PLA
       JMP LBF6F
;;
.LBA99 PLA
       PHA
       AND #&40
       BNE LBA95
       PLA
       AND #&20
       BNE LBAA8
IF TARGETOS=0
		LDA #&21
		BNE LBBBD
	.LBAA8	LDA #&22
	.LBBBD	STA &0D5E
ELSE
	       LDA #&05
	       BNE LBAAA
	.LBAA8 LDA #&06
	.LBAAA STA &0D5E
	IF USE6502
	       LDA &C2E4-WS
	       ORA #&01
	       STA &C2E4-WS
	ELSE
	       LDA #&01
	       TSB &C2E4-WS
	ENDIF
ENDIF
       LDA &C201-WS,X
       PHA
       LDA &C202-WS,X
       TAX
       PLA
IF OPTIMISE<5
	LDY #&FF
	JSR LBFAB
	STA &A4
	STY &A5
	TYA
	SEC
	SBC #&50
	BMI LBACF
	STA &A5
	JSR LBD40 ;;-->where?
ELSE
	JSR GetSideTrackSector
ENDIF
.LBACF LDA &0D5E
       STA DRVSEL	;; Drive control register
       ROR A
       BCC LBAE4
       LDA &C2E5-WS
       STA &A3
       BIT &C2E4-WS
       BPL LBAF1
       BMI LBAEE
.LBAE4 LDA &C2E6-WS
       STA &A3
       BIT &C2E4-WS
       BVC LBAF1
.LBAEE JSR LBD55
.LBAF1 JSR LBAFA
       JSR LBD1E
       JMP LBFB7
;;
.LBAFA JSR LBD46
       LDX #&00
       JSR LBB3B
       INX
       JSR LBB3B
       INX
       JSR LBB3B
       CMP &A3
IF TARGETOS=0
		LDA #&14
		ORA &0D5C
ELSE
	       BEQ LBB26
	IF USE6502
	       LDA &C2E4-WS
	       ORA #&01
	       STA &C2E4-WS
	ELSE
	       LDA #&01
	       TSB &C2E4-WS
	ENDIF
	       LDA #&14
	IF OPTIMISE<6
		ORA &0D5C
		STA FDCBASE+0	; FDC Status/Command
	ELSE
		JSR SetDriveCommand
	ENDIF
ENDIF
       JSR LBCE5
       LDA &A1
       ROR A
       BCC LBB26
.LBB23 JMP LBFB7
 ;;;;
.LBB26 LDA &A5
       STA &A3
       BIT &A1
       BVS LBB38
       LDY #&05
       LDA (&B0),Y	;; Command
       CMP #&0B
       BNE LBB38
       BEQ LBB23
.LBB38 JMP LBD46
;;
.LBB3B LDA &A3,X
.LBB3D STA FDCBASE+1,X      ;; Store in FDC Track/Sector
       CMP FDCBASE+1,X      ;; Keep storing until it stays there
IF TARGETOS=0
       BNE LBB3B
ELSE
       BNE LBB3D
ENDIF
       RTS

;; Access Floppy Disk Controller
;; -----------------------------
.LBB46	TSX
	STX &C2E7-WS	; Save stack pointer
IF TARGETOS=0
	JSR LBB20	; Reduce screen bandwidth
ENDIF
       LDA #&10
       STA &C2E0-WS
       JSR LBB72	; Check and set up address, command, sector, track
       JSR LBDBA
       BEQ LBB23	; EQ, jump to restore and return disk result

; Enter here to load a partial sector
.LBB57 STA &C2E2-WS	; Store where to load partial sector to
       TSX
       STX &C2E7-WS
IF TARGETOS=0
	JSR LBB20	; Reduce screen bandwidth
ENDIF
       LDA #&C2-WS/256	; Point to copy of command block in workspace
       STA &B1
       LDA #&15
       STA &B0
IF USE6502
	LDA #0
	STA &C2E0-WS
ELSE
       STZ &C2E0-WS
ENDIF
       JSR LBB72
       JSR LBD6E
       JMP LBFB7	; Jump to restore and return disk result
;;
.LBB72
IF USE6502
	LDA #0
	STA &C2E3-WS
ELSE
	STZ &C2E3-WS
ENDIF
       LDY #&01         ;; Point to address
       LDA (&B0),Y
       STA &B2
       INY
       LDA (&B0),Y
       STA &B3          ;; &B2/3=>Address low word
       INY
       LDA (&B0),Y      ;; Address byte 3
       TAX
       INY
       LDA (&B0),Y      ;; Address byte 4
       INX
       BEQ LBB8D
       INX
       BNE LBB91
.LBB8D CMP #&FF
       BEQ LBB98
.LBB91 BIT &CD
       BPL LBB98
       JSR L8020
.LBB98 LDY #&05
       LDA (&B0),Y      ;; Get command
       CMP #&08
       BEQ LBBB0        ;; Jump with Read
       CMP #&0A
       BEQ LBBB5        ;; Jump with Write
       CMP #&0B
       BEQ LBBB0        ;; Jump with Seek
       LDA #&67         ;; Floppy error &27 'Unsupported command'
       STA &C2E3-WS	;; Store result in control block
       JMP LBFB7        ;; Jump to return with result=&67
			;; (&C2E0 AND &20)=0 so result in &A0 will not be copied to &C2E3
;
; Read from floppy
; ----------------
.LBBB0
IF USE6502
	ROL &C2E0-WS         :\ BCBE 2E E0 10    .`.
	SEC                  :\ BCC1 38          8
	ROR &C2E0-WS         :\ BCC2 6E E0 10    n`.
ELSE
	LDA #&80
	TSB &C2E0-WS	;; Set 'reading'
ENDIF
;
; Write to floppy
; ---------------
.LBBB5 JSR LBBDE	; Get disk settings from configuration
       JSR LBBBE	; Set up NMIs
       JMP LBF0A	; Jump to check sector and calculate track/sector
;
.LBBBE JSR LBC01	; Claim NMIs
       LDA &C2E8-WS
       STA &0D5C
IF USE6502
       LDA #0
       STA &A0		;; Clear error
       STA &A2
ELSE
       STZ &A0		;; Clear error
       STZ &A2
ENDIF
       LDA &C2E0-WS	;; b7=0=floppy write, 1=floppy read
       ORA #&20		;; b5=hardware has been accessed
       STA &C2E0-WS
       STA &A1
       LDA &CD
       STA &0D5D
IF TARGETOS=0
	JSR LBAC7
ELSE
       JSR LBC18	; Copy NMI code to NMI space
ENDIF
       RTS		; Don't optimise out to JMP

; Set disk stepping speed from configuration
; ------------------------------------------
; ADFS CMOS byte
;  b7    Floppy/Hard
;  b6    NoDir/Dir
;  b5    (Caps)
;  b4    (NoCaps)
;  b3    (ShCaps)
;  b2-b0 FDrive
;
.LBBDE
IF TARGETOS>2
	IF OPTIMISE<2
		STZ &0D56	; Set to zero
		STZ &C2E8-WS	; Set to zero
		LDX #&0B	; &0B=ADFS CMOS byte
		LDA #&A1	; &A1=Read CMOS
		JSR &FFF4	; Read ADFS CMOS byte
		TYA
		PHA
		AND #&02
		BEQ LBBF6
		LDA #&03
		STA &C2E8-WS	; If FDrive=2,3,6,7 set &C2E8=3
	.LBBF6	PLA
		AND #&01
		BEQ LBC00
		LDA #&02	; If FDrive=1,3,5,7 set &0D56=2
		STA &0D56
	ELSE
		JSR L9A7F	; Read ADFS CMOS byte
		PHA
		AND #&02
		BEQ LBBF6
		LDA #&03
	.LBBF6	STA &C2E8-WS	; If FDrive=2,3,6,7 set &C2E8=3
		PLA
		AND #&01
		ASL A
		STA &0D56	; If FDrive=1,3,5,7 set &0D56=2
	ENDIF
ELSE
	LDA #&FF             :\ BCF0 A9 FF       ).   | optimised
	LDX #&00             :\ BCF2 A2 00       ".   |
	TAY                  :\ BCF4 A8          (    |
	JSR OSBYTE           :\ BCF5 20 F4 FF     t.  |
	TXA                  :\ BCF8 8A          .    |
	EOR #&FF             :\ BCF9 49 FF       I.
	ROR A                :\ BCFB 6A          j    | move drive bits to b1-b0
	ROR A                :\ BCFC 6A          j
	ROR A                :\ BCFD 6A          j
	ROR A                :\ BCFE 6A          j
	PHA                  :\ BCFF 48          H
	AND #&03             :\ BD00 29 03       ).
	TAX                  :\ BD02 AA          *
	PLA                  :\ BD03 68          h
	ROR A                :\ BD04 6A          j
	AND #&02             :\ BD05 29 02       ).
	STA &0D56            :\ BD07 8D 56 0D    .V.
	STX &C2E8-WS         :\ BD0A 8E E8 10    .h.
ENDIF
.LBC00 RTS

; Claim NMI space
; ---------------
.LBC01 LDA #&8F
       LDX #&0C
       LDY #&FF
       JSR &FFF4        ;; Claim NMI space
       STY &C2E1-WS	;; Store previous owner's ID
       RTS

;; Release NMI space
;; -----------------
.LBC0E LDY &C2E1-WS	;; Get previous owner's ID
       LDA #&8F
       LDX #&0B
       JMP &FFF4	;; Release NMI

IF TARGETOS=0
		;;; Electron hardware
		.LBD1E
		.LBD25
		BIT &A1              :\ BD25 24 A1       $!
		BMI LBD36            :\ BD27 30 0D       0.
		LDA &A3              :\ BD29 A5 A3       %#
		CMP #&14             :\ BD2B C9 14       I.
		LDA #&A0             :\ BD2D A9 A0       ) 
		BCC LBD38            :\ BD2F 90 07       ..
		ORA &0D56            :\ BD31 0D 56 0D    .V.
		BNE LBD38            :\ BD34 D0 02       P.
		.LBD36
		LDA #&80             :\ BD36 A9 80       ).
		.LBD38
		JMP LBABA            :\ BD38 4C BA BA    L::
		 
		LDA &0D5E            :\ BD3B AD 5E 0D    -^.
		AND #&FB             :\ BD3E 29 FB       ){
		STA &0D5E            :\ BD40 8D 5E 0D    .^.
		RTS                  :\ BD43 60          `
		 
		.LBD40
		LDA &0D5E            :\ BD44 AD 5E 0D    -^.
		ORA #&04             :\ BD47 09 04       ..
		STA &0D5E            :\ BD49 8D 5E 0D    .^.
		RTS                  :\ BD4C 60          `
		 
		.LBD46
		ROR &A2              :\ BD4D 66 A2       f"
		CLC                  :\ BD4F 18          .
		ROL &A2              :\ BD50 26 A2       &"
		RTS                  :\ BD52 60          `
		 
		.LBD4B
		.LBD53
		LDA &A2              :\ BD53 A5 A2       %"
		AND #&F7             :\ BD55 29 F7       )w
		STA &A2              :\ BD57 85 A2       ."
		RTS                  :\ BD59 60          `
		 
		.LBD50
		LDA &A2              :\ BD5A A5 A2       %"
		AND #&FD             :\ BD5C 29 FD       )}
		STA &A2              :\ BD5E 85 A2       ."
		RTS                  :\ BD60 60          `
		 
		.LBD55
		LDA #&04             :\ BD61 A9 04       ).
		STA &A3              :\ BD63 85 A3       .#
		ORA &0D5C            :\ BD65 0D 5C 0D    .\.
		JMP LBAB6            :\ BD68 4C B6 BA    L6:
ENDIF

IF TARGETOS>0 
		;;
		;; Copy NMI code to NMI space
		;; --------------------------
		.LBC18 LDY #&44
		.LBC1A LDA LBCA0,Y	;; Copy NMI code to NMI space
		       STA &0D00,Y
		       DEY
		       BPL LBC1A
		       LDY #&01
		       LDA (&B0),Y
		       STA &0D0E	;; Set initial dest address
		       INY
		       LDA (&B0),Y
		       STA &0D0F
		       BIT &A1
		       BMI LBC39	;; Keep AND #&1F if reading
		       LDA #&5F		;; Change to AND #&5F for writing
		       STA &0D05
		.LBC39 BIT &CD
		       BVC LBC48	;; Jump if not Tube transfer
		       LDA &A1
		       AND #&FD		;; Clear bit 1 if Tube transfer
		       STA &A1
		       JSR LBC54
		       BMI LBC4B
		.LBC48 JSR LBC83	;; Modify code if writing
		.LBC4B STA &0D5F
		       LDA &F4
		       STA &0D32
		       RTS
		;;
		;;
		.LBC54 LDA &A1
		       ROL A		;; Copy write/read into Carry
		       LDA #&00
		       ROL A		;; A=0/1 for write/read
		       LDY #&C2
		       LDX #&27
		       JSR &0406	;; Start Tube transfer
		       LDA &A1
		       AND #&10
		       BEQ LBC76
		       BIT &A1
		       BMI LBC77	;; Jump to copy Tube Read code
		       LDY #&07
		.LBC6D LDA LBD0E,Y	;; Copy Tube Write code
		       STA &0D0A,Y
		       DEY
		       BPL LBC6D
		.LBC76 RTS
		;;
		.LBC77 LDY #&07
		.LBC79 LDA LBD16,Y	;; Copy Tube Read code
		       STA &0D0A,Y
		       DEY
		       BPL LBC79
		       RTS
		;;
		.LBC83 BIT &A1
		       BMI LBC9F	;; Exit if reading
		       LDY #&0D
		.LBC89 LDA LBD00,Y	; Change transfer code for writing
		       STA &0D0A,Y
		       DEY
		       BPL LBC89
		       LDY #&01
		       LDA (&B0),Y
		       STA &0D0B	; Set initial source address
		       INY
		       LDA (&B0),Y
		       STA &0D0C
		.LBC9F RTS
		
		; NMI code, copied to &0D00
		; -------------------------
		; DO NOT ATTEMPT TO OPTIMISE!
		.LBCA0 PHA
		       LDA FDCBASE+0    ;; FDC Status/Command
		       AND #&1F		;; #&1F or #&5F
		       CMP #&03
		       BNE LBCBA
		; vvvv this part changed for writing
		       LDA &FE2B        ;; FDC Data
		       STA &FFFF        ;; Replaced with destination address
		       INC &0D0E
		       BNE LBCB8
		       INC &0D0F
		; ^^^^
		.LBCB8 PLA
		       RTI
		;;
		.LBCBA AND #&58         ;; Check b3, b4, b6 (CRC, Not Found, Write Prot)
		       BEQ LBCCA        ;; No error
		       STA &A0          ;; Store as floppy error
		       LDA #&01
		       TSB &A1
		.LBCC4 LDA #&01
		       TSB &A2
		       PLA
		       RTI
		;;
		.LBCCA BIT &A2
		       BVC LBCC4
		       LDA &F4
		       PHA		;; Save current ROM
		       LDA #&00		;; Replaced with ADFS ROM number
		       STA &F4		;; Page in ADFS ROM
		       STA &FE30
		       PHX
		       JSR LBE77	;; Call code in ADFS ROM
		       PLX
		       PLA
		       STA &F4		;; Restore ROM
		       STA &FE30
		       PLA
		       RTI
		;; End of NMI code
		;;
		.LBCE5 LDA &A2
		       ROR A
		       BCC LBCEB
		       RTS
		;;
		.LBCEB LDA &0D5D
		       AND #&10
		       BEQ LBCE5
		       BIT &FF
		       BPL LBCE5
		       STZ DRVSEL       ;; Drive control
		       LDA #&6F         ;; Floppy error &2F (Abort)
		       STA &A0
		       JMP LBFB7
		;;
		; NMI code for writing, copied to &0D0A
		; -------------------------------------
		; DO NOT ATTEMPT TO OPTIMISE!
		.LBD00 LDA &FFFF
		       STA &FE2B        ;; FDC Data register
		       INC &0D0B
		       BNE LBD0E
		       INC &0D0C
		
		; NMI code for Tube writing, copied to &0D0A
		; ------------------------------------------
		; DO NOT ATTEMPT TO OPTIMISE!
		.LBD0E LDA TUBEIO
		       STA &FE2B        ;; FDC Data register
		       BCS LBD1C
		
		; NMI code for Tube reading, copied to &0D0A
		; ------------------------------------------
		; DO NOT ATTEMPT TO OPTIMISE!
		.LBD16 LDA &FE2B        ;; FDC Data register
		       STA TUBEIO
		.LBD1C BCS LBD24
		
		.LBD25
		.LBD1E BIT &A1
		       BMI LBD2F
		       LDA &A3
		.LBD24 CMP #&14
		       LDA #&A0
		       BCC LBD31
		       ORA &0D56
		       BNE LBD31
		.LBD2F LDA #&80
		.LBD31 JSR LBD62
		       STA FDCBASE+0        ;; FDC Status/Command
		       JMP LBCE5
		;;
		       LDA #&10
		       TRB &0D5E        ;; Set side 0
		       RTS
		;;
		.LBD40 LDA #&10
		       ORA &0D5E
		       STA &0D5E        ;; Set side 1
	IF USE6502=0
		       TSB &0D5E        ;; Set side 1
	ENDIF
		       RTS
		;;
		.LBD46 LDA #&01
	IF USE6502
		       ORA &A2
		       STA &A2
	ELSE
		       TRB &A2
	ENDIF
		       RTS
		
		.LBD4B LDA #&08
	IF USE6502
		       ORA &A2
		       STA &A2
	ELSE
		       TRB &A2
	ENDIF
		       RTS
		;;
		.LBD50 LDA #&02
	IF USE6502
		       ORA &A2
		       STA &A2
	ELSE
		       TRB &A2
	ENDIF
		       RTS
		;;
		.LBD55	LDA #&00
			STA &A3
	IF OPTIMISE<6
			ORA &0D5C
			STA FDCBASE+0	; FDC Status/Command
	ELSE
			JSR SetDriveCommand
	ENDIF
			JMP LBCE5
		
	IF OPTIMISE>=6
		.SetDriveCommand
			ORA &0D5C
			STA FDCBASE+0	; FDC Status/Command
			RTS
	ENDIF
		
		.LBD62 ROR &C2E4-WS
		       BCC LBD6A
		       ORA #&04
		       CLC
		.LBD6A ROL &C2E4-WS
		       RTS
ENDIF

.LBD6E LDA &C2E2-WS
IF TARGETOS=0
		STA &CF
		LDA #0
		STA &CE
ELSE
		STA &0D0F
	IF USE6502
		LDA #0
		STA &0D0E
	ELSE
		STZ &0D0E
	ENDIF
ENDIF
       JSR LBAFA
       JSR LBD1E
       LDA &A3
       PHA
       LDA &C216-WS
       STA &A5
       LDA &C217-WS
       STA &A6
       LDA #&00 
       STA &A3
       LDA &C2E2-WS	;; Point &A3/4 to where partial sector loaded
       STA &A4
       BIT &CD
       BVC LBDAB
       LDY #&00
.LBD99 LDA (&A3),Y
       LDX #&07
.LBD9D DEX
       BNE LBD9D	;; Tube transfer delay
       STA TUBEIO
       INY
       CPY &C21E-WS
       BNE LBD99
       BEQ LBDB6
.LBDAB LDY &C21E-WS	;; Get partial sector length
.LBDAE DEY
       LDA (&A3),Y
       STA (&A5),Y	;; Copy to memory
       TYA
       BNE LBDAE
.LBDB6 PLA
       STA &A3
       RTS
;;
.LBDBA JSR LBAFA
IF USE6502
       LDA &A2
       ORA #&40
       STA &A2
ELSE
       LDA #&40
       TSB &A2
ENDIF
       LDY #&07
       LDA (&B0),Y	;; Sector b8-b15
       STA &0D58
       INY
       LDA (&B0),Y	;; Sector b0-b7
       INY
       CLC
       ADC (&B0),Y	;; Sector count
       STA &0D59	;; Sector b0-b7+count
       BCC LBDD7
       INC &0D58	;; &0D59/8=sector after last sector
.LBDD7 LDA &0D58
       TAX
       LDA &0D59
       LDY #&FF
       JSR LBFAB	;; Convert to Y=track, A=sector
       CMP #&00
       BNE LBDE9	;; Not sector 0
       LDA #&10		;; Convert sector 0 to pseudo sector &10
.LBDE9 LDY #&09
       SEC
       SBC (&B0),Y	;; EndSector - SectorCount
       BCS LBE0D	;; Only one track left to do
       LDA #&10
       SEC
       SBC &A4		;; 16-sector = number to do on this track
       STA &0D58	;; sector count for this track
       LDA (&B0),Y	;; Get sector count
       SEC
       SBC &0D58	;; Subtract count for this track
       LDX #&00
       LDY #&FF
       JSR LBFAB	;; Convert to Y=track, A=sector
       STY &0D57	;; Store track about to start at
       STA &0D59	;; Store sector about to start at
       BPL LBE1C

.LBE0D LDY #&09
       LDA (&B0),Y	;; Get sector count
       STA &0D58
       LDA #&FF
       STA &0D57	;; track=&FF
IF USE6502
       LDA #0
       STA &0D59	;; sector=&00
ELSE
       STZ &0D59	;; sector=&00
ENDIF

.LBE1C
IF USE6502
	LDA #0
	STA &0D5A
ELSE
	STZ &0D5A
ENDIF
       INC &0D57
       DEC &0D58
       LDX #&01
       JSR LBB3B	;; Set track
       BIT &A1
       BMI LBE35
;;
IF TARGETOS=0
	LDA #&A3
	CMP #&14
	LDA #&A0		;; &A0=writing
	BCC LBE37
ELSE
	LDA #&A0		;; &A0=writing
ENDIF
       ORA &0D56
       BNE LBE37
.LBE35 LDA #&80		;; &80=reading
.LBE37 STA &A6
       JSR LBD46
       LDA &A6
IF TARGETOS>0
       STA FDCBASE+0        ;; FDC Status/Command
ENDIF
.LBE41
IF TARGETOS=0
	JSR LBABA
ELSE
	JSR LBCE5
ENDIF
.LBE44 LDA &A2
       AND #&02
       BEQ LBE5C
       JSR LBD46
       JSR LBD50
       LDA #&54
IF TARGETOS=0
	ORA &0D5C
	INC &A3
	JSR LBAB6
	JMP LBE44
ELSE
	IF OPTIMISE<6
		ORA &0D5C
		STA FDCBASE+0	; FDC Status/Command
	ELSE
		JSR SetDriveCommand
	ENDIF
	BNE LBE41
ENDIF
.LBE5C LDA &A2
       AND #&08
       BEQ LBE90
       JSR LBD46
       JSR LBD4B
       INC &A3
       JSR LBD40
IF TARGETOS=0
	LDA #&04
	ORA &0D5C
	JSR LBAB6
	JMP LBE44
ELSE
	LDA #&00
	IF OPTIMISE<6
		ORA &0D5C
		STA FDCBASE+0	; FDC Status/Command
	ELSE
		JSR SetDriveCommand
	ENDIF
	BPL LBE41
ENDIF

;; NMI Routine - called from &0D00
;; ===============================
.LBE7F
.LBE77 JSR LBD46
       JSR LBE91
       TXA
       BNE LBE85
IF USE6502
       ROR &A2
       SEC
       ROL &A2
ELSE
       LDA #&01
       TSB &A2
ENDIF
       RTS
;;
.LBE85 JSR LBD50
IF TARGETOS>0
       LDA &A6
       JSR LBD62
       STA FDCBASE+0        ;; FDC Status/Command
ENDIF
.LBE90 RTS

.LBE91 LDA &0D58
       BNE LBEF8
       LDA &0D57
       BNE LBEAA
       LDA &0D59
       BNE LBEA4
       LDX #&00
       BEQ LBF09
.LBEA4 DEC &0D59
       JMP LBEFB
;;
.LBEAA LDA &0D5A
       BNE LBEF2
IF TARGETOS>0
	IF USE6502
	       ROR &C2E4-WS
	       SEC
	       ROL &C2E4-WS
	ELSE
	       LDA #&01
	       TSB &C2E4-WS
	ENDIF
ENDIF
       LDA FDCBASE+1    ;; FDC Track register
       CMP #&4F
       BCC LBEDA        ;; Less than 80
       LDA &0D5E
IF TARGETOS=0
       AND #&04
ELSE
       AND #&10
ENDIF
       BEQ LBEC7
       LDX #&00
       JMP LBEFD
;;
.LBEC7 LDA #&FF
       STA &A3
       JSR LBD40
       LDA &0D5E
       STA DRVSEL	;; Drive control
       LDA &A2
       ORA #&08
       BNE LBEDE
.LBEDA LDA &A2
       ORA #&02
.LBEDE STA &A2
       DEC &0D57
       BEQ LBEEA
       LDA #&10
       STA &0D5A
.LBEEA LDA #&FE
       STA &A4
       LDX #&00
       BEQ LBEFD
.LBEF2 DEC &0D5A
       JMP LBEFB
;;
.LBEF8 DEC &0D58
.LBEFB LDX #&FF
.LBEFD INC &A4
.LBEFF LDA &A4
       STA FDCBASE+2	;; FDC Sector register
       CMP FDCBASE+2	;; Keep storing until it stays there
       BNE LBEFF
.LBF09 RTS

;;
;;   &A0  Returned error, &40+FDC status or &00+HDD error
;;   &A1  b7=write/read, b5=hardware has been accessed, b0=error occured?
;;   &A2  b0=?
;;   &A3
;;   &A4 sector
;;   &A5 track
;;   &A6 drive
;;   &A7
;;
.LBF0A
IF OPTIMISE<6
       LDY #&06
       LDA (&B0),Y	;; Get drive
       ORA &C317-WS	;; OR with current drive
ELSE
       JSR GetDrive
ENDIF
       STA &A6          ;; Store drive in &A6
       AND #&1F         ;; Lose drive bits
       BEQ LBF1A	;; If sector<&10000, continue
IF OPTIMISE<2
       JMP LBF6F	;; If sector>&FFFF, jump to 'Sector out of range'
ELSE
       BNE LBF6F	;; If sector>&FFFF, jump to 'Sector out of range'
ENDIF
;;
.LBF1A BIT &A6          ;; Check drive
       BVC LBF24        ;; Drive 0,1,4,5 -> jump ahead
;;                         Can patch here to support drive 2,3,6,7
       LDA #&65         ;; Otherwise, floppy error &25 (Bad drive)
IF OPTIMISE<2
       STA &A0          ;; Set error
	IF EXTERNAL
	       BNE LBF75        ;; Make external call for 2,3,6,7
	ELSE
	       BNE LBF73        ;; Jump to return error
	ENDIF
ELSE
       BNE LBF71	;; Jump to return error
ENDIF

;;
;; Drive 0,1,4,5
;; -------------
.LBF24 LDA &A6          ;; Get drive
       AND #&20
       BNE LBF2E        ;; Drive 1,5 -> jump ahead
IF TARGETOS=0
       LDA #&21         ;; Drive 0,4 -> &21=SDEN+DS0
ELSE
       LDA #&05         ;; Drive 0,4 -> &05=SDEN+DS0
ENDIF
       BNE LBF30

.LBF2E
IF TARGETOS=0
       LDA #&22         ;; Drive 1,5 -> &22=SDEN+DS1
ELSE
       LDA #&06         ;; Drive 1,5 -> &06=SDEN+DS1
ENDIF
.LBF30 STA &0D5E        ;; Store drive control byte
IF TARGETOS>0
	IF USE6502
	       ROR &C2E4-WS
	       SEC
	       ROL &C2E4-WS
	ELSE
	       LDA #&01
	       TSB &C2E4-WS
	ENDIF
ENDIF
       JSR LBF5E        ;; Calculate sector/track
       LDA &0D5E	;; Get drive control byte
       STA DRVSEL	;; Set drive control register
       ROR A            ;; Rotate drive 1 bit into carry
       BCC LBF50        ;; Jump if drive 0
       LDA &C2E5-WS
       STA &A3
       BIT &C2E4-WS
       BPL LBF5D
       BMI LBF5A
;;
.LBF50 LDA &C2E6-WS
       STA &A3
       BIT &C2E4-WS
       BVC LBF5D
.LBF5A JSR LBD55
.LBF5D RTS
;;
;; Calculate track and sector
;; --------------------------
.LBF5E LDY #&07
       LDA (&B0),Y      ;; Get sector b8-b15
       CMP #&0A         ;; Check for sector &0A00
       BCC LBF8F	;; <&A00 - sector within range

IF NOT(TRIM_REDUNDANT)
			;; Bug, the rest of these checks shouldn't happen
			;; Should just drop straight into 'Sector out of range'
       BNE LBF6F	;; >&AFF - sector out of range
       INY		;; Check sector &0Axx for some reason
       LDA (&B0),Y	;; Get sector b0-b7
       CMP #&00		;; Sector &A00? But CMP #0 will always give CS.
       BCC LBF75	;; Will never follow this jump - should this be BEQ ?
ENDIF
.LBF6F LDA #&61		;; Floppy error &21 (Bad address)
.LBF71 STA &A0

; Jump to abort and return floppy error
; -------------------------------------
.LBF73 BNE LBFB7	;; Jump to return error in &A0

IF NOT(TRIM_REDUNDANT)
	IF NOT(EXTERNAL)
	; This code never entered, as the above BCC LBF75 is never followed.
	; It seems as though it is attempting to check if sector+length would span
	; past the end of the disk, but any transfer that starts before the end of
	; the disk has already been filtered out and accepted as valid.
	.LBF75 LDA &A1		;; Get flag
	       AND #&10
	       BEQ LBF8F	;; If b3=0, do it anyway
	       LDY #&09
	       LDA (&B0),Y	;; Get count
	       DEY		;; Point to sector b0-b7
	       CLC
	       ADC (&B0),Y	;; A=sector.b0-7 + count
	       BCS LBF89	;; >255, jump to volume error
	       CMP #&01
	       BCC LBF8F	;; sector+count<1 - do it
	.LBF89 LDA #&63		;; Floppy error &23 (Volume error)
	       STA &A0		;; Store error
	       BNE LBFB7	;; Jump to return error
	ELSE
	.LBF75 LDX &B0
	       LDY &B1
	       LDA #&76
	       JSR &FFF1
	       JMP LBFB7
	       EQUB 0,0,0,0,0,0,0
	       EQUB 0,0,0,0,0,0,0
	ENDIF
ENDIF

; Sector < &A00, convert to track+sector
; --------------------------------------
.LBF8F
IF NOT(TRIM_REDUNDANT)
	LDY #&07	; A already holds (&B0),7 if coming from LBF5E
			; and will never come from LBF75 if TRIM_REDUNDANT
	LDA (&B0),Y	; Get sector b8-b15
ENDIF
       TAX              ;; Pass to X
       INY
       LDA (&B0),Y      ;; Get sector b0-b7
.GetSideTrackSector
       LDY #&FF
       JSR LBFAB	;; Divide by 16
       STA &A4		;; A=sector
       STY &A5		;; Y=track 0-159
       TYA
       SEC
       SBC #&50		;; Track <80?
       BMI LBFB6        ;; Side 0, leave track as 0-79
       STA &A5          ;; Store track 0-79
       JMP LBD40        ;; Set side 1
;
; Divide by 16
; ============
; On entry: A=low byte
;           X=high byte
;           Y=&FF (this could be moved to subroutine)
; On exit:  Y=&XA DIV 16
;           A=&XA MOD 16
.LBFAB SEC
       SBC #&10
       INY
       BCS LBFAB
       DEX
       BPL LBFAB
       ADC #&10
.LBFB6 RTS

; Return result from &A0 (or from &C2E3 if hardware not accessed)
; ---------------------------------------------------------------
.LBFAE
.LBFB7
IF TARGETOS=0
	JSR LBB53
ENDIF
       LDX &C2E7-WS
       TXS              ;; Reset stack
       LDA &C2E0-WS
       AND #&20		;; Has drive actually been accessed?
       BEQ LBFE9        ;; b6=0, no drive access, jump to release and return
       LDA &0D5E        ;; Get drive control byte
       ROR A            ;; Cy=0 drv1/5, Cy=1 drv0/4
       LDA &A3
       BCC LBFD6        ;; Jump if drive 1/5
       STA &C2E5-WS     ;; Store
       ROL &C2E4-WS
       CLC
       ROR &C2E4-WS     ;; Clear b7
       BCS LBFE1
;;
.LBFD6 STA &C2E6-WS
       LDA &C2E4-WS
       AND #&BF
       STA &C2E4-WS     ;; Clear b6
;;
.LBFE1 LDA &A0          ;; Get error
       STA &C2E3-WS     ;; Store in error block
       JSR LBC0E	;; Release NMI
.LBFE9 JSR L803A        ;; Release Tube, restore screen
       LDX &B0
       LDA &C2E3-WS     ;; Get error
       BEQ LBFFA        ;; If zero, jump to return Ok
       ORA #&40         ;; Set bit 6 to flag FDC error
       LDY #&FF
       STY &C2E4-WS
.LBFFA LDY &B1
       AND #&7F         ;; Remove bit 7 and set EQ
       RTS              ;; Return with A=error, EQ=Ok
ENDIF

IF TARGETOS=0
EQUB 0
EQUB "Roger"
EQUB 0
ENDIF

.LBFFF
IF P%<&BFFF
        ORG &BFFF
ENDIF
IF HD_MMC
        EQUB &00	;; MMC revision 0
ENDIF
IF HD_IDE
        EQUB &24	;; IDEPatch revision 1.24
ENDIF
IF HD_SCSI
        EQUB &A9	;; 'A'corn revision 9
ENDIF

PRINT "Code ends at",~LBFFF+1,"(",(&BFFF-LBFFF),"bytes free)"

SAVE "", &8000, &C000

