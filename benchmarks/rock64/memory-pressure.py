#!/usr/bin/env python3
"""Run only inside the bounded transient systemd unit documented in README."""
import pathlib
import time

start = time.monotonic()
blocks = []
for index in range(384 * 256):
    # Distinct compressible 4 KiB pages, not the kernel's shared zero page.
    blocks.append(bytearray(index.to_bytes(4, 'little') * 1024))
checksum = 0
for block in blocks:
    checksum += int.from_bytes(block[:4], 'little')
    block[-1] ^= 1
assert checksum == sum(range(len(blocks)))
print(f'Validated {len(blocks) * 4096 // 1048576} MiB in {time.monotonic() - start:.3f}s')
print('zram mm_stat:', pathlib.Path('/sys/block/zram0/mm_stat').read_text().strip())
