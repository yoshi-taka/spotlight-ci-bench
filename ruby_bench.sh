#!/bin/bash
set -euo pipefail
variant="${1:-control}"
work="${RUNNER_TEMP:-/tmp}/ruby-build-bench"
rm -rf "$work"
mkdir -p "$work"
echo "variant=$variant"
echo "os=$(sw_vers -productVersion) arch=$(uname -m) cpus=$(sysctl -n hw.ncpu)"
echo "mdutil_before: $(mdutil -s / 2>&1 | tr '\n' ' ')"
(
  while true; do
    ps -axo pcpu=,comm= | awk '
      /mds|mdworker|corespotlightd/ { cpu+=$1; n++; if ($1>max) max=$1 }
      END { if (n>0) printf "%.1f %d %.1f\n", cpu, n, max }' || true
    sleep 1
  done
) > "$work/spotlight_samples.txt" 2>&1 &
sampler=$!
trap 'kill "$sampler" 2>/dev/null || true' EXIT
cd "$work"
t0=$(date +%s)
curl -fsSL --retry 3 -o ruby.tar.gz https://cache.ruby-lang.org/pub/ruby/4.1/ruby-4.1.0.tar.gz
t1=$(date +%s)
tar xzf ruby.tar.gz
t2=$(date +%s)
cd ruby-4.1.0
./configure --disable-install-doc >/dev/null
t3=$(date +%s)
make -j"$(sysctl -n hw.ncpu)" >/dev/null
t4=$(date +%s)
make test-all TESTS='test/ruby/test_array.rb' >/dev/null
t5=$(date +%s)
sleep 2
kill "$sampler" 2>/dev/null || true
wait "$sampler" 2>/dev/null || true
echo "download_s=$((t1-t0)) extract_s=$((t2-t1)) configure_s=$((t3-t2)) make_s=$((t4-t3)) test_array_s=$((t5-t4))"
echo "spotlight_samples=$(wc -l < "$work/spotlight_samples.txt" | tr -d ' ')"
awk '{sum+=$1; if ($1>max) max=$1; if ($2>maxn) maxn=$2; if ($3>maxone) maxone=$3; n++} END {if (n) printf "spotlight_avg_cpu=%.1f spotlight_max_cpu=%.1f spotlight_max_procs=%d spotlight_max_one=%.1f\n", sum/n, max, maxn, maxone; else print "spotlight=0"}' "$work/spotlight_samples.txt"
