#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sysbench=(/nix/store/*-sysbench-1.0.20/bin/sysbench)
for op in read write; do
  "${sysbench[0]}" memory --threads=4 --memory-block-size=64M --memory-scope=local --memory-oper="$op" --memory-total-size=1024G --time=10 run > "benchmarks/rock64/memory-$op-64M.txt"
done
openssl speed -seconds 3 -bytes 16384 -aead -evp aes-128-gcm > benchmarks/rock64/crypto-aes-gcm.txt 2>&1
openssl speed -seconds 3 -bytes 16384 -evp sha256 > benchmarks/rock64/crypto-sha256.txt 2>&1
