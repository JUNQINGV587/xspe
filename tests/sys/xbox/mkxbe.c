/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * mkxbe: an Xbox disc image of our own for the machine's tests (tests.cmake): an XISO (XDVDFS [XDVDFS])
 * whose root has default.xbe and data\hello.txt. The XBE [CAUSTIK-XBE] (retail keys) calls the kernel
 * by its thunk table, with the IA-32 forms src/isa/i386 decodes, in this order:
 *
 *   1  NtAllocateVirtualMemory, then a word written and read back in the pages it gave
 *   2  RtlInitAnsiString, NtOpenFile of D:\data\hello.txt
 *   3  NtReadFile of its 6 bytes
 *   4  NtClose
 *   5  PsCreateSystemThreadEx with 94h bytes of TLS: the thread stores its context when its TLS area
 *      is right below its stack's base (FS:4 - 94h is KTHREAD.TlsData, as the XAPI's index -25h
 *      needs), and sets an event
 *   6  KeWaitForSingleObject on the event; the context stored
 *   7  NtWaitForSingleObject on the thread's handle: it has ended
 *   8  NtCreateFile of \Device\Harddisk0\Partition1\out.txt
 *   9  NtWriteFile "ok", NtClose
 *  10  XeLoadSection of the section that is not preloaded; its first word
 *  11  a critical section entered twice and left twice: its LockCount -1 again
 *  12  NtOpenFile of D:\data as a directory, NtQueryDirectoryFile with the mask "*.txt": hello.txt,
 *      then STATUS_NO_MORE_FILES
 *  13  a timer due in 1 ms with a DPC: the wait on it ends, and the DPC has stored its context
 *  14  KeDelayExecutionThread for 10 ms
 *  15  ExAllocatePoolWithTag, ExQueryPoolBlockSize, ExFreePool
 *  16  MmAllocateContiguousMemory: an address at 80000000h or above
 *  17  NtQueryFullAttributesFile of D:\default.xbe: its size
 *  18  NtOpenFile of \Device\Harddisk0\Partition0 (the disk, its config area), NtReadFile of its sector
 *      4 (512 bytes at 800h, zeros on a new disk), NtWriteFile of a word there and NtReadFile of it again
 *  19  the NV2A on the bus: PMC_BOOT_0 read; a DMA object in PRAMIN, channel 0 in DMA mode, a push
 *      buffer of one jump word, DMA_PUT written: the pusher took it (DMA_GET at its end)
 *  20  an interrupt routine at the GPU's level 3 (HalGetInterruptVector, KeInitializeInterrupt,
 *      KeConnectInterrupt), PCRTC's vblank interrupt enabled: at the vblank the routine runs (it stores
 *      its context, acknowledges the vblank, queues a DPC), the DPC sets the event the program waits
 *      on; then KeDisconnectInterrupt
 *  21  NtOpenFile of \Device\Harddisk0\Partition3 (the volume), NtDeviceIoControlFile: the drive's
 *      geometry (512-byte sectors), the partition's place (80000h, 2EE00000h bytes, number 3); a sector
 *      written (dropped), NtFsControlFile FSCTL_DISMOUNT_VOLUME, NtClose
 *  22  the I/O ports: OUT DX, AL of 5Ah to 80C1h (a GPIO register of the ACPI block), then IN AL, DX
 *      reads it back
 *  23  AvSendTVEncoderOption VIDEO_ENC_GET_SETTINGS: a PAL console's settings, 50 Hz, the standard cable
 *      (00800301h)
 *  24  the APU's voice processor: PIO_FREE (FE820010h) reads 80h, its method queue empty
 *  25  DbgPrint, KeQuerySystemTime, then HalReturnToFirmware(2): the run ends
 *
 * A step that fails calls KeBugCheck with its number. Usage: mkxbe OUTDIR -> OUTDIR/test.iso.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SECTOR 2048
#define SECTORS 44
static uint8_t iso[SECTORS * SECTOR];

#define XBE_SIZE 0x4000
static uint8_t xbe[XBE_SIZE];
#define BASE 0x10000u
#define TEXT 0x11000u
#define DATA 0x12000u
#define EXTRA 0x13000u

static void put16(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }
static void put32(uint8_t *p, uint32_t v) { put16(p, v); put16(p + 2, v >> 16); }
static uint8_t *at(uint32_t va) { return xbe + (va - BASE); }

/* ---- the thunk table: the ordinals the program imports, in its slots ---- */
enum { NtAllocateVirtualMemory, RtlInitAnsiString, NtOpenFile, NtReadFile, NtClose, PsCreateSystemThreadEx,
       KeWaitForSingleObject, KeSetEvent, NtWaitForSingleObject, NtCreateFile, NtWriteFile, XeLoadSection,
       DbgPrint, KeQuerySystemTime, HalReturnToFirmware, KeBugCheck, RtlInitializeCriticalSection,
       RtlEnterCriticalSection, RtlLeaveCriticalSection, NtQueryDirectoryFile, KeInitializeTimerEx, KeInitializeDpc,
       KeSetTimer, KeDelayExecutionThread, ExAllocatePoolWithTag, ExQueryPoolBlockSize, ExFreePool,
       MmAllocateContiguousMemory, NtQueryFullAttributesFile, HalGetInterruptVector, KeInitializeInterrupt,
       KeConnectInterrupt, KeDisconnectInterrupt, KeInsertQueueDpc, NtDeviceIoControlFile, NtFsControlFile,
       AvSendTVEncoderOption, IMPORTS };
static const uint32_t ordinal[IMPORTS] = { 184, 289, 202, 219, 187, 255, 159, 145, 233, 190, 236, 327, 8, 128, 49, 95,
                                           291, 277, 294, 207, 113, 107, 149, 99, 15, 23, 17, 165, 210,
                                           44, 109, 98, 100, 119, 196, 200, 2 };
#define THUNK(i) (DATA + 4u * (i))

/* the data: variables and strings */
#define V_BASE (DATA + 0x100)
#define V_SIZE (DATA + 0x104)
#define V_HANDLE (DATA + 0x108)
#define V_IOSB (DATA + 0x110)
#define V_STR (DATA + 0x120)
#define V_OA (DATA + 0x130)
#define V_BUF (DATA + 0x140)
#define V_EVENT (DATA + 0x160)
#define V_THREAD (DATA + 0x170)
#define V_FLAG (DATA + 0x174)
#define S_HELLO (DATA + 0x200)
#define S_OUT (DATA + 0x220)
#define S_OK (DATA + 0x260)
#define S_DBG (DATA + 0x270)
#define S_DATA (DATA + 0x500)
#define S_MASK (DATA + 0x510)
#define S_XBE (DATA + 0x520)
#define V_MASK (DATA + 0x2C0)
#define V_TMP (DATA + 0x2C8)
#define V_FLAG2 (DATA + 0x2CC)
#define V_CS (DATA + 0x2E0)
#define V_TIMER (DATA + 0x300)
#define V_DPC (DATA + 0x340)
#define V_DELAY (DATA + 0x360)
#define V_INFO (DATA + 0x380)
#define S_P0 (DATA + 0x540)
#define V_OFF (DATA + 0x600)
#define V_SECT (DATA + 0x800)
#define V_PB (DATA + 0xA00)
#define V_KINT (DATA + 0xA40)
#define V_DPC2 (DATA + 0xAC0)
#define V_EVENT2 (DATA + 0xAE0)
#define V_FLAG3 (DATA + 0xAF0)
#define V_IRQL (DATA + 0xAF4)
#define S_P3 (DATA + 0xB00)
#define V_GEO (DATA + 0xB40)
#define NV2A 0xFD000000u
#define SEC_HEADERS (BASE + 0x300)

/* ---- a few IA-32 forms ---- */
static uint32_t pc = TEXT;
static void b(uint32_t v) { *at(pc) = (uint8_t)v; pc++; }
static void d(uint32_t v) { put32(at(pc), v); pc += 4; }
static void push_imm(uint32_t v) { b(0x68); d(v); }
static void push_mem(uint32_t a) { b(0xFF); b(0x35); d(a); }                 /* PUSH r/m32, [disp32] */
static void call_thunk(int i) { b(0xFF); b(0x15); d(THUNK(i)); }            /* CALL r/m32, [disp32] */
static void mov_eax_mem(uint32_t a) { b(0x8B); b(0x05); d(a); }             /* MOV r32, r/m32 (not moffs) */
static void mov_ebx_mem(uint32_t a) { b(0x8B); b(0x1D); d(a); }
static void mov_mem_eax(uint32_t a) { b(0x89); b(0x05); d(a); }
static void cmp_eax(uint32_t v) { b(0x3D); d(v); }
static void add_esp(uint32_t v) { b(0x83); b(0xC4); b(v); }
static void mov_mem_imm(uint32_t a, uint32_t v) { b(0xC7); b(0x05); d(a); d(v); }   /* MOV r/m32, imm32 */

#define STEPS 25
static uint32_t fail_at[STEPS + 1];
static uint32_t fixup[128], fixup_step[128];
static int fixups;
static void jcc_fail(uint32_t cc, int step)                                 /* Jcc rel32 to step's failure */
{
	b(0x0F); b(cc);
	fixup[fixups] = pc; fixup_step[fixups++] = (uint32_t)step;
	d(0);
}
static void jne_fail(int step) { jcc_fail(0x85, step); }
static void jb_fail(int step) { jcc_fail(0x82, step); }
static void je_fail(int step) { jcc_fail(0x84, step); }
static void check_eax(uint32_t v, int step) { cmp_eax(v); jne_fail(step); }

static void program(void)
{
	uint32_t thread_fn, dpc_fn, isr_fn, dpc2_fn;
	int s;
	/* 1: 64 KiB of virtual memory, then a word in it */
	push_imm(4); push_imm(0x1000); push_imm(V_SIZE); push_imm(0); push_imm(V_BASE);
	call_thunk(NtAllocateVirtualMemory); check_eax(0, 1);
	mov_eax_mem(V_BASE); cmp_eax(0); je_fail(1);
	mov_ebx_mem(V_BASE);
	b(0xC7); b(0x03); d(0x55AA55AA);                                         /* MOV [EBX], imm32 */
	b(0x8B); b(0x03);                                                        /* MOV EAX, [EBX] */
	check_eax(0x55AA55AA, 1);
	/* 2: D:\data\hello.txt opened */
	push_imm(S_HELLO); push_imm(V_STR); call_thunk(RtlInitAnsiString);
	push_imm(0x60); push_imm(1); push_imm(V_IOSB); push_imm(V_OA); push_imm(0x80100000u); push_imm(V_HANDLE);
	call_thunk(NtOpenFile); check_eax(0, 2);
	/* 3: its bytes */
	push_imm(0); push_imm(16); push_imm(V_BUF); push_imm(V_IOSB); push_imm(0); push_imm(0); push_imm(0);
	push_mem(V_HANDLE); call_thunk(NtReadFile); check_eax(0, 3);
	mov_eax_mem(V_IOSB + 4); check_eax(6, 3);
	mov_eax_mem(V_BUF); check_eax(0x6C6C6568, 3);                            /* "hell" */
	/* 4 */
	push_mem(V_HANDLE); call_thunk(NtClose); check_eax(0, 4);
	/* 5: a thread (its routine below) */
	push_imm(0); push_imm(0); push_imm(0); push_imm(0x77);
	fixup[fixups] = pc + 1; fixup_step[fixups++] = 100;                     /* the routine's address */
	push_imm(0);
	push_imm(0); push_imm(0x94); push_imm(0x4000); push_imm(0); push_imm(V_THREAD);
	call_thunk(PsCreateSystemThreadEx); check_eax(0, 5);
	/* 6 */
	push_imm(0); push_imm(0); push_imm(0); push_imm(0); push_imm(V_EVENT);
	call_thunk(KeWaitForSingleObject); check_eax(0, 6);
	mov_eax_mem(V_FLAG); check_eax(0x77, 6);
	/* 7 */
	push_imm(0); push_imm(0); push_mem(V_THREAD); call_thunk(NtWaitForSingleObject); check_eax(0, 7);
	/* 8: a file on the hard disk */
	push_imm(S_OUT); push_imm(V_STR); call_thunk(RtlInitAnsiString);
	push_imm(0x60); push_imm(5); push_imm(0); push_imm(0x80); push_imm(0); push_imm(V_IOSB); push_imm(V_OA);
	push_imm(0xC0100000u); push_imm(V_HANDLE);
	call_thunk(NtCreateFile); check_eax(0, 8);
	/* 9 */
	push_imm(0); push_imm(2); push_imm(S_OK); push_imm(V_IOSB); push_imm(0); push_imm(0); push_imm(0);
	push_mem(V_HANDLE); call_thunk(NtWriteFile); check_eax(0, 9);
	push_mem(V_HANDLE); call_thunk(NtClose); check_eax(0, 9);
	/* 10: the third section */
	push_imm(SEC_HEADERS + 2 * 56); call_thunk(XeLoadSection); check_eax(0, 10);
	mov_eax_mem(EXTRA); check_eax(0xC0DEF00Du, 10);
	/* 11: a critical section */
	push_imm(V_CS); call_thunk(RtlInitializeCriticalSection);
	push_imm(V_CS); call_thunk(RtlEnterCriticalSection);
	push_imm(V_CS); call_thunk(RtlEnterCriticalSection);
	mov_eax_mem(V_CS + 20); check_eax(2, 11);                                /* RecursionCount */
	push_imm(V_CS); call_thunk(RtlLeaveCriticalSection);
	push_imm(V_CS); call_thunk(RtlLeaveCriticalSection);
	mov_eax_mem(V_CS + 16); check_eax(0xFFFFFFFFu, 11);                      /* LockCount */
	/* 12: a directory */
	push_imm(S_DATA); push_imm(V_STR); call_thunk(RtlInitAnsiString);
	push_imm(0x21); push_imm(1); push_imm(V_IOSB); push_imm(V_OA); push_imm(0x80100001u); push_imm(V_HANDLE);
	call_thunk(NtOpenFile); check_eax(0, 12);
	push_imm(S_MASK); push_imm(V_MASK); call_thunk(RtlInitAnsiString);
	push_imm(0); push_imm(V_MASK); push_imm(1); push_imm(0x100); push_imm(V_INFO); push_imm(V_IOSB);
	push_imm(0); push_imm(0); push_imm(0); push_mem(V_HANDLE);
	call_thunk(NtQueryDirectoryFile); check_eax(0, 12);
	mov_eax_mem(V_INFO + 0x3C); check_eax(9, 12);
	mov_eax_mem(V_INFO + 0x40); check_eax(0x6C6C6568, 12);                   /* "hell" */
	push_imm(0); push_imm(0); push_imm(1); push_imm(0x100); push_imm(V_INFO); push_imm(V_IOSB);
	push_imm(0); push_imm(0); push_imm(0); push_mem(V_HANDLE);
	call_thunk(NtQueryDirectoryFile); check_eax(0x80000006u, 12);
	push_mem(V_HANDLE); call_thunk(NtClose); check_eax(0, 12);
	/* 13: a timer and its DPC (its routine below) */
	push_imm(0); push_imm(V_TIMER); call_thunk(KeInitializeTimerEx);
	push_imm(0x99);
	fixup[fixups] = pc + 1; fixup_step[fixups++] = 101;
	push_imm(0);
	push_imm(V_DPC); call_thunk(KeInitializeDpc);
	push_imm(V_DPC); push_imm(0xFFFFFFFFu); push_imm(0xFFFFD8F0u); push_imm(V_TIMER);     /* -10000: 1 ms */
	call_thunk(KeSetTimer); check_eax(0, 13);
	push_imm(0); push_imm(0); push_imm(0); push_imm(0); push_imm(V_TIMER);
	call_thunk(KeWaitForSingleObject); check_eax(0, 13);
	mov_eax_mem(V_FLAG2); check_eax(0x99, 13);
	/* 14: 10 ms */
	push_imm(V_DELAY); push_imm(0); push_imm(0); call_thunk(KeDelayExecutionThread); check_eax(0, 14);
	/* 15: the pool */
	push_imm(0x74736574); push_imm(100); call_thunk(ExAllocatePoolWithTag);
	cmp_eax(0); je_fail(15);
	mov_mem_eax(V_TMP);
	push_mem(V_TMP); call_thunk(ExQueryPoolBlockSize); check_eax(100, 15);
	push_mem(V_TMP); call_thunk(ExFreePool);
	/* 16 */
	push_imm(0x2000); call_thunk(MmAllocateContiguousMemory);
	cmp_eax(0x80000000u); jb_fail(16);
	/* 17 */
	push_imm(S_XBE); push_imm(V_STR); call_thunk(RtlInitAnsiString);
	push_imm(V_INFO); push_imm(V_OA); call_thunk(NtQueryFullAttributesFile); check_eax(0, 17);
	mov_eax_mem(V_INFO + 40); check_eax(XBE_SIZE, 17);
	/* 18: the disk's config area, sector 4 */
	push_imm(S_P0); push_imm(V_STR); call_thunk(RtlInitAnsiString);
	push_imm(0x10); push_imm(3); push_imm(V_IOSB); push_imm(V_OA); push_imm(0xC0100000u); push_imm(V_HANDLE);
	call_thunk(NtOpenFile); check_eax(0, 18);
	push_imm(V_OFF); push_imm(512); push_imm(V_SECT); push_imm(V_IOSB); push_imm(0); push_imm(0); push_imm(0);
	push_mem(V_HANDLE); call_thunk(NtReadFile); check_eax(0, 18);
	mov_eax_mem(V_IOSB + 4); check_eax(512, 18);
	mov_eax_mem(V_SECT); check_eax(0, 18);
	mov_ebx_mem(V_SECT + 4);                                                 /* EBX: a word that is 0 */
	b(0xC7); b(0x05); d(V_SECT); d(0x97315286u);                             /* MOV [V_SECT], imm32 */
	push_imm(V_OFF); push_imm(512); push_imm(V_SECT); push_imm(V_IOSB); push_imm(0); push_imm(0); push_imm(0);
	push_mem(V_HANDLE); call_thunk(NtWriteFile); check_eax(0, 18);
	b(0x89); b(0x1D); d(V_SECT);                                             /* MOV [V_SECT], EBX */
	push_imm(V_OFF); push_imm(512); push_imm(V_SECT); push_imm(V_IOSB); push_imm(0); push_imm(0); push_imm(0);
	push_mem(V_HANDLE); call_thunk(NtReadFile); check_eax(0, 18);
	mov_eax_mem(V_SECT); check_eax(0x97315286u, 18);
	push_mem(V_HANDLE); call_thunk(NtClose); check_eax(0, 18);
	/* 19: the NV2A: its id, then a push buffer of one jump word */
	mov_eax_mem(NV2A); check_eax(0x02A000A3u, 19);                           /* PMC_BOOT_0 */
	mov_mem_imm(NV2A + 0x701000, 0x303D);                                    /* PRAMIN: a DMA object of RAM */
	mov_mem_imm(NV2A + 0x701004, 0x03FFFFFF);
	mov_mem_imm(NV2A + 0x701008, 3);
	mov_mem_imm(NV2A + 0x3240, V_PB);                                        /* DMA_PUT and DMA_GET: empty */
	mov_mem_imm(NV2A + 0x3244, V_PB);
	mov_mem_imm(NV2A + 0x2504, 1);                                           /* PFIFO MODE: channel 0 DMA */
	mov_mem_imm(NV2A + 0x3204, 0x100);                                       /* CACHE1 PUSH1 */
	mov_mem_imm(NV2A + 0x3200, 1);                                           /* CACHE1 PUSH0 */
	mov_mem_imm(NV2A + 0x3220, 1);                                           /* CACHE1 DMA_PUSH */
	mov_mem_imm(NV2A + 0x322C, 0x100);                                       /* DMA_INSTANCE: PRAMIN 1000h */
	mov_mem_imm(NV2A + 0x3250, 1);                                           /* CACHE1 PULL0 */
	mov_mem_imm(NV2A + 0x800040, V_PB + 4);                                  /* USER: channel 0's DMA_PUT */
	mov_eax_mem(NV2A + 0x800044); check_eax(V_PB + 4, 19);                   /* DMA_GET */
	/* 20: the GPU's interrupt at a vblank */
	push_imm(V_IRQL); push_imm(3); call_thunk(HalGetInterruptVector);
	push_imm(1); push_imm(0); push_mem(V_IRQL); b(0x50);                     /* PUSH EAX: the vector */
	push_imm(0x55);
	fixup[fixups] = pc + 1; fixup_step[fixups++] = 102;
	push_imm(0);
	push_imm(V_KINT); call_thunk(KeInitializeInterrupt);
	push_imm(V_KINT); call_thunk(KeConnectInterrupt); check_eax(1, 20);
	push_imm(0);
	fixup[fixups] = pc + 1; fixup_step[fixups++] = 103;
	push_imm(0);
	push_imm(V_DPC2); call_thunk(KeInitializeDpc);
	mov_mem_imm(NV2A + 0x600140, 1);                                         /* PCRTC_INTR_EN_0: VBLANK */
	mov_mem_imm(NV2A + 0x000140, 1);                                         /* PMC_INTR_EN_0 */
	push_imm(0); push_imm(0); push_imm(0); push_imm(0); push_imm(V_EVENT2);
	call_thunk(KeWaitForSingleObject); check_eax(0, 20);
	mov_eax_mem(V_FLAG3); check_eax(0x55, 20);
	mov_mem_imm(NV2A + 0x000140, 0);
	push_imm(V_KINT); call_thunk(KeDisconnectInterrupt); check_eax(1, 20);
	/* 21: a partition as a volume */
	push_imm(S_P3); push_imm(V_STR); call_thunk(RtlInitAnsiString);
	push_imm(0x10); push_imm(3); push_imm(V_IOSB); push_imm(V_OA); push_imm(0xC0100000u); push_imm(V_HANDLE);
	call_thunk(NtOpenFile); check_eax(0, 21);
	push_imm(0x18); push_imm(V_GEO); push_imm(0); push_imm(0); push_imm(0x70000); push_imm(V_IOSB);
	push_imm(0); push_imm(0); push_imm(0); push_mem(V_HANDLE); call_thunk(NtDeviceIoControlFile); check_eax(0, 21);
	mov_eax_mem(V_GEO + 20); check_eax(512, 21);                             /* BytesPerSector */
	push_imm(0x20); push_imm(V_GEO); push_imm(0); push_imm(0); push_imm(0x74004); push_imm(V_IOSB);
	push_imm(0); push_imm(0); push_imm(0); push_mem(V_HANDLE); call_thunk(NtDeviceIoControlFile); check_eax(0, 21);
	mov_eax_mem(V_GEO); check_eax(0x80000, 21);                              /* StartingOffset */
	mov_eax_mem(V_GEO + 8); check_eax(0x2EE00000, 21);                       /* PartitionLength */
	mov_eax_mem(V_GEO + 20); check_eax(3, 21);                               /* PartitionNumber */
	push_imm(V_OFF); push_imm(512); push_imm(V_SECT); push_imm(V_IOSB); push_imm(0); push_imm(0); push_imm(0);
	push_mem(V_HANDLE); call_thunk(NtWriteFile); check_eax(0, 21);
	push_imm(0); push_imm(0); push_imm(0); push_imm(0); push_imm(0x90020); push_imm(V_IOSB);
	push_imm(0); push_imm(0); push_imm(0); push_mem(V_HANDLE); call_thunk(NtFsControlFile); check_eax(0, 21);
	push_mem(V_HANDLE); call_thunk(NtClose); check_eax(0, 21);
	/* 22: a GPIO register */
	b(0x66); b(0xBA); b(0xC1); b(0x80);                                      /* MOV DX, 80C1h */
	b(0xB0); b(0x5A);                                                        /* MOV AL, 5Ah */
	b(0xEE);                                                                 /* OUT DX, AL */
	b(0x31); b(0xC0);                                                        /* XOR EAX, EAX */
	b(0xEC);                                                                 /* IN AL, DX */
	check_eax(0x5A, 22);
	/* 23: the video encoder's settings */
	push_imm(V_TMP); push_imm(0); push_imm(6); push_imm(0); call_thunk(AvSendTVEncoderOption);
	mov_eax_mem(V_TMP); check_eax(0x00800301u, 23);
	/* 24: the APU */
	mov_eax_mem(0xFE820010u); check_eax(0x80, 24);
	/* 25 */
	push_imm(S_DBG); call_thunk(DbgPrint); add_esp(4);
	push_imm(V_BUF); call_thunk(KeQuerySystemTime);
	push_imm(2); call_thunk(HalReturnToFirmware);
	b(0xEB); b(0xFE);                                                        /* JMP $: not reached */
	/* the failures */
	for (s = 1; s <= STEPS; s++) {
		fail_at[s] = pc;
		push_imm((uint32_t)s); call_thunk(KeBugCheck);
		b(0xEB); b(0xFE);
	}
	/* the thread's routine (stdcall, its context): the context stored (plus FS:4 - 94h - TlsData,
	 * 0 when the TLS area is in its place), the event set */
	thread_fn = pc;
	b(0x64); b(0xA1); d(4);                                                  /* MOV EAX, FS:[4] */
	b(0x2D); d(0x94);                                                        /* SUB EAX, 94h */
	b(0x64); b(0x8B); b(0x0D); d(0x28);                                      /* MOV ECX, FS:[28h] */
	b(0x2B); b(0x41); b(0x28);                                               /* SUB EAX, [ECX+28h] */
	b(0x03); b(0x44); b(0x24); b(0x04);                                      /* ADD EAX, [ESP+4] */
	mov_mem_eax(V_FLAG);
	push_imm(0); push_imm(1); push_imm(V_EVENT); call_thunk(KeSetEvent);
	b(0xC2); b(0x04); b(0x00);                                               /* RET 4 */
	/* the DPC's routine (stdcall: the DPC, its context, two arguments): the context stored */
	dpc_fn = pc;
	b(0x8B); b(0x44); b(0x24); b(0x08);                                      /* MOV EAX, [ESP+8] */
	b(0x89); b(0x05); d(V_FLAG2);
	b(0xC2); b(0x10); b(0x00);                                               /* RET 16 */
	/* the interrupt's routine (stdcall: the KINTERRUPT, its context -> TRUE): the context stored, the
	 * vblank acknowledged, the DPC queued */
	isr_fn = pc;
	b(0x8B); b(0x44); b(0x24); b(0x08);                                      /* MOV EAX, [ESP+8] */
	mov_mem_eax(V_FLAG3);
	mov_mem_imm(NV2A + 0x600100, 1);                                         /* PCRTC_INTR_0: VBLANK cleared */
	push_imm(0); push_imm(0); push_imm(V_DPC2); call_thunk(KeInsertQueueDpc);
	b(0xB8); d(1);                                                           /* MOV EAX, 1 */
	b(0xC2); b(0x08); b(0x00);                                               /* RET 8 */
	/* its DPC: the event set */
	dpc2_fn = pc;
	push_imm(0); push_imm(1); push_imm(V_EVENT2); call_thunk(KeSetEvent);
	b(0xC2); b(0x10); b(0x00);                                               /* RET 16 */
	for (s = 0; s < fixups; s++) {
		if (fixup_step[s] == 102)
			put32(at(fixup[s]), isr_fn);
		else if (fixup_step[s] == 103)
			put32(at(fixup[s]), dpc2_fn);
		else if (fixup_step[s] == 100)
			put32(at(fixup[s]), thread_fn);
		else if (fixup_step[s] == 101)
			put32(at(fixup[s]), dpc_fn);
		else
			put32(at(fixup[s]), fail_at[fixup_step[s]] - (fixup[s] + 4));
	}
}

static void xbe_make(void)
{
	static const char *names[3] = { ".text", ".data", ".extra" };
	uint32_t name_at = BASE + 0x400;
	int i;
	memcpy(xbe, "XBEH", 4);
	put32(xbe + 0x104, BASE);
	put32(xbe + 0x108, 0x1000);
	put32(xbe + 0x10C, XBE_SIZE);
	put32(xbe + 0x110, 0x178);
	put32(xbe + 0x118, BASE + 0x200);                                        /* the certificate */
	put32(xbe + 0x11C, 3);
	put32(xbe + 0x120, SEC_HEADERS);
	put32(xbe + 0x128, TEXT ^ 0xA8FC57ABu);                                  /* the retail keys */
	put32(xbe + 0x130, 0x10000);
	put32(xbe + 0x158, DATA ^ 0x5B6D40B6u);
	put32(at(BASE + 0x200), 0x1D0);
	put32(at(BASE + 0x208), 0x58540001);                                     /* the title: "XT" 0001 */
	for (i = 0; i < 3; i++) {
		uint8_t *h = at(SEC_HEADERS + 56u * (uint32_t)i);
		uint32_t va = TEXT + 0x1000u * (uint32_t)i;
		put32(h, i == 0 ? 6 : i == 1 ? 3 : 1);                               /* bit 1: preloaded */
		put32(h + 4, va);
		put32(h + 8, 0x1000);
		put32(h + 12, va - BASE);
		put32(h + 16, i == 2 ? 0x100 : 0x1000);
		put32(h + 20, name_at);
		strcpy((char *)at(name_at), names[i]);
		name_at += (uint32_t)strlen(names[i]) + 1;
	}
	for (i = 0; i < IMPORTS; i++)
		put32(at(THUNK(i)), 0x80000000u | ordinal[i]);
	put32(at(V_SIZE), 0x10000);
	/* the OBJECT_ATTRIBUTES: no root, the name V_STR, OBJ_CASE_INSENSITIVE */
	put32(at(V_OA + 4), V_STR);
	put32(at(V_OA + 8), 0x40);
	/* a notification event, not signaled: its header's list empty */
	*at(V_EVENT) = 0; *at(V_EVENT + 2) = 4;
	put32(at(V_EVENT + 8), V_EVENT + 8); put32(at(V_EVENT + 12), V_EVENT + 8);
	strcpy((char *)at(S_HELLO), "D:\\data\\hello.txt");
	strcpy((char *)at(S_OUT), "\\Device\\Harddisk0\\Partition1\\out.txt");
	strcpy((char *)at(S_OK), "ok");
	strcpy((char *)at(S_DBG), "mkxbe: the program ran its steps\n");
	strcpy((char *)at(S_DATA), "D:\\data");
	strcpy((char *)at(S_MASK), "*.txt");
	strcpy((char *)at(S_XBE), "D:\\default.xbe");
	strcpy((char *)at(S_P0), "\\Device\\Harddisk0\\Partition0");
	put32(at(V_OFF), 0x800);
	strcpy((char *)at(S_P3), "\\Device\\Harddisk0\\Partition3");
	put32(at(V_DELAY), 0xFFFE7960u); put32(at(V_DELAY + 4), 0xFFFFFFFFu);    /* -100000: 10 ms */
	put32(at(EXTRA), 0xC0DEF00Du);
	/* the push buffer: one jump to the word after it */
	put32(at(V_PB), (V_PB + 4) | 1);
	*at(V_EVENT2) = 0; *at(V_EVENT2 + 2) = 4;
	put32(at(V_EVENT2 + 8), V_EVENT2 + 8); put32(at(V_EVENT2 + 12), V_EVENT2 + 8);
	program();
}

/* ---- the XISO: sector 32 the volume, 33 the root, 34 data\, 35 hello.txt, 36.. default.xbe ---- */
static uint32_t entry(uint8_t *dir, uint32_t off, uint16_t left, uint16_t right, uint32_t sector, uint32_t size,
                      uint8_t attr, const char *name)
{
	uint32_t n = (uint32_t)strlen(name);
	put16(dir + off, left); put16(dir + off + 2, right);
	put32(dir + off + 4, sector); put32(dir + off + 8, size);
	dir[off + 12] = attr; dir[off + 13] = (uint8_t)n;
	memcpy(dir + off + 14, name, n);
	return (off + 14 + n + 3) & ~3u;
}

int main(int argc, char **argv)
{
	char path[4096];
	uint8_t *vol = iso + 32 * SECTOR, *root = iso + 33 * SECTOR, *data = iso + 34 * SECTOR;
	uint32_t next;
	FILE *f;
	if (argc != 2) {
		fprintf(stderr, "usage: mkxbe OUTDIR\n");
		return 2;
	}
	xbe_make();
	memcpy(vol, "MICROSOFT*XBOX*MEDIA", 20);
	put32(vol + 0x14, 33); put32(vol + 0x18, SECTOR);
	memcpy(vol + 0x7EC, "MICROSOFT*XBOX*MEDIA", 20);
	memset(root, 0xFF, SECTOR);
	memset(data, 0xFF, SECTOR);
	/* the root's tree: "data" first, "default.xbe" to its right (names compare in upper case) */
	next = entry(root, 0, 0, 0, 34, SECTOR, 0x10, "data");
	put16(root + 2, (uint16_t)(next / 4));
	entry(root, next, 0, 0, 36, XBE_SIZE, 0x80, "default.xbe");
	entry(data, 0, 0, 0, 35, 6, 0x80, "hello.txt");
	memcpy(iso + 35 * SECTOR, "hello\n", 6);
	memcpy(iso + 36 * SECTOR, xbe, XBE_SIZE);
	snprintf(path, sizeof path, "%s/test.iso", argv[1]);
	f = fopen(path, "wb");
	if (!f || fwrite(iso, 1, sizeof iso, f) != sizeof iso || fclose(f) != 0) {
		fprintf(stderr, "mkxbe: cannot write %s\n", path);
		return 1;
	}
	return 0;
}
