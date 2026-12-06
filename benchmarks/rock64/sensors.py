#!/usr/bin/env python3
"""Sample exposed sensors and cumulative I/O counters once a second."""
import glob
import json
import pathlib
import time

def read(path):
    try:
        return pathlib.Path(path).read_text().strip()
    except (OSError, UnicodeError):
        return None

while True:
    paths = []
    for pattern in (
        '/sys/class/thermal/thermal_zone*/temp',
        '/sys/class/thermal/cooling_device*/cur_state',
        '/sys/class/hwmon/hwmon*/*_input',
        '/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq',
        '/sys/class/devfreq/*/cur_freq',
        '/sys/block/mmcblk*/stat',
        '/sys/block/zram*/mm_stat',
        '/sys/block/zram*/io_stat',
        '/sys/class/net/end0/statistics/*',
        '/proc/pressure/*',
    ):
        paths.extend(glob.glob(pattern))
    sample = {p: read(p) for p in paths}
    sample.update(time=time.time(), meminfo=read('/proc/meminfo'),
                  cpu=read('/proc/stat'), vmstat=read('/proc/vmstat'))
    print(json.dumps(sample), flush=True)
    time.sleep(1)
