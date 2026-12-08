/* SPDX-License-Identifier: GPL-3.0-or-later */
/* cal0.h - a synthetic PRODINFO (the calibration binary, "CAL0") and an empty PRODINFOF (the calibration file, a
   FAT12) for a console of its own (tools/emummc; the values and their sources in cal0.c) */
#ifndef EMUMMC_CAL0_H
#define EMUMMC_CAL0_H

#include "rsa.h"

#include <stdint.h>

#define CAL0_SIZE 0x8000u      /* the calibration binary as Atmosphère reads it: the header and the body */
#define CAL0_BODY_SIZE 0x7FC0u /* the body: the rest of the 8000h bytes */
#define CALF_META 0x8000u      /* PRODINFOF's bytes made: its FAT12's boot sector, FATs and root folder */

/* the CRC-16 of a calibration block: the reflected polynomial A001h (8005h), 55AAh in, nothing out */
uint16_t cal0_crc16(const void *data, uint32_t n);

/* the eTicket device key of a synthetic calibration: the key pair, the key that encrypts it (the keys file's
   eticket_rsa_kek), the IV of its AES-CTR, the device id the fuses give */
typedef struct {
    const rsa2048 *key;
    uint8_t kek[16], iv[16];
    uint64_t device_id;
} cal0_es;

/* the eTicket key's seed: the same key pair in every image (cal0.c) */
#define CAL0_ES_SEED "xspe emummc: the eTicket device key of a console of its own"

/* the synthetic calibration binary into OUT (CAL0_SIZE bytes); with ES its eTicket device key and certificate, else
   those blocks zeros */
void cal0_make(uint8_t *out, const cal0_es *es);

/* the first CALF_META bytes of an empty FAT12 of SIZE bytes (512-byte sectors) into OUT; the rest of it is free
   clusters */
void calf_make(uint8_t *out, uint32_t size);

#endif
