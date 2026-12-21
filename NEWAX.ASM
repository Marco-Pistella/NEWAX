;	NEWAX - Nvidia kEpler/maxWell/pAscal fiX
	.386
IFDEF	??version
;	TASM: JUMPS expands conditional jumps that are out of short range (MASM does it automatically)
	JUMPS
ENDIF
	CODE SEGMENT PARA PUBLIC USE16 'CODE'
	ASSUME CS:CODE,DS:CODE,ES:CODE,SS:CODE
	ORG 100h

	include STRUCT.INC
	include CONST.INC

start_code:
	jmp	install

;	The bytes between the entry jump and the resident code are only needed while NEWAX is
;	being installed. Once it is resident they, together with the PSP area from offset
;	NEWAX_MODE_INFO, hold the 256 bytes of the mode information block used by function 4F02h.
;	They are filled with two messages of the installer, so that they take no room in the file
;	(0Dh,0Ah and '$' end every message).

dos_message_00:
	DB	'Nvidia kEpler/maxWell/pAscal fiX - NEWAX ',NEWAX_VER,' - NVIDIA mode',0Dh,0Ah,'$'
dos_message_07:
	DB	'One page mode: Enabled',0Dh,0Ah,'$'

	IF	($ - start_code) GT (NEWAX_RESIDENT_START - 100h)
	.ERR
	ENDIF
	ORG	NEWAX_RESIDENT_START

;#############################################################################
;
;	INT 10h handler
;
;	The functions are tested in the order in which the applications call them, the most
;	frequent first: 4F05h (bank), 4F07h (display start), 4F01h (mode information).
;	4F05h, 4F06h and 4F07h only matter while a VESA mode that NEWAX handles is open
;	(BankCount is not 0). Any call that NEWAX does not handle is handed to the
;	previous handler as soon as possible.
;
;#############################################################################

new_int_10:
	cmp	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_BANK
	je	vbe_set_bank
	cmp	ah,VESA_ID
	jne	not_vbe_function
	cmp	al,VESA_FUNC_SET_GET_START_ADDRESS
	je	vbe_display_start
	cmp	al,VESA_FUNC_GET_VIDEO_MODE_INFO
	je	vbe_mode_info
	cmp	al,VESA_FUNC_SET_GET_SCANLINE
	je	vbe_scanline
	jb	vbe_low_function

vbe_high_function:
	cmp	al,VESA_FUNC_RETURN_VBE
	jne	vbe_not_pmi

;	4F0Ah: the protected mode interface of the VBIOS bypasses INT 10h, so it is hidden unless /P is active

	test	cs: byte ptr [status_flag],NEWAX_FLAG_PMI
	jne	chain_int_10
vbe_fail:
	mov	ax,(VESA_FAIL SHL 8h) + VESA_ID
	iret
vbe_not_pmi:
	cmp	al,VESA_FUNC_MPID_FUNC
	jne	chain_int_10
	cmp	bx,'MP'
	jne	chain_int_10
	push	cs
	pop	es
	mov	bx,NEWAX_MPID_SIGNATURE
	jmp	vbe_ok

;	4F05h: the VBIOS rejects banks beyond 4 MiB although it has already selected them.
;	The failure is turned into a success when the bank lies inside the video memory of
;	the open mode (BankCount is 0 while no mode of NEWAX is open, so nothing is changed
;	then). The previous handler is called in line (no Call_Old_Int_10), because
;	applications call this function more often than any other.

vbe_set_bank:
	test	bx,bx
	jne	chain_int_10
	pushf
	call	cs: dword ptr [old_int_10]
	cmp	ax,VESA_ID
	je	vbe_iret
	cmp	dx,cs: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount
	jb	vbe_ok
	iret

vbe_low_function:
	cmp	al,VESA_FUNC_OPEN_VIDEO_MODE
	je	vbe_set_mode
	test	al,al
	jne	chain_int_10

;	4F00h: report the forced memory size and/or VBE 2.0

vbe_controller_info:
	call	Call_Old_Int_10
	cmp	ax,VESA_ID
	jne	vbe_iret
	mov	al,cs: byte ptr [status_flag]
	test	al,NEWAX_FLAG_VESA2
	je	vbe_no_vesa_2
	mov	es: word ptr [di].VbeInfoBlock.VbeVersion,VESA_2
vbe_no_vesa_2:
	test	al,NEWAX_FLAG_FORCE_MEMORY
	je	vbe_ok
	mov	ax,cs: word ptr [vesa_memory]
	mov	es: word ptr [di].VbeInfoBlock.TotalMemory,ax
vbe_ok:
	mov	ax,VESA_ID
vbe_iret:
	iret

not_vbe_function:
	test	ah,ah
	je	vga_set_mode
chain_int_10:
	jmp	cs: dword ptr [old_int_10]

;	AH=00h: a standard VGA mode ends the VESA mode, the extended start address is cleared in any case

vga_set_mode:
	call	Call_Old_Int_10
	pusha
	push	ds
	push	BIOS_INTERRUPT_SEGMENT
	pop	ds
	cmp	ds: byte ptr [BIOS_OFFSET_VGA_VIDEO_MODE],VGA_MAX_VIDEO_MODE
	pop	ds
	ja	vga_keep_vesa_mode
	mov	cs: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount,0h
vga_keep_vesa_mode:
	call	Reset_Nvidia_Start_Address
	popa
	iret

;#############################################################################
;
;	4F07h: display start (and, with BL=02h/82h, display start in bytes)
;
;	CRTC start address:
;	- planar modes: a byte of each plane, the horizontal panning is the pixel inside that byte
;	- the other modes: a doubleword, the horizontal panning is counted in half pixels (bytes) 
;
;#############################################################################

vbe_display_start:
	cmp	cs: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount,0h
	je	chain_int_10
	test	bh,bh
	jne	chain_int_10
	cmp	bl,VESA_GET_START_ADDRESS
	jne	start_no_get
	mov	cx,cs: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.StartX
	mov	dx,cs: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.StartY
	jmp	vbe_ok
start_no_get:
	cmp	bl,VESA_GET_START_ADDRESS_STATUS
	jne	start_no_status
	mov	cx,NEWAX_FLIP_DONE
	jmp	vbe_ok
start_fail:
	pop	ds
	popad
	jmp	vbe_fail
start_no_status:
	test	bl,VESA_SET_START_ADDRESS_INVALID
	jne	chain_int_10
	pushad
	push	ds
	push	cs
	pop	ds
	test	bl,VESA_SET_START_ADDRESS_LINEAR
	je	start_from_pixel
	mov	ax,cx
	shr	ecx,HW_32BIT_HIGH
	mov	dx,cx
	cmp	dx,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine
	jae	start_fail
	div	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine
	push	ax
	xchg	ax,dx
	xor	dx,dx
	movzx	cx,ds: byte ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerPixel
	jcxz	start_linear_planar
	div	cx
	jmp	start_linear_pixel
start_linear_planar:
	shl	ax,VGA_ALIGN_PLANAR_MODE
start_linear_pixel:
	xchg	ax,cx
	pop	dx
start_from_pixel:
	mov	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.StartX,cx
	mov	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.StartY,dx
	movzx	eax,dx
	movzx	edx,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine
	imul	eax,edx
	movzx	edx,cx
	movzx	ecx,ds: byte ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerPixel
	jcxz	start_planar
	imul	edx,ecx
	add	eax,edx
	mov	bh,al
	and	bh,(1h SHL HW_DWORD_SHIFT) - 1h
	add	bh,bh
	shr	eax,HW_DWORD_SHIFT
	jmp	start_address_ready
start_planar:
	mov	bh,dl
	and	bh,(1h SHL VGA_ALIGN_PLANAR_MODE) - 1h
	shr	dx,VGA_ALIGN_PLANAR_MODE
	add	eax,edx
start_address_ready:
	xchg	eax,esi
	call	Get_CRTC_Port
	test	bl,VESA_SET_START_ADDRESS_RETRACE
	je	start_program
	test	ds: byte ptr [status_flag],NEWAX_FLAG_VSYNC_OFF
	jne	start_program
	add	dl,VGA_INPUT_STATUS_REGISTER_DIFF
	xor	cx,cx
wait_retrace_end:
	in	al,dx
	test	al,VGA_RETRACE
	loopne	wait_retrace_end
	xor	cx,cx
wait_retrace_start:
	in	al,dx
	test	al,VGA_RETRACE
	loope	wait_retrace_start
	sub	dl,VGA_INPUT_STATUS_REGISTER_DIFF
start_program:
	mov	cx,si
	mov	al,VGA_LOW_START_ADDRESS
	mov	ah,cl
	out	dx,ax
	mov	al,VGA_HIGH_START_ADDRESS
	mov	ah,ch
	out	dx,ax
	shr	esi,HW_32BIT_HIGH
	mov	cx,si
	call	Set_Nvidia_Extended_Start_Address
	add	dl,VGA_INPUT_STATUS_REGISTER_DIFF
	in	al,dx
	mov	dl,LOW VGA_ATTRIBUTE_PORT
	mov	al,VGA_HORIZONTAL_PEL_PANNING OR VGA_PAS_BIT
	out	dx,al
	mov	al,bh
	out	dx,al
	pop	ds
	popad
	jmp	vbe_ok

;#############################################################################
;
;	4F06h: logical scan line length
;
;	All the lengths are multiples of a granule: 8 pixels (VBE bytes per pixel * 8 bytes) in
;	the packed and direct color modes, 16 pixels (2 bytes of each plane) in the planar modes.
;	Lengths in pixels and in bytes are rounded up to the next granule, the maximum is rounded down.
;	The CRTC offset register counts 8 bytes (packed) or 2 bytes (planar).
;
;#############################################################################

vbe_scanline:
	cmp	cs: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount,0h
	je	chain_int_10
	cmp	bl,VESA_GET_MAX_SCANLINE_LEN
	ja	chain_int_10
	pushad
	push	ds
	push	cs
	pop	ds
	movzx	esi,ds: byte ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerPixel
	movzx	edi,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine
	cmp	bl,VESA_GET_SCANLINE_LEN
	je	scanline_report
	movzx	ecx,cx
	imul	ebp,esi,1h SHL NEWAX_GRANULE_SHIFT
	test	si,si
	jne	scanline_granule
	mov	bp,NEWAX_PLANAR_GRANULE
scanline_granule:
	cmp	bl,VESA_SET_SCANLINE_LEN_BYTE
	je	scanline_from_byte
	jb	scanline_from_pixel
	mov	eax,ds: dword ptr [video_bytes]
	movzx	ecx,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.YResolution
	xor	edx,edx
	div	ecx
;	ECX is the zero extended YResolution, so the high word is already 0
	mov	cx,VESA_MAX_SCANLINE_BYTES
	test	si,si
	jne	scanline_maximum_limit
	shr	eax,VGA_PLANAR_PLANE_SHIFT
	mov	cx,NEWAX_PLANAR_MAX_BYTE
scanline_maximum_limit:
	cmp	eax,ecx
	jbe	scanline_divide
	mov	eax,ecx
	jmp	scanline_divide
scanline_from_pixel:
	test	si,si
	je	scanline_planar_pixel
	imul	ecx,esi
	jmp	scanline_from_byte
scanline_planar_pixel:
	add	ecx,(1h SHL NEWAX_GRANULE_SHIFT) - 1h
	shr	ecx,NEWAX_GRANULE_SHIFT
scanline_from_byte:
	lea	eax,[ecx + ebp - 1h]
scanline_divide:
;	EAX is less than 80000000h, so CDQ clears EDX
	cdq
	div	ebp
	test	ax,ax
	je	scanline_fail
	mul	bp
	test	dx,dx
	jne	scanline_fail
	xchg	eax,edi
	call	Scanline_Info
	cmp	eax,VESA_MAX_PIXELS
	ja	scanline_fail
	cmp	ax,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.XResolution
	jb	scanline_fail
	cmp	dx,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.YResolution
	jb	scanline_fail
	cmp	bl,VESA_GET_MAX_SCANLINE_LEN
	je	scanline_report
	mov	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine,di
	mov	cx,di
	shr	cx,1h
	test	si,si
	je	scanline_set_offset
	shr	cx,VGA_PLANAR_PLANE_SHIFT
scanline_set_offset:
	call	Get_CRTC_Port
	mov	al,VGA_CRTC_OFFSET
	mov	ah,cl
	out	dx,ax
	mov	ax,(NVIDIA_CRTC_UNLOCK_VALUE SHL 8h) + NVIDIA_CRTC_UNLOCK_REG
	out	dx,ax
	mov	al,NVIDIA_EXTENDED_OFFSET
	mov	ah,ch
	out	dx,ax
scanline_report:
	call	Scanline_Info
	mov	bp,sp
	mov	ss: word ptr [bp + SCAN_FRAME_BX],di
	mov	ss: word ptr [bp + SCAN_FRAME_CX],ax
	mov	ss: word ptr [bp + SCAN_FRAME_DX],dx
	pop	ds
	popad
	jmp	vbe_ok
scanline_fail:
	pop	ds
	popad
	jmp	vbe_fail

;	4F01h: number of image pages that fit in the video memory (NumberOfImagePages is the
;	number of pages minus one, limited to VESA_MAX_PAGE_AVAILABLE pages). Only the graphics
;	modes are corrected: text, CGA and Hercules modes are returned as the VBIOS made them.

vbe_mode_info:
	call	Call_Old_Int_10
	cmp	ax,VESA_ID
	jne	mode_info_iret
	pushad
	mov	cl,es: byte ptr [di].ModeInfoBlock.MemoryModel
	sub	cl,VESA_PLANAR
	jb	mode_info_exit
	xor	ax,ax
	test	cs: byte ptr [status_flag],NEWAX_FLAG_ONE_PAGE
	jne	store_image_pages
	mov	ax,es: word ptr [di].ModeInfoBlock.BytesPerScanLine
	mul	es: word ptr [di].ModeInfoBlock.YResolution
	push	dx
	push	ax
	pop	ebx
	test	ebx,ebx
	je	store_image_pages
	mov	eax,cs: dword ptr [video_bytes]
	test	cl,cl
	jne	count_image_pages
	shr	eax,VGA_PLANAR_PLANE_SHIFT
count_image_pages:
	xor	edx,edx
	div	ebx
	cmp	eax,VESA_MAX_PAGE_AVAILABLE
	jb	limit_image_pages
	mov	al,VESA_MAX_PAGE_AVAILABLE
limit_image_pages:
	sub	al,1
	adc	al,0
store_image_pages:
	mov	es: byte ptr [di].ModeInfoBlock.NumberOfImagePages,al
	mov	ah,al
	mov	es: word ptr [di].ModeInfoBlock.BnkNumberOfImagePages,ax
mode_info_exit:
	popad
mode_info_iret:
	iret

;#############################################################################
;
;	4F02h: open a VBE mode
;
;	The mode is handled by NEWAX when window A can be read and written, is 64 KiB long and
;	moves in 64 KiB steps, and the mode is planar, packed pixel or direct color with
;	8 to 32 bits per pixel. Unless the application asked to preserve the video memory, the
;	video pages of the mode are cleared through window A (see Clear_Video_Memory), also
;	when the mode is open in linear form.
;
;#############################################################################

vbe_set_mode:
	pushad
	push	ds
	push	es
	mov	bp,sp
	call	Call_Old_Int_10
	mov	ss: word ptr [bp + MODE_FRAME_AX],ax
	cmp	ax,VESA_ID
	jne	set_mode_exit
	push	cs
	pop	ds
	push	cs
	pop	es
	cld
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_GET_VIDEO_MODE_INFO
	mov	cx,ss: word ptr [bp + MODE_FRAME_BX]
	and	ch,HIGH VESA_MAX_MODE
	mov	di,NEWAX_MODE_INFO
	pushf
	push	cs
	call	vbe_mode_info
	mov	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount,0h
	cmp	ax,VESA_ID
	jne	set_mode_reset
	mov	al,ds: byte ptr [di].ModeInfoBlock.WinAAttributes
	and	al,VESA_WINDOW_READABLE OR VESA_WINDOW_WRITEABLE
	cmp	al,VESA_WINDOW_READABLE OR VESA_WINDOW_WRITEABLE
	jne	set_mode_reset
	cmp	ds: dword ptr [di].ModeInfoBlock.WinGranularity,VESA_WINDOW_64KB
	jne	set_mode_reset
	xor	cl,cl
	mov	al,ds: byte ptr [di].ModeInfoBlock.MemoryModel
	cmp	al,VESA_PLANAR
	je	set_mode_classified
	cmp	al,VESA_PACKED
	je	set_mode_pixel_size
	cmp	al,VESA_DIRECT_COLOR
	jne	set_mode_reset
set_mode_pixel_size:
	mov	cl,ds: byte ptr [di].ModeInfoBlock.BitsPerPixel
	sub	cl,VESA_MIN_BITS_PER_PIXEL
	cmp	cl,VESA_MAX_BITS_PER_PIXEL - VESA_MIN_BITS_PER_PIXEL
	ja	set_mode_reset
	add	cl,VESA_MIN_BITS_PER_PIXEL + 7h
	shr	cl,3h
set_mode_classified:
	mov	ds: byte ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerPixel,cl
	xor	eax,eax
	mov	ds: dword ptr [NEWAX_MODE_INFO].ModeInfoBlock.StartX,eax
	cmp	ax,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine
	je	set_mode_reset
	cmp	ax,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.YResolution
	je	set_mode_reset
	mov	ax,ds: word ptr [vesa_memory]
	test	cl,cl
	jne	set_mode_banks
	shr	ax,VGA_PLANAR_PLANE_SHIFT
set_mode_banks:
	mov	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount,ax
	test	ss: byte ptr [bp + MODE_FRAME_BX + 1h],VESA_OPEN_CLEAR_FLAG
	jne	set_mode_reset
	call	Clear_Video_Memory
set_mode_reset:
	call	Reset_Nvidia_Start_Address
set_mode_exit:
	pop	es
	pop	ds
	popad
	iret

;#############################################################################
;
;	Subroutines of the resident part
;
;#############################################################################

;#INPUT#######################################################################
;
;	BP = Stack frame of the 4F02h handler
;	DS = ES = CS, DF = 0
;	NEWAX_MODE_INFO = Information of the mode, with the corrected number of image pages
;
;#OUTPUT######################################################################
;
;	EAX, EBP, ECX, EDX, SI, DI, ES = Changed
;
;#COMMENT#####################################################################
;
;	Clear the video pages of the mode (see Clear_Banks, that follows). A linear mode is cleared
;	through window A when the test made at installation showed that the window works with
;	a linear mode open (linear_bank_ok). Otherwise the mode is opened as banked, cleared
;	and opened again as linear.
;
;#############################################################################

Clear_Video_Memory	proc	near

	sti
	test	ss: byte ptr [bp + MODE_FRAME_BX + 1h],VESA_OPEN_LINEAR_FLAG
	je	clear_current_mode
	cmp	ds: byte ptr [linear_bank_ok],NEWAX_LINEAR_BANK_FAIL
	jne	clear_current_mode
	mov	bx,ss: word ptr [bp + MODE_FRAME_BX]
	and	bh,NOT VESA_OPEN_LINEAR_FLAG
	call	Set_Caller_Mode
	push	bp
	call	Clear_Banks
	pop	bp
	mov	bx,ss: word ptr [bp + MODE_FRAME_BX]
	jmp	Set_Caller_Mode
clear_current_mode:

Clear_Video_Memory	endp

;#INPUT#######################################################################
;
;	DS = ES = CS, DF = 0
;	NEWAX_MODE_INFO = Information of the mode, with the corrected number of image pages
;
;#OUTPUT######################################################################
;
;	EAX, EBP, ECX, EDX, SI, DI, ES = Changed
;
;#COMMENT#####################################################################
;
;	Clear the video pages of the mode through window A and select bank 0 again. The
;	number of pages is the one that 4F01h reports (at most VESA_MAX_PAGE_AVAILABLE, one
;	with /1), each page is BytesPerScanLine * YResolution bytes long (in each plane for the
;	planar modes), and the banks of the video memory are not exceeded. The last bank is
;	cleared up to the end of the last page only. Set_Bank follows and ends the procedure.
;
;#############################################################################

Clear_Banks	proc	near

	mov	ax,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BytesPerScanLine
	mul	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.YResolution
	push	dx
	push	ax
	pop	ebp
	movzx	ecx,ds: byte ptr [NEWAX_MODE_INFO].ModeInfoBlock.NumberOfImagePages
	inc	ecx
	imul	ebp,ecx
	mov	es,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.WinASegment
	xor	si,si
clear_next_bank:
	cmp	si,ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount
	jae	exit_clear_memory
	mov	dx,si
	call	Set_Bank
	mov	cx,HW_SEGMENT_SIZE SHR HW_DWORD_SHIFT
	cmp	ebp,HW_SEGMENT_SIZE
	jae	clear_whole_bank
	lea	ecx,[ebp + (1h SHL HW_DWORD_SHIFT) - 1h]
	shr	ecx,HW_DWORD_SHIFT
clear_whole_bank:
	xor	eax,eax
	xor	di,di
	rep	stosd
	inc	si
	sub	ebp,HW_SEGMENT_SIZE
	ja	clear_next_bank
exit_clear_memory:
	xor	dx,dx

Clear_Banks	endp

;#INPUT#######################################################################
;
;	DX = Bank
;
;#OUTPUT######################################################################
;
;	AX, BX = Changed
;
;#COMMENT#####################################################################
;
;	Select a bank of window A through the previous INT 10h handler (Call_Old_Int_10 follows)
;
;#############################################################################

Set_Bank	proc	near

	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_BANK
	xor	bx,bx

Set_Bank	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	Same as the called function
;
;#COMMENT#####################################################################
;
;	Call the previous INT 10h handler as an interrupt, with the registers of the caller:
;	its IRET returns here
;
;#############################################################################

Call_Old_Int_10	proc	near

	pushf
	call	cs: dword ptr [old_int_10]
	ret

Call_Old_Int_10	endp

;#INPUT#######################################################################
;
;	BX = VBE mode, BP = Stack frame of the 4F02h handler
;
;#OUTPUT######################################################################
;
;	AX, ES, DI = Changed
;
;#COMMENT#####################################################################
;
;	Open a VBE mode again with the ES:DI that the application passed, which are
;	needed when the mode asks for CRTC parameters
;
;#############################################################################

Set_Caller_Mode	proc	near

	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_OPEN_VIDEO_MODE
	mov	es,ss: word ptr [bp + MODE_FRAME_ES]
	mov	di,ss: word ptr [bp + MODE_FRAME_DI]
	jmp	Call_Old_Int_10

Set_Caller_Mode	endp

;#INPUT#######################################################################
;
;	EDI = Bytes per scan line (at most 0FFFFh), ESI = Bytes per pixel (0 = planar)
;
;#OUTPUT######################################################################
;
;	EAX = Pixels per scan line, EDX = Scan lines that fit in the video memory
;
;#COMMENT#####################################################################
;
;	Describe a scan line length. A planar line uses the same number of bytes in each
;	of the four planes
;
;#############################################################################

Scanline_Info	proc	near

	mov	eax,edi
	mov	ecx,edi
	test	si,si
	je	scanline_info_planar
	cdq
	div	esi
	jmp	scanline_info_lines
scanline_info_planar:
	shl	eax,VGA_ALIGN_PLANAR_MODE
	shl	ecx,VGA_PLANAR_PLANE_SHIFT
scanline_info_lines:
	push	eax
	mov	eax,ds: dword ptr [video_bytes]
	xor	edx,edx
	div	ecx
	cmp	eax,VESA_MAX_PIXELS
	jbe	scanline_info_valid_lines
	mov	ax,VESA_MAX_PIXELS
scanline_info_valid_lines:
	xchg	eax,edx
	pop	eax
	ret

Scanline_Info	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	DX = CRTC port
;
;#COMMENT#####################################################################
;
;	Return CRTC port
;
;#############################################################################

Get_CRTC_Port	proc	near

	mov	dx,VGA_READ_MISCELLANEOUS_REG
	in	al,dx
	mov	dl,LOW VGA_CRTC_COLOR
	test	al,VGA_CRTC_ADDRESS
	jne	crtc_port_ready
	mov	dl,LOW VGA_CRTC_MONO
crtc_port_ready:
	ret

Get_CRTC_Port	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	AX, CX, DX = Changed
;
;#COMMENT#####################################################################
;
;	Reset Nvidia extended start address
;
;#############################################################################

Reset_Nvidia_Start_Address	proc	near

	call	Get_CRTC_Port
	xor	cx,cx

Reset_Nvidia_Start_Address	endp

;#INPUT#######################################################################
;
;	CX = Nvidia Extended start address
;	DX = CRTC port
;
;#OUTPUT######################################################################
;
;	AX = Changed
;
;#COMMENT#####################################################################
;
;	Set Nvidia extended start address. The extended registers are unlocked first and
;	left unlocked
;
;#############################################################################

Set_Nvidia_Extended_Start_Address	proc	near

	mov	ax,(NVIDIA_CRTC_UNLOCK_VALUE SHL 8h) + NVIDIA_CRTC_UNLOCK_REG
	out	dx,ax
	mov	al,NVIDIA_LOW_START_ADDRESS
	mov	ah,cl
	out	dx,ax
	mov	al,NVIDIA_HIGH_START_ADDRESS
	mov	ah,ch
	and	ah,NVIDIA_MASK_HIGH_ADDRESS
	out	dx,ax
	ret

Set_Nvidia_Extended_Start_Address	endp

;	Resident data. The state of the open VBE mode is in the mode information buffer (see STRUCT.INC)

old_int_10	DD	0h
video_bytes	DW	0h			; the video memory in bytes is the doubleword at video_bytes:
vesa_memory	DW	?			; the low word is 0 and the high word counts the 64 KiB blocks
status_flag	DB	0h
linear_bank_ok	DB	NEWAX_LINEAR_BANK_FAIL

;	Work area of the installer. It takes no room in the file:
;	- the variables that are written before they are read live in the FCB area of the PSP,
;	  which the installer does not use (it becomes the mode information buffer later)
;	- the variables that must start at zero share the 4 bytes of old_int_10, which are
;	  zero in the file and receive the INT 10h vector only at the very end of the
;	  installation, after the last use of those variables

status_flag_0	EQU	old_int_10			; DB
switches	EQU	old_int_10 + 1h		; DW (the toggles in the low byte, F U S M in the high byte)
switches_high	EQU	switches + 1h		; DB
old_int_10_segment	EQU	old_int_10 + 2h	; DW
pci_version	EQU	DOS_OFFSET_FCB1		; DW
pci_mechanism	EQU	pci_version + 2h		; DB (hardware mechanism of the PCI BIOS: bit 0 = mechanism 1, bit 1 = mechanism 2)
pci_bus		EQU	pci_mechanism + 1h		; DB
pci_location	EQU	pci_bus + 1h			; DW (bus in the high byte)
pci_location_bus	EQU	pci_location + 1h	; DB
pci_multi	EQU	pci_location + 2h		; DB
nvidia_device_id	EQU	pci_multi + 1h		; DW
nvidia_subsys_id	EQU	nvidia_device_id + 2h	; DD
nvidia_subsys_id_high	EQU	nvidia_subsys_id + 2h	; DW
nvidia_revision	EQU	nvidia_subsys_id + 4h	; DB

;#############################################################################
;
;	Installation, command line and status (not resident)
;
;	The first checks run on any processor, so they use only 8086 instructions
;	and short jumps.
;
;#############################################################################

resident_end:
exit_with_message:
	mov	ah,DOS_FUNC_DISPLAY_STRING
	int	DOS_INTERRUPT
exit_newax:
	mov	ax,(DOS_FUNC_END_PROGRAM SHL 8h) + DOS_ReturnValue
	int	DOS_INTERRUPT

install:
	mov	dx,OFFSET dos_message_00
	call	Print_String
	mov	ax,(DOS_FUNC_GET_VERSION_NUMBER SHL 8h) + DOS_VerOrOEMFlag
	int	DOS_INTERRUPT
	cmp	al,DOS_VERSION_MIN
	mov	dx,OFFSET dos_message_01
	jb	exit_with_message
	mov	dx,OFFSET dos_message_02
	mov	al,HW_TEST_SHIFT_VAL
	mov	cl,HW_TEST_SHIFT
	shl	al,cl
	or	al,al
	je	exit_with_message
	push	sp
	pop	ax
	cmp	ax,sp
	jne	exit_with_message
	pushf
	pop	bx
	mov	ax,bx
	or	ah,HW_FLAG_ID
	push	ax
	popf
	pushf
	pop	ax
	push	bx
	popf
	test	ah,HW_FLAG_ID
	je	exit_with_message

;	From here on the processor is a 80386 or above.
;	Split the command line into words (blanks and tabs separate them).

	mov	si,DOS_OFFSET_INIT_ARGS
	movzx	bx,ds: byte ptr [DOS_OFFSET_COMMAND_TAIL]
	mov	ds: byte ptr [bx + si],DOS_CARRIAGE_RETURN
	mov	di,OFFSET end_of_image
	xor	bx,bx
split_next:
	lodsb
	cmp	al,DOS_CARRIAGE_RETURN
	je	split_done
	cmp	al,' '
	jbe	split_next
	lea	ax,[si - 1h]
	stosw
	inc	bx
split_word:
	lodsb
	cmp	al,' '
	ja	split_word
	mov	ds: byte ptr [si - 1h],NEWAX_STRING_TERMINATOR
	cmp	al,DOS_CARRIAGE_RETURN
	jne	split_next
split_done:
	mov	cx,bx
	mov	dx,OFFSET dos_message_05
	mov	si,OFFSET end_of_image
	test	cx,cx
	je	args_done
next_arg:
	lodsw
	xchg	ax,di
	mov	ax,ds: word ptr [di]
	cmp	al,'/'
	jne	exit_with_message
	cmp	ah,'a'
	jb	arg_switch
	and	ah,NEWAX_UPPER_CASE
arg_switch:
	cmp	ah,'M'
	je	arg_memory
	cmp	ds: byte ptr [di + 2h],NEWAX_STRING_TERMINATOR
	jne	exit_with_message
	mov	bx,OFFSET switch_table
find_switch:
	cmp	ds: byte ptr [bx],NEWAX_STRING_TERMINATOR
	je	exit_with_message
	cmp	ah,ds: byte ptr [bx]
	je	found_switch
	add	bx,3h
	jmp	find_switch
found_switch:
	mov	ax,ds: word ptr [bx + 1h]
set_switch:
	test	ds: word ptr [switches],ax
	jne	exit_with_message
	or	ds: word ptr [switches],ax
	dec	cx
	jne	next_arg
	jmp	args_done

;	/M:mmmmmm - at most 6 digits, from VESA_MIN_MEM_KIB to VESA_MAX_MEM_KIB

arg_memory:
	cmp	ds: byte ptr [di + 2h],':'
	jne	exit_with_message
	add	di,3h
	xor	ebp,ebp
	mov	bl,NEWAX_MEMORY_DIGITS
memory_digit:
	movzx	eax,ds: byte ptr [di]
	inc	di
	test	al,al
	je	memory_end
	sub	al,'0'
	cmp	al,9h
	ja	exit_with_message
	imul	ebp,ebp,10
	add	ebp,eax
	dec	bl
	jne	memory_digit
	cmp	ds: byte ptr [di],NEWAX_STRING_TERMINATOR
	jne	exit_with_message
memory_end:
	mov	dx,OFFSET dos_message_35
	cmp	ebp,VESA_MIN_MEM_KIB
	jb	exit_with_message
	cmp	ebp,VESA_MAX_MEM_KIB
	ja	exit_with_message
	shr	ebp,NEWAX_MEMORY_SHIFT
	mov	ds: word ptr [vesa_memory],bp
	mov	dx,OFFSET dos_message_05
	mov	ax,NEWAX_SWITCH_M
	jmp	set_switch

;	/U and /S must be the only switch

args_done:
	mov	ax,ds: word ptr [switches]
	test	ax,NEWAX_SWITCH_U OR NEWAX_SWITCH_S
	je	args_checked
	cmp	ax,NEWAX_SWITCH_U
	je	uninstall
	cmp	ax,NEWAX_SWITCH_S
	je	show_status
	jmp	exit_with_message
args_checked:
	call	Check_NEWAX_Install
	jne	go_install

;	NEWAX is resident (ES = its segment): apply the switches to it

	mov	dx,OFFSET dos_message_04
	mov	ax,ds: word ptr [switches]
	test	ax,ax
	je	exit_with_message
	test	ah,HIGH NEWAX_SWITCH_F
	jne	exit_with_message
	call	Apply_Switches
	jmp	exit_newax

go_install:
	test	ds: byte ptr [switches_high],HIGH NEWAX_SWITCH_F
	jne	install_forced
	call	Found_NVIDIA_Card
	jc	exit_with_message
	call	Write_Nvidia_Detect
	je	exit_newax
	call	Detect_Supported_Nvidia
	jc	exit_newax
install_forced:
	push	cs
	pop	es
	call	Check_VESA_Override_Function
	test	ds: byte ptr [switches_high],HIGH NEWAX_SWITCH_F
	jne	install_memory
	call	Write_Nvidia_Detect
install_memory:
	test	ds: byte ptr [switches_high],HIGH NEWAX_SWITCH_M
	jne	install_hook
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_GET_INFO
	mov	di,OFFSET end_of_image + NEWAX_ARG_POINTERS_SIZE
	push	cs
	pop	es
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	mov	dx,OFFSET dos_message_32
	jne	exit_with_message
	mov	ax,ds: word ptr [di].VbeInfoBlock.TotalMemory
	mov	ds: word ptr [vesa_memory],ax
install_hook:
	push	cs
	pop	es
	call	Apply_Switches
	mov	ax,(DOS_FUNC_GET_INTERRUPT_VECTOR SHL 8h) + VIDEO_INTERRUPT
	int	DOS_INTERRUPT
	mov	ds: word ptr [old_int_10],bx
	mov	ds: word ptr [old_int_10_segment],es
	mov	dx,OFFSET new_int_10
	mov	ax,(DOS_FUNC_SET_INTERRUPT_VECTOR SHL 8h) + VIDEO_INTERRUPT
	int	DOS_INTERRUPT
	mov	dx,OFFSET dos_message_33
	call	Print_String
	mov	es,ds: word ptr [DOS_OFFSET_pspEnvironment]
	mov	ah,DOS_FUNC_FREE_MEMORY
	int	DOS_INTERRUPT
	mov	ds: word ptr [DOS_OFFSET_pspEnvironment],DOS_NO_ENVIRONMENT
;	No mode of NEWAX is open. BankCount lies in the command tail, which is not needed any more
	mov	ds: word ptr [NEWAX_MODE_INFO].ModeInfoBlock.BankCount,0h
	mov	dx,OFFSET resident_end
	int	DOS_TSR_INTERRUPT

;	/U: the resident copy must still own INT 10h. The memory is released first, so that
;	nothing changes when DOS refuses.

uninstall:
	mov	dx,OFFSET dos_message_06
	call	Check_NEWAX_Install
	jne	exit_with_message
	mov	di,es
	mov	ax,(DOS_FUNC_GET_INTERRUPT_VECTOR SHL 8h) + VIDEO_INTERRUPT
	int	DOS_INTERRUPT
	mov	ax,es
	mov	es,di
	mov	dx,OFFSET dos_message_13
	cmp	bx,OFFSET new_int_10
	jne	exit_with_message
	cmp	ax,di
	jne	exit_with_message
	push	es: dword ptr [old_int_10]
	mov	ah,DOS_FUNC_FREE_MEMORY
	int	DOS_INTERRUPT
	pop	dx
	pop	ds
	jc	uninstall_failed
	mov	ax,(DOS_FUNC_SET_INTERRUPT_VECTOR SHL 8h) + VIDEO_INTERRUPT
	int	DOS_INTERRUPT
	push	cs
	pop	ds
	mov	dx,OFFSET dos_message_14
	jmp	exit_with_message
uninstall_failed:
	push	cs
	pop	ds
	mov	dx,OFFSET dos_message_13
	jmp	exit_with_message

;	/S

show_status:
	call	Check_VESA_Override_Function
	call	Found_NVIDIA_Card
	jnc	status_pci
	call	Check_NEWAX_Install
	jne	exit_with_message
status_forced:
	mov	dx,OFFSET dos_message_36
	call	Print_String
	jmp	status_functions
status_pci:
	call	Check_NEWAX_Install
	jne	status_pci_info
	test	ds: byte ptr [status_flag_0],NEWAX_DETECTED_PRIMARY
	je	status_forced
status_pci_info:
	movzx	eax,ds: word ptr [pci_version]
	shr	eax,HW_16BIT_HIGH
	mov	cx,1h
	mov	si,OFFSET dos_message_15 + 0Dh
	call	Write_Integer_Number
	movzx	eax,ds: word ptr [pci_version]
	shr	eax,HW_16BIT_HIGH SHR 1h
	and	eax,(1h SHL (HW_16BIT_HIGH SHR 1h)) - 1h
	mov	si,OFFSET dos_message_15 + 0Fh
	call	Write_Integer_Number
	mov	dx,OFFSET dos_message_15
	call	Print_String
	movzx	eax,ds: byte ptr [pci_mechanism]
	mov	si,OFFSET dos_message_16 + 11h
	mov	cx,3h
	call	Write_Integer_Number
	mov	dx,OFFSET dos_message_16
	call	Print_String
	movzx	eax,ds: byte ptr [pci_bus]
	inc	eax
	mov	si,OFFSET dos_message_17 + 0Dh
	call	Write_Integer_Number
	mov	dx,OFFSET dos_message_17
	call	Print_String
status_functions:
	mov	dx,OFFSET dos_message_18
	call	Print_String
	mov	dx,OFFSET dos_message_20
	test	es: byte ptr [status_flag],NEWAX_FLAG_SCANLINE_FAIL
	jne	status_scanline
	mov	dx,OFFSET dos_message_21
status_scanline:
	call	Print_String
	mov	dx,OFFSET dos_message_19
	call	Print_String
	mov	dx,OFFSET dos_message_20
	test	es: byte ptr [status_flag],NEWAX_FLAG_START_ADDRESS_FAIL
	jne	status_start_address
	mov	dx,OFFSET dos_message_21
status_start_address:
	call	Print_String
	mov	dx,OFFSET dos_message_41
	call	Print_String
	mov	dx,OFFSET dos_message_20
	cmp	es: byte ptr [linear_bank_ok],NEWAX_LINEAR_BANK_FAIL
	je	status_linear_bank
	mov	dx,OFFSET dos_message_21
status_linear_bank:
	call	Print_String
	call	Check_NEWAX_Install
	jne	status_card
	test	ds: byte ptr [status_flag_0],NEWAX_DETECTED_PRIMARY
	je	status_newax
status_card:
	call	Write_Nvidia_Detect
	je	exit_newax
	call	Detect_Supported_Nvidia
	mov	si,OFFSET dos_message_26 + 10h
	movzx	eax,ds: word ptr [nvidia_device_id]
	mov	cx,4h
	call	Write_Hex_Number
	mov	si,OFFSET dos_message_26 + 1Fh
	movzx	eax,ds: byte ptr [nvidia_revision]
	mov	cx,2h
	call	Write_Hex_Number
	mov	si,OFFSET dos_message_26 + 31h
	movzx	eax,ds: word ptr [nvidia_subsys_id]
	mov	cx,4h
	call	Write_Hex_Number
	mov	si,OFFSET dos_message_26 + 36h
	movzx	eax,ds: word ptr [nvidia_subsys_id_high]
	mov	cx,4h
	call	Write_Hex_Number
	mov	dx,OFFSET dos_message_26
	call	Print_String
	mov	si,OFFSET dos_message_28 + 0Eh
	movzx	eax,ds: byte ptr [pci_location_bus]
	mov	cx,3h
	call	Write_Integer_Number
	mov	si,OFFSET dos_message_28 + 1Bh
	movzx	eax,ds: byte ptr [pci_location]
	shr	eax,3h
	mov	cx,2h
	call	Write_Integer_Number
	mov	si,OFFSET dos_message_28 + 29h
	movzx	eax,ds: byte ptr [pci_location]
	and	eax,PCI_FUNCTION_MASK
	mov	cx,1h
	call	Write_Integer_Number
	mov	dx,OFFSET dos_message_28
	call	Print_String
status_newax:
	mov	dx,OFFSET dos_message_29
	call	Print_String
	mov	dx,OFFSET dos_message_31
	call	Check_NEWAX_Install
	jne	status_newax_print
	mov	dx,OFFSET dos_message_30
status_newax_print:
	call	Print_String
	cmp	dx,OFFSET dos_message_31
	je	exit_newax
	mov	bl,NEWAX_FLAG_TOGGLES
	call	Write_Flags
	test	es: byte ptr [status_flag],NEWAX_FLAG_FORCE_MEMORY
	je	exit_newax
	call	Write_Forced_Memory
	jmp	exit_newax

;#INPUT#######################################################################
;
;	DX = Message
;
;#OUTPUT######################################################################
;
;	AH = Changed
;
;#COMMENT#####################################################################
;
;	Write a string ended by '$'
;
;#############################################################################

Print_String	proc	near

	mov	ah,DOS_FUNC_DISPLAY_STRING
	int	DOS_INTERRUPT
	ret

Print_String	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	ZF = 1: This version is resident and ES is its segment
;	ZF = 0: NEWAX is not resident
;
;#COMMENT#####################################################################
;
;	Ask INT 10h for the NEWAX identification (4F17h, BX='MP'). The resident part answers
;	with its segment in ES and its version in BX. A different answer from a NEWAX of another
;	version, which keeps its data in other places, ends the program
;
;#############################################################################

Check_NEWAX_Install	proc	near

	push	es
	push	dx
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_MPID_FUNC
	mov	bx,'MP'
	int	VIDEO_INTERRUPT
	pop	dx
	cmp	ax,VESA_ID
	jne	newax_absent
	cmp	bx,NEWAX_MPID_SIGNATURE
	jne	newax_other_version
	pop	bx
	ret
newax_absent:
	pop	es
	ret
newax_other_version:
	mov	dx,OFFSET dos_message_40
	jmp	exit_with_message

Check_NEWAX_Install	endp

;#INPUT#######################################################################
;
;	ES = Segment that receives the settings (resident NEWAX or this program)
;	DS:[switches], DS:[vesa_memory] = Requested switches and forced memory
;
;#OUTPUT######################################################################
;
;	AX, BX, CX, DX, SI = Changed
;
;#COMMENT#####################################################################
;
;	Apply /M and toggle the /1 /2 /P /V settings, then tell the result
;
;#############################################################################

Apply_Switches	proc	near

	test	ds: byte ptr [switches_high],HIGH NEWAX_SWITCH_M
	je	apply_toggles
	mov	ax,ds: word ptr [vesa_memory]
	mov	es: word ptr [vesa_memory],ax
	or	es: byte ptr [status_flag],NEWAX_FLAG_FORCE_MEMORY
	call	Write_Forced_Memory
apply_toggles:
	mov	bl,ds: byte ptr [switches]
	xor	es: byte ptr [status_flag],bl

Apply_Switches	endp

;#INPUT#######################################################################
;
;	BL = Settings to tell (NEWAX_FLAG_*)
;	ES = Segment of the settings
;
;#OUTPUT######################################################################
;
;	AX, DX, SI = Changed
;
;#COMMENT#####################################################################
;
;	Write the state of the toggle settings selected in BL
;
;#############################################################################

Write_Flags	proc	near

	mov	si,OFFSET flag_dos_message
next_status_flag:
	lodsb
	test	al,al
	je	exit_write_flags
	test	bl,al
	je	skip_status_flag
	mov	dx,ds: word ptr [si]
	test	es: byte ptr [status_flag],al
	jne	print_status_flag
	mov	dx,ds: word ptr [si + 2h]
print_status_flag:
	call	Print_String
skip_status_flag:
	add	si,4h
	jmp	next_status_flag
exit_write_flags:
	ret

Write_Flags	endp

;#INPUT#######################################################################
;
;	ES = Segment of the settings
;
;#OUTPUT######################################################################
;
;	AX, CX, DX, SI = Changed
;
;#COMMENT#####################################################################
;
;	Write the forced VESA memory size in KiB
;
;#############################################################################

Write_Forced_Memory	proc	near

	mov	si,OFFSET dos_message_34 + 1Ch
	movzx	eax,es: word ptr [vesa_memory]
	shl	eax,NEWAX_MEMORY_SHIFT
	mov	cx,NEWAX_MEMORY_DIGITS
	call	Write_Integer_Number
	mov	dx,OFFSET dos_message_34
	jmp	Print_String

Write_Forced_Memory	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	CF = 1: The PCI BIOS is not available (DX = message)
;	CF = 0: The scan is done, NEWAX_DETECTED and NEWAX_DETECTED_PRIMARY tell what was found
;
;#COMMENT#####################################################################
;
;	Look for an Nvidia display controller. It is the primary one when it answers the VGA
;	ports (a controller that is not the primary one does not decode them)
;
;#############################################################################

Found_NVIDIA_Card	proc	near

	mov	ax,PCI_FUNC_INSTALLATION_CHECK
	xor	edi,edi
	int	PCI_INTERRUPT
	jc	no_pci_bios
	test	ah,ah
	jne	no_pci_bios
	cmp	edx,' ICP'
	jne	no_pci_bios
	mov	ds: byte ptr [pci_mechanism],al
	mov	ds: word ptr [pci_version],bx
	mov	ds: byte ptr [pci_bus],cl
	xor	bx,bx
read_pci_function:
	test	bl,PCI_FUNCTION_MASK
	jne	read_pci_register_0
	mov	ds: byte ptr [pci_multi],NEWAX_STRING_TERMINATOR
read_pci_register_0:
	xor	di,di
	call	Read_PCI_Data_Dword
	jc	next_pci_function
	cmp	cx,PCI_NO_DEVICE
	je	next_pci_function
	test	cx,cx
	je	next_pci_function
	test	bl,PCI_FUNCTION_MASK
	jne	test_pci_function
	push	ecx
	mov	di,PCI_HEADER_REGISTER
	call	Read_PCI_Data_Dword
	shr	ecx,HW_32BIT_HIGH
	mov	ds: byte ptr [pci_multi],cl
	pop	ecx
test_pci_function:
	cmp	cx,NVIDIA_PCI_ID
	jne	next_pci_function
	shr	ecx,HW_32BIT_HIGH
	mov	ds: word ptr [nvidia_device_id],cx
	mov	di,PCI_CLASS_CODE_REGISTER
	call	Read_PCI_Data_Dword
	mov	ds: byte ptr [nvidia_revision],cl
	and	ecx,PCI_CLASS_MASK
	cmp	ecx,PCI_CLASS_VGA
	jne	next_pci_function
	mov	di,PCI_SUBSYSTEM_ID_REGISTER
	call	Read_PCI_Data_Dword
	mov	ds: dword ptr [nvidia_subsys_id],ecx
	or	ds: byte ptr [status_flag_0],NEWAX_DETECTED
	call	Test_Primary_Display
	je	next_pci_function
	or	ds: byte ptr [status_flag_0],NEWAX_DETECTED_PRIMARY
	mov	ds: word ptr [pci_location],bx
	clc
	ret
next_pci_function:
	test	bl,PCI_FUNCTION_MASK
	jne	next_pci_function_number
	test	ds: byte ptr [pci_multi],PCI_MULTIFUNCTION_FLAG
	jne	next_pci_function_number
	or	bl,PCI_FUNCTION_MASK
next_pci_function_number:
	inc	bl
	jne	read_pci_function
	cmp	bh,ds: byte ptr [pci_bus]
	jae	end_pci_scan
	inc	bh
	jmp	read_pci_function
end_pci_scan:
	clc
	ret
no_pci_bios:
	mov	dx,OFFSET dos_message_03
	stc
	ret

Found_NVIDIA_Card	endp

;#INPUT#######################################################################
;
;	BX = Bus and device/function of a VGA controller
;
;#OUTPUT######################################################################
;
;	ZF = 1: Another VGA controller answers the VGA ports, so this is not the primary one
;	ZF = 0: Primary VGA controller
;
;#COMMENT#####################################################################
;
;	Stop the controller from decoding I/O and memory accesses (command register, 16 bits
;	so the status bits are left alone), write a value in the PEL mask register and read
;	it back: only another VGA controller can answer. The command register is restored
;
;#############################################################################

Test_Primary_Display	proc	near

	mov	dx,VGA_PEL_MASK_REG
	in	al,dx
	push	ax
	mov	al,VGA_PEL_MASK_ID1
	out	dx,al
	mov	di,PCI_COMMAND_REGISTER
	call	Read_PCI_Data_Dword
	mov	si,cx
	and	cx,NOT PCI_COMMAND_IO_MEMORY
	movzx	ebp,bx
	shl	ebp,HW_16BIT_HIGH
	or	ebp,PCI_ENABLE + PCI_COMMAND_REGISTER
	mov	dx,PCI_REG_START
	mov	eax,ebp
	cli
	out	dx,eax
	mov	dx,PCI_REG_DATA
	mov	ax,cx
	out	dx,ax
	mov	dx,VGA_PEL_MASK_REG
	mov	al,VGA_PEL_MASK_ID2
	out	dx,al
	in	al,dx
	mov	cl,al
	mov	dx,PCI_REG_START
	mov	eax,ebp
	out	dx,eax
	mov	dx,PCI_REG_DATA
	mov	ax,si
	out	dx,ax
	sti
	mov	dx,VGA_PEL_MASK_REG
	pop	ax
	out	dx,al
	cmp	cl,VGA_PEL_MASK_ID2
	ret

Test_Primary_Display	endp

;#INPUT#######################################################################
;
;	BX = Bus and device/function, DI = Register
;
;#OUTPUT######################################################################
;
;	CF = 1: The read failed
;	CF = 0: ECX = Doubleword
;
;#COMMENT#####################################################################
;
;	Read a doubleword of the PCI configuration space with the PCI BIOS. Register 0 of
;	function 1 to 7 is read directly when the BIOS tells that the function is absent.
;	All the registers except ECX are preserved, whatever the PCI BIOS does
;
;#############################################################################

Read_PCI_Data_Dword	proc	near

	push	eax
	push	ebx
	push	edx
	push	esi
	push	edi
	push	ebp
	mov	ax,PCI_FUNC_READ_CONFIGURATION_DWORD
	int	PCI_INTERRUPT
	jc	exit_read_pci
	test	ah,ah
	stc
	jne	exit_read_pci
	test	di,di
	jne	valid_pci_read
	test	bl,PCI_FUNCTION_MASK
	je	valid_pci_read
	cmp	ecx,PCI_NO_DEVICE_LONG
	jne	valid_pci_read
	movzx	eax,bx
	shl	eax,HW_16BIT_HIGH
	or	eax,PCI_ENABLE
	mov	dx,PCI_REG_START
	out	dx,eax
	mov	dx,PCI_REG_DATA
	in	eax,dx
	xchg	eax,ecx
valid_pci_read:
	clc
exit_read_pci:
	pop	ebp
	pop	edi
	pop	esi
	pop	edx
	pop	ebx
	pop	eax
	ret

Read_PCI_Data_Dword	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	ZF = 1: Nvidia graphic card not detected as primary
;	ZF = 0: Nvidia graphic card detected as primary
;
;#COMMENT#####################################################################
;
;	Write the result of the Nvidia graphic card detection
;
;#############################################################################

Write_Nvidia_Detect	proc	near

	mov	dx,OFFSET dos_message_22
	call	Print_String
	mov	dx,OFFSET dos_message_24
	test	ds: byte ptr [status_flag_0],NEWAX_DETECTED
	je	print_nvidia_detect
	mov	dx,OFFSET dos_message_23
	test	ds: byte ptr [status_flag_0],NEWAX_DETECTED_PRIMARY
	jne	print_nvidia_detect
	mov	dx,OFFSET dos_message_25
print_nvidia_detect:
	call	Print_String
	test	ds: byte ptr [status_flag_0],NEWAX_DETECTED_PRIMARY
	ret

Write_Nvidia_Detect	endp

;#INPUT#######################################################################
;
;	NONE
;
;#OUTPUT######################################################################
;
;	CF = 1: The card has a different extended register layout (message written)
;	CF = 0: Supported
;
;#COMMENT#####################################################################
;
;	Detect the Nvidia generations that NEWAX supports. Function 4F06h reports the
;	scan line length in bytes: it changes when the extended offset register (CRTC 3Bh)
;	is changed only on the generations that use that register. The registers are
;	restored
;
;#############################################################################

Detect_Supported_Nvidia	proc	near

	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_GET_SCANLINE
	mov	bx,VESA_GET_SCANLINE_LEN
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	jne	valid_nvidia_generation
	push	bx
	call	Get_CRTC_Port
	mov	al,NVIDIA_CRTC_UNLOCK_REG
	out	dx,al
	inc	dx
	in	al,dx
	mov	cl,al
	dec	dx
	mov	ax,(NVIDIA_CRTC_UNLOCK_VALUE SHL 8h) + NVIDIA_CRTC_UNLOCK_REG
	out	dx,ax
	mov	al,NVIDIA_EXTENDED_OFFSET
	out	dx,al
	inc	dx
	in	al,dx
	mov	ch,al
	xor	al,1h
	dec	dx
	mov	ah,al
	mov	al,NVIDIA_EXTENDED_OFFSET
	out	dx,ax
	push	cx
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_GET_SCANLINE
	mov	bx,VESA_GET_SCANLINE_LEN
	int	VIDEO_INTERRUPT
	pop	cx
	call	Get_CRTC_Port
	mov	al,NVIDIA_EXTENDED_OFFSET
	mov	ah,ch
	out	dx,ax
	mov	al,NVIDIA_CRTC_UNLOCK_REG
	mov	ah,cl
	out	dx,ax
	pop	cx
	cmp	cx,bx
	je	no_supported_nvidia
valid_nvidia_generation:
	clc
	ret
no_supported_nvidia:
	mov	dx,OFFSET dos_message_39
	call	Print_String
	stc
	ret

Detect_Supported_Nvidia	endp

;#INPUT#######################################################################
;
;	ES = Segment that receives the results (this program or the resident NEWAX)
;
;#OUTPUT######################################################################
;
;	ES = Segment of the results
;
;#COMMENT#####################################################################
;
;	Find out whether the original VBIOS has working 4F06h (get scan line length) and
;	4F07h (set display start) functions, and whether window A works when a mode is open
;	as linear (see Test_Linear_Bank). When NEWAX is resident the results saved at
;	installation are used, otherwise the functions are tried in the 640x480x8 VESA mode
;	(the screen is cleared and the title written again)
;
;#############################################################################

Check_VESA_Override_Function	proc	near

	pusha
	call	Check_NEWAX_Install
	je	exit_check_vesa
	push	cs
	pop	es
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_OPEN_VIDEO_MODE
	mov	bx,VESA_VIDEO_MODE_640X480X8
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	jne	fail_direct_check
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_GET_SCANLINE
	mov	bl,VESA_GET_SCANLINE_LEN
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	je	valid_func_scanline
	or	ds: byte ptr [status_flag],NEWAX_FLAG_SCANLINE_FAIL
valid_func_scanline:
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_GET_START_ADDRESS
	mov	bx,VESA_SET_START_ADDRESS
	mov	cx,VESA_TEST_HORIZONTAL_START
	mov	dx,VESA_TEST_VERTICAL_START
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	je	check_linear_bank
	or	ds: byte ptr [status_flag],NEWAX_FLAG_START_ADDRESS_FAIL
check_linear_bank:
	call	Test_Linear_Bank
fail_direct_check:
	push	cs
	pop	es
	mov	ax,(VGA_FUNC_SET_MODE SHL 8h) + VGA_VIDEO_MODE_80x25XTEXT
	int	VIDEO_INTERRUPT
	mov	dx,OFFSET dos_message_00
	call	Print_String
exit_check_vesa:
	popa
	ret

Check_VESA_Override_Function	endp

;#INPUT#######################################################################
;
;	DS = CS
;
;#OUTPUT######################################################################
;
;	AX, BX, CX, DX, ES, DI = Changed
;	linear_bank_ok = NEWAX_LINEAR_BANK_OK when window A moves in the linear mode
;
;#COMMENT#####################################################################
;
;	Open the 640x480x8 mode as linear and find out whether the bank of window A changes
;	the memory that the window shows. The first bytes of bank 1 and bank 0 are set to
;	different values (the content of the video memory is not known after a mode set),
;	then bank 1 is read again: the first value means that the banks are different
;	memories, the second one that the window does not move. Bank 0 is read again too,
;	to be sure that the window keeps what is written in it. Anything unexpected (the
;	mode does not open, the VBIOS refuses a bank, another value) counts as a window
;	that does not work. 4F02h uses the result to clear the linear modes
;
;#############################################################################

Test_Linear_Bank	proc	near

	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_OPEN_VIDEO_MODE
	mov	bx,VESA_VIDEO_MODE_640X480X8 + (VESA_OPEN_LINEAR_FLAG SHL 8h)
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	jne	exit_test_linear_bank
	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_GET_VIDEO_MODE_INFO
	mov	cx,VESA_VIDEO_MODE_640X480X8
	mov	di,OFFSET end_of_image + NEWAX_ARG_POINTERS_SIZE
	push	cs
	pop	es
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	jne	exit_test_linear_bank
	mov	es,ds: word ptr [di].ModeInfoBlock.WinASegment
	mov	dx,1h
	call	Select_Test_Bank
	jne	exit_test_linear_bank
	mov	es: byte ptr [NEWAX_BANK_TEST_OFFSET],NEWAX_BANK_TEST_EMPTY
	xor	dx,dx
	call	Select_Test_Bank
	jne	exit_test_linear_bank
	mov	es: byte ptr [NEWAX_BANK_TEST_OFFSET],NEWAX_BANK_TEST_MARK
	mov	dx,1h
	call	Select_Test_Bank
	jne	exit_test_linear_bank
	cmp	es: byte ptr [NEWAX_BANK_TEST_OFFSET],NEWAX_BANK_TEST_EMPTY
	jne	exit_test_linear_bank
	xor	dx,dx
	call	Select_Test_Bank
	jne	exit_test_linear_bank
	cmp	es: byte ptr [NEWAX_BANK_TEST_OFFSET],NEWAX_BANK_TEST_MARK
	jne	exit_test_linear_bank
	mov	ds: byte ptr [linear_bank_ok],NEWAX_LINEAR_BANK_OK
exit_test_linear_bank:
	ret

Test_Linear_Bank	endp

;#INPUT#######################################################################
;
;	DX = Bank
;
;#OUTPUT######################################################################
;
;	ZF = 1: The VBIOS selected the bank
;	AX, BX = Changed
;
;#COMMENT#####################################################################
;
;	Select a bank of window A
;
;#############################################################################

Select_Test_Bank	proc	near

	mov	ax,(VESA_ID SHL 8h) + VESA_FUNC_SET_BANK
	xor	bx,bx
	int	VIDEO_INTERRUPT
	cmp	ax,VESA_ID
	ret

Select_Test_Bank	endp

;#INPUT#######################################################################
;
;	EAX = Number, CX = Digits, SI = Position of the last digit
;
;#OUTPUT######################################################################
;
;	NONE
;
;#COMMENT#####################################################################
;
;	Write a number, as decimal or hexadecimal digits, at the end of a message
;
;#############################################################################

Write_Hex_Number	proc	near

	pushad
	mov	bx,10h
	jmp	Write_Digits

Write_Hex_Number	endp

Write_Integer_Number	proc	near

	pushad
	mov	bx,10

Write_Integer_Number	endp

Write_Digits	proc	near

	movzx	ebx,bx
next_integer_digit:
	xor	edx,edx
	div	ebx
	add	dl,'0'
	cmp	dl,'9'
	jbe	store_integer_digit
	add	dl,7h
store_integer_digit:
	mov	ds: byte ptr [si],dl
	dec	si
	loop	next_integer_digit
	popad
	ret

Write_Digits	endp

;	Messages and tables (not resident)

dos_message_01:
	DB	'Invalid DOS version (5.0 or above)',0Dh,0Ah,'$'
dos_message_02:
	DB	'Failed to detect 80386 or above processor',0Dh,0Ah,'$'
dos_message_03:
	DB	'Fail to detect PCI BIOS',0Dh,0Ah,'$'
dos_message_04:
	DB	'NEWAX already installed',0Dh,0Ah,'$'
dos_message_05:
	DB	'Use: NEWAX.COM [/2] [/P] [/1] [/F] [/V] [/M:mmmmmm] - Install TSR',0Dh,0Ah
	DB	'     NEWAX.COM /U  - Uninstall from memory',0Dh,0Ah
	DB	'     NEWAX.COM /S  - View status',0Dh,0Ah
	DB	'               [/2] = Toggle VESA 2.0/3.0',0Dh,0Ah
	DB	'               [/P] = Toggle VBE/PMI',0Dh,0Ah
	DB	'               [/1] = Toggle one page mode',0Dh,0Ah
	DB	'               [/V] = Toggle force VSync off',0Dh,0Ah
	DB	'               [/F] = Force NEWAX installation',0Dh,0Ah
	DB	'               [/M:mmmmmm] = Set VESA memory to mmmmmm KiB',0Dh,0Ah,'$'
dos_message_06:
	DB	'NEWAX not installed',0Dh,0Ah,'$'
dos_message_08:
	DB	'One page mode: Disabled',0Dh,0Ah,'$'
dos_message_09:
	DB	'VESA 2.0: Enabled',0Dh,0Ah,'$'
dos_message_10:
	DB	'VESA 2.0: Disabled',0Dh,0Ah,'$'
dos_message_11:
	DB	'VBE/PMI: Enabled',0Dh,0Ah,'$'
dos_message_12:
	DB	'VBE/PMI: Disabled',0Dh,0Ah,'$'
dos_message_13:
	DB	'Can''t uninstall NEWAX',0Dh,0Ah,'$'
dos_message_14:
	DB	'NEWAX uninstalled',0Dh,0Ah,'$'
dos_message_15:
	DB	'PCI version: X.X',0Dh,0Ah,'$'
dos_message_16:
	DB	'PCI mechanism: XXX',0Dh,0Ah,'$'
dos_message_17:
	DB	'PCI buses: XXX',0Dh,0Ah,'$'
dos_message_18:
	DB	'Original Logical Scanline Length (4F06h): $'
dos_message_19:
	DB	'Original Display Start Address/Panning (4F07h): $'
dos_message_20:
	DB	'Fail',0Dh,0Ah,'$'
dos_message_21:
	DB	'Supported',0Dh,0Ah,'$'
dos_message_22:
	DB	'Nvidia graphic card: $'
dos_message_23:
	DB	'Detected',0Dh,0Ah,'$'
dos_message_24:
	DB	'Not detected',0Dh,0Ah,'$'
dos_message_25:
	DB	'Detected but no primary',0Dh,0Ah,'$'
dos_message_26:
	DB	'PCI_ID: 10DE_XXXX - Revision: XX - SUBSYS_ID: XXXX_XXXX',0Dh,0Ah,'$'
dos_message_28:
	DB	'Bus number: XXX - Device: XX - Function: X',0Dh,0Ah,'$'
dos_message_29:
	DB	'NEWAX: $'
dos_message_30:
	DB	'Installed',0Dh,0Ah,'$'
dos_message_31:
	DB	'Not installed',0Dh,0Ah,'$'
dos_message_32:
	DB	'VESA not found',0Dh,0Ah,'$'
dos_message_33:
	DB	'NEWAX installed',0Dh,0Ah,'$'
dos_message_34:
	DB	'Forced VESA memory to: 000000 KiB',0Dh,0Ah,'$'
dos_message_35:
	DB	'Invalid forced VESA memory (256-262144 KiB)',0Dh,0Ah,'$'
dos_message_36:
	DB	'NEWAX installed with /F switch',0Dh,0Ah,'$'
dos_message_37:
	DB	'Vsync status: Forced to off',0Dh,0Ah,'$'
dos_message_38:
	DB	'Vsync status: Default',0Dh,0Ah,'$'
dos_message_39:
	DB	'NEWAX support: Incompatible Nvidia graphic card detected',0Dh,0Ah,'$'
dos_message_40:
	DB	'Another version of NEWAX is installed',0Dh,0Ah,'$'
dos_message_41:
	DB	'Bank switching in linear mode: $'

;	Switch letter, then the switch value (the toggles use the bits of the resident status flag)

switch_table:
	DB	'1'
	DW	NEWAX_FLAG_ONE_PAGE
	DB	'2'
	DW	NEWAX_FLAG_VESA2
	DB	'P'
	DW	NEWAX_FLAG_PMI
	DB	'V'
	DW	NEWAX_FLAG_VSYNC_OFF
	DB	'F'
	DW	NEWAX_SWITCH_F
	DB	'U'
	DW	NEWAX_SWITCH_U
	DB	'S'
	DW	NEWAX_SWITCH_S
	DB	NEWAX_STRING_TERMINATOR

;	Toggle setting, message when it is set, message when it is clear

flag_dos_message:
	DB	NEWAX_FLAG_ONE_PAGE
	DW	OFFSET dos_message_07,OFFSET dos_message_08
	DB	NEWAX_FLAG_VESA2
	DW	OFFSET dos_message_09,OFFSET dos_message_10
	DB	NEWAX_FLAG_PMI
	DW	OFFSET dos_message_11,OFFSET dos_message_12
	DB	NEWAX_FLAG_VSYNC_OFF
	DW	OFFSET dos_message_37,OFFSET dos_message_38
	DB	NEWAX_STRING_TERMINATOR

;	Work areas after the end of the file, not stored in it: the pointers to the words
;	of the command line (at most 64) and then the buffer of function 4F00h (512 bytes)

end_of_image:
	CODE ENDS
	END start_code
