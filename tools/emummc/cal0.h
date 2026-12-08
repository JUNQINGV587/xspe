/* SPDX-License-Identifier: GPL-3.0-or-later */
/* cal0.h - a synthetic PRODINFO (the calibration binary, "CAL0") and an empty PRODINFOF (the calibration file, a
   FAT12) for a console of its own (tools/emummc; the values and their sources in cal0.c) */
#ifndef EMUMMC_CAL0_H
#define EMUMMC_CAL0_H

#include <stdint.h>

#define CAL0_SIZE 0x8000u      /* the calibration binary as Atmosphère reads it: the header and the body */
#define CAL0_BODY_SIZE 0x7FC0u /* the body: the rest of the 8000h bytes */
#define CALF_META 0x8000u      /* PRODINFOF's bytes made: its FAT12's boot sector, FATs and root folder */

/* the CRC-16 of a calibration block: the reflected polynomial A001h (8005h), 55AAh in, nothing out */
uint16_t cal0_crc16(const void *data, uint32_t n);

/* the synthetic calibration binary into OUT (CAL0_SIZE bytes) */
void cal0_make(uint8_t *out);

/* the first CALF_META bytes of an empty FAT12 of SIZE bytes (512-byte sectors) into OUT; the rest of it is free
   clusters */
void calf_make(uint8_t *out, uint32_t size);

#endif
