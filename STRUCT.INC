VbeInfoBlock STRUC
	VbeSignature		DB 4 DUP (?)
	VbeVersion		DW ?
	OemStringPtr		DD ?
	Capabilities		DB 4 DUP (?)
	VideoModePtr		DD ?
	TotalMemory		DW ?
	OemSoftwareRev		DW ?
	OemVendorNamePtr        DD ?
	OemProductNamePtr	DD ?
	OemProductRevPtr	DD ?
	Reserved1		DB 222 DUP (?)
	OemData			DB 256 DUP (?)
VbeInfoBlock ENDS

ModeInfoBlock STRUC
	ModeAttributes 		DW ?
	WinAAttributes		DB ?
	WinBAttributes		DB ?
	WinGranularity		DW ?
	WinSize			DW ?
	WinASegment		DW ?
	WinBSegment		DW ?
	WinFuncPtr		DD ?
	BytesPerScanLine	DW ?
	XResolution		DW ?
	YResolution		DW ?
	XCharSize		DB ?
	YCharSize		DB ?
	NumberOfPlanes		DB ?
	BitsPerPixel		DB ?
	NumberOfBanks		DB ?
	MemoryModel		DB ?
	BankSize		DB ?
	NumberOfImagePages	DB ?
	Reserved2		DB ?
	RedMaskSize		DB ?
	RedFieldPosition	DB ?
	GreenMaskSize		DB ?
	GreenFieldPosition	DB ?
	BlueMaskSize		DB ?
	BlueFieldPosition	DB ?
	RsvdMaskSize		DB ?
	RsvdFieldPosition	DB ?
	DirectColorModeInfo	DB ?
	PhysBasePtr		DD ?
	OffScreenMemOffset	DD ?
	OffScreenMemSize	DW ?
	LinBytesPerScanLine	DW ?
	BnkNumberOfImagePages	DB ?
	LinNumberOfImagePages	DB ?
	LinRedMaskSize		DB ?
	LinRedFieldPosition	DB ?
	LinGreenMaskSize	DB ?
	LinGreenFieldPosition	DB ?
	LinBlueMaskSize		DB ?
	LinBlueFieldPosition	DB ?
	LinRsvdMaskSize		DB ?
	LinRsvdFieldPosition	DB ?
	MaxPixelClock		DD ?
	BankCount		DW ?
	StartX			DW ?
	StartY			DW ?
	BytesPerPixel		DB ?
	Reserved3		DB 183 dup (?)
ModeInfoBlock ENDS

; The BIOS stores 256 bytes in the buffer passed to function 4F01h, so the reserved
; area is 190 bytes long (the listing in the VBE 3.0 document shows 189).
;
; The resident part of NEWAX keeps one copy of this block (NEWAX_MODE_INFO) for the mode that
; it handles. BytesPerScanLine, XResolution and YResolution are the values of the open mode
; (BytesPerScanLine follows the 4F06h changes), and the first 7 bytes of the reserved area
; hold the state that NEWAX needs for that mode:
;	BankCount	banks of 64 KiB that window A can select (video memory, a quarter for planar modes);
;			0 while no mode that NEWAX handles is open: 4F05h, 4F06h and 4F07h are then left to the VBIOS
;	StartX, StartY	display start (pixels) returned by 4F07h BL=01h
;	BytesPerPixel	0 for the planar modes
