#!/usr/bin/env python3
"""Produce compact metrics from the raw benchmark and sensor logs."""
import glob
import csv
import datetime
import json
import pathlib
import re
import statistics

root = pathlib.Path(__file__).parent
metrics = {}
for governor in ('schedutil', 'performance', 'ondemand'):
    for threads in (1, 4):
        values = []
        for path in root.glob(f'comparison/{governor}-{threads}-*.txt'):
            match = re.search(r'events per second:\s+([\d.]+)', path.read_text())
            if match:
                values.append(float(match[1]))
        if values:
            metrics[f'cpu_{governor}_{threads}_events_per_second'] = {
                'median': statistics.median(values), 'trials': values}
for scheduler in ('mq-deadline', 'none', 'kyber'):
    for mode in ('read', 'randread'):
        values = []
        for path in root.glob(f'comparison/{scheduler}-{mode}-*.json'):
            try:
                values.append(json.loads(path.read_text())['jobs'][0]['read']['iops'])
            except (ValueError, KeyError, IndexError):
                continue
        if values:
            metrics[f'io_{scheduler}_{mode}_iops'] = {
                'median': statistics.median(values), 'trials': values}
for kb in (128, 512, 2048):
    values = []
    for path in root.glob(f'readahead/{kb}-*.json'):
        try:
            values.append(json.loads(path.read_text())['jobs'][0]['read']['bw_bytes'] / 1048576)
        except (ValueError, KeyError, IndexError):
            continue
    if values:
        metrics[f'readahead_{kb}_mib_s'] = {'median': statistics.median(values), 'trials': values}
temps = []
cooling = []
previous = None
with (root / 'sensors.jsonl').open() as stream, (root / 'sensors.csv').open('w') as output:
    writer = csv.writer(output)
    writer.writerow(['utc', 'temperature_c', 'cpu_khz', 'gpu_hz', 'sd_read_bytes_s', 'sd_write_bytes_s', 'rx_bytes_s', 'tx_bytes_s'])
    for line in stream:
        try:
            sample = json.loads(line)
            temps.append(int(sample['/sys/class/thermal/thermal_zone0/temp']) / 1000)
            cooling.append(int(sample['/sys/class/thermal/cooling_device0/cur_state']))
            counters = [int(sample['/sys/block/mmcblk0/stat'].split()[i]) * 512 for i in (2, 6)]
            counters += [int(sample[f'/sys/class/net/end0/statistics/{direction}_bytes']) for direction in ('rx', 'tx')]
            rates = [''] * 4
            if previous:
                elapsed = sample['time'] - previous[0]
                rates = [round((v - old) / elapsed, 1) for v, old in zip(counters, previous[1])]
            previous = (sample['time'], counters)
            writer.writerow([datetime.datetime.fromtimestamp(sample['time'], datetime.timezone.utc).isoformat(), temps[-1], sample.get('/sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq'), sample.get('/sys/class/devfreq/ff300000.gpu/cur_freq'), *rates])
        except (ValueError, KeyError, TypeError):
            continue
if temps:
    metrics['temperature_c'] = {'min': min(temps), 'max': max(temps), 'samples': len(temps)}
    metrics['cpu_cooling_max_state'] = max(cooling)
print(json.dumps(metrics, indent=2))
