#ifndef CNVME_H
#define CNVME_H
#include <stdint.h>

/// Reads the raw 512-byte NVMe SMART / Health log (log page 02h) of the first
/// SMART-capable internal drive. Read-only. Returns 0, or an IOKit error code.
int32_t yarrow_read_nvme_smart(uint8_t out[512]);

#endif
