#!/bin/bash
set -euo pipefail
variant="${1:-control}"
work="${RUNNER_TEMP:-/tmp}/spotlight-bench"
rm -rf "$work"
mkdir -p "$work/src" "$work/obj" "$work/files"
echo "variant=$variant"
echo "os=$(sw_vers -productVersion) arch=$(uname -m) cpus=$(sysctl -n hw.ncpu)"
echo "mdutil_before: $(mdutil -s / 2>&1 | tr '\n' ' ')"
if [ "$variant" = "disabled" ]; then
  sudo mdutil -a -i off
  sudo mdutil -X /
  echo "mdutil_after_disable: $(mdutil -s / 2>&1 | tr '\n' ' ')"
fi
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

awk 'BEGIN {
  print "#include <stdio.h>";
  for (j=1; j<=2500; j++) printf "static int fn_%d(int x){ return (x * %d) ^ (x + %d); }\n", j, j, j;
  print "int main(void){ long s=0;";
  for (j=1; j<=2500; j++) printf "s += fn_%d((int)s + %d);\n", j, j;
  print "printf(\"%ld\\n\", s); return 0; }";
}' > "$work/src/big.c"

t0=$(date +%s)
for i in $(seq 1 4000); do printf 'file %s\n' "$i" > "$work/files/f${i}.txt"; done
t1=$(date +%s)

seq 1 200 | xargs -P "$(sysctl -n hw.ncpu)" -I{} clang -O2 -c "$work/src/big.c" -o "$work/obj/f{}.o"
t2=$(date +%s)

sleep 2
kill "$sampler" 2>/dev/null || true
wait "$sampler" 2>/dev/null || true

echo "files_elapsed_s=$((t1-t0)) compile_elapsed_s=$((t2-t1))"
echo "spotlight_samples=$(wc -l < "$work/spotlight_samples.txt" | tr -d ' ')"
awk '{sum+=$1; if ($1>max) max=$1; if ($2>maxn) maxn=$2; if ($3>maxone) maxone=$3; n++} END {if (n) printf "spotlight_avg_cpu=%.1f spotlight_max_cpu=%.1f spotlight_max_procs=%d spotlight_max_one=%.1f\n", sum/n, max, maxn, maxone; else print "spotlight=0"}' "$work/spotlight_samples.txt"
echo "outputs=$(find "$work/obj" -name '*.o' | wc -l | tr -d ' ') files=$(find "$work/files" -type f | wc -l | tr -d ' ')"
