// Copyright (c) The go-boot authors. All Rights Reserved.
//
// Use of this source code is governed by the license
// that can be found in the LICENSE file.

#include "go_asm.h"
#include "textflag.h"

TEXT cpuinit(SB),NOSPLIT|NOFRAME,$0
	// Keep the firmware stack and interrupt state for EFI boot service calls.

	// Unified Extensible Firmware Interface (UEFI) Specification
	// Version 2.10

	// 2.3.4.1 Handoff State
	MOVQ	CX, ·imageHandle(SB)
	MOVQ	DX, ·systemTable(SB)

	// 12.3 Simple Text Input Protocol
	MOVQ	48(DX), AX			// SystemTable_ConIn(DX)
	MOVQ	AX, ·conIn(SB)			// Console.In

	// 12.4 Simple Text Output Protocol
	MOVQ	64(DX), AX			// SystemTable_ConOut(DX)
	MOVQ	AX, ·conOut(SB)			// Console.Out

	// UEFI x64 uses the Microsoft ABI: 16-byte call alignment, 32 bytes
	// of caller-provided shadow space. Reserve another 16 for out parameters.
	ANDQ	$-16, SP
	SUBQ	$48, SP
	MOVQ	96(DX), R12		// EFI_SYSTEM_TABLE.BootServices
	LEAQ	loadedImageGUID<>(SB), DX
	LEAQ	32(SP), R8
	CALL	*152(R12)		// HandleProtocol(imageHandle, guid, &loadedImage)
	TESTQ	AX, AX
	JNZ	bootstrapFailed
	MOVQ	32(SP), AX
	MOVQ	64(AX), R13		// ImageBase
	MOVQ	72(AX), R14		// ImageSize
	ADDQ	R13, R14
	ADDQ	$4095, R14
	ANDQ	$-4096, R14		// first page after the loaded image
	MOVQ	R13, runtime∕goos·RamStart(SB)

	// Keep the heap contiguous with the loaded image. AllocateAddress
	// succeeds only if firmware can give us the whole requested range.
	MOVQ	runtime∕goos·RamSize(SB), R15
	ADDQ	R13, R15
	SUBQ	R14, R15
	JCS	badSize
	SHRQ	$12, R15		// requested pages
	MOVQ	$0x8000000000000009, AX	// EFI_OUT_OF_RESOURCES if below minimum
reserve:
	CMPQ	R15, $4096		// minimum 16 MiB beyond the image
	JB	noMemory
	MOVQ	R14, 40(SP)
	MOVQ	$2, CX			// AllocateAddress
	MOVQ	$2, DX			// EfiLoaderData
	MOVQ	R15, R8
	LEAQ	40(SP), R9
	CALL	*40(R12)		// AllocatePages(type, memType, pages, &address)
	TESTQ	AX, AX
	JZ	reserved
	SHRQ	$1, R15
	JMP	reserve
reserved:
	SHLQ	$12, R15
	ADDQ	R14, R15		// end of granted pages
	MOVQ	R15, AX
	SUBQ	R13, AX
	MOVQ	AX, runtime∕goos·RamSize(SB)
	CLI
	CALL	sse_enable(SB)
	MOVQ	R15, SP
	SUBQ	runtime∕goos·RamStackOffset(SB), SP
	JMP	runtime·rt0_amd64_tamago(SB)

badSize:
	XORQ	R15, R15
	MOVQ	$0x8000000000000009, AX
noMemory:
	// COM1: requested base, remaining page budget, and EFI status.
	MOVQ	AX, R11
	MOVQ	R14, BX
	CALL	bootHex<>(SB)
	MOVQ	R15, BX
	CALL	bootHex<>(SB)
	MOVQ	R11, AX
bootstrapFailed:
	MOVQ	AX, BX
	CALL	bootHex<>(SB)
	CLI
stopped:
	HLT
	JMP	stopped

// COM1 diagnostic before Go or the EFI console wrapper is initialized.
// Each value is printed as 16 hex digits followed by a space.
TEXT bootHex<>(SB),NOSPLIT|NOFRAME,$0
	MOVQ	$16, CX
digit:
	ROLQ	$4, BX
	MOVQ	BX, R8
	ANDQ	$15, R8
	ADDQ	$48, R8
	CMPQ	R8, $57
	JBE	send
	ADDQ	$39, R8
send:
	MOVW	$0x3fd, DX
	INB
	TESTB	$32, AL
	JZ	send
	MOVW	$0x3f8, DX
	MOVQ	R8, AX
	OUTB
	DECQ	CX
	JNZ	digit
	MOVB	$32, AL
	OUTB
	RET

// EFI_LOADED_IMAGE_PROTOCOL_GUID in EFI byte order.
DATA loadedImageGUID<>+0(SB)/8, $0x11d295625b1b31a1
DATA loadedImageGUID<>+8(SB)/8, $0x3b7269c9a0003f8e
GLOBL loadedImageGUID<>(SB), RODATA|NOPTR, $16
