#!/bin/bash

# Configuration
ITERATIONS=100
# TIMEFORMAT='3R' returns the real time in seconds with 3 decimal places (milliseconds)
export TIMEFORMAT='%3R'

cpu_up=()
cpu_down=()
mem_up=()
mem_down=()

calculate_percentile() {
    local p=$1
    shift
    local sorted=($(printf '%s\n' "$@" | sort -n))
    local count=${#sorted[@]}
    if [ "$count" -eq 0 ]; then echo "0"; return; fi
    # Calculate index (0-based)
    local index=$(python3 -c "import math; print(max(0, math.ceil($p / 100 * $count) - 1))")
    echo "${sorted[$index]}"
}

echo "Starting Manual Cgroup Benchmark using 'time' ($ITERATIONS iterations)..."
echo "Path: $(pwd)"
echo "---------------------------------------------------------"

for i in {1..100}; do
    # --- CPU BENCHMARK ---
    # Upscale 1150m
    # We capture stderr (where time output goes) into a variable
    dur=$( { time echo "115000 100000" > cpu.max; } 2>&1 )
    cpu_up+=( $(python3 -c "print(int(float('$dur') * 1000))") )

    sleep 0.1

    # Downscale 1000m
    dur=$( { time echo "100000 100000" > cpu.max; } 2>&1 )
    cpu_down+=( $(python3 -c "print(int(float('$dur') * 1000))") )

    sleep 0.1

    # --- MEMORY BENCHMARK ---
    # Upscale 3Gi
    dur=$( { time echo "3221225472" > memory.max; } 2>&1 )
    mem_up+=( $(python3 -c "print(int(float('$dur') * 1000))") )

    sleep 0.1

    # Downscale 2Gi
    dur=$( { time echo "2147483648" > memory.max; } 2>&1 )
    mem_down+=( $(python3 -c "print(int(float('$dur') * 1000))") )

    sleep 0.1
done

echo ""
echo "========================================================="
echo "KERNEL-ONLY LATENCY RESULTS (Microseconds - μs)"
echo "========================================================="
echo "RESOURCE   | TYPE      | p50 (μs) | p90 (μs)"
echo "---------------------------------------------------------"
echo "CPU        | Upscale   | $(calculate_percentile 50 "${cpu_up[@]}") | $(calculate_percentile 90 "${cpu_up[@]}")"
echo "CPU        | Downscale | $(calculate_percentile 50 "${cpu_down[@]}") | $(calculate_percentile 90 "${cpu_down[@]}")"
echo "Memory     | Upscale   | $(calculate_percentile 50 "${mem_up[@]}") | $(calculate_percentile 90 "${mem_up[@]}")"
echo "Memory     | Downscale | $(calculate_percentile 50 "${mem_down[@]}") | $(calculate_percentile 90 "${mem_down[@]}")"
echo "========================================================="