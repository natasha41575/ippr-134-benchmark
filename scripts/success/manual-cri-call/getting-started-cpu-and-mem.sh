#!/bin/bash

# Configuration
ITERATIONS=200
CONTAINER_ID="e4cc307ada343e0f0a85580b61de04920e51b4ab2768037f7ffcb2fc8cdaf738"
export TIMEFORMAT='%3R'

# Bucket arrays
upscale_results=()
downscale_results=()

calculate_percentile() {
    local p=$1
    shift
    local sorted=($(printf '%s\n' "$@" | sort -n))
    local count=${#sorted[@]}
    if [ "$count" -eq 0 ]; then echo "0.000"; return; fi
    local index=$(python3 -c "import math; print(max(0, math.ceil($p / 100 * $count) - 1))")
    echo "${sorted[$index]}"
}

echo "Starting Separate CRI Benchmark ($ITERATIONS iterations)..."
echo "Target: containerd | Container: $CONTAINER_ID"
echo "Sleep: 0.1s"
echo "-----------------------------------------------------------------------"
echo "ITERATION | TYPE      | RESULT (ms)"
echo "-----------------------------------------------------------------------"

for i in $(seq 1 $ITERATIONS); do
    if (( i % 2 == 0 )); then
        type="UPSCALE"
        quota=115000
        mem="3221225472"
    else
        type="DOWNSCALE"
        quota=100000
        mem="2147483648"
    fi

    # Execute and time the CRI update
    dur_raw=$( { time sudo crictl update --cpu-quota $quota --memory $mem $CONTAINER_ID > /dev/null; } 2>&1 )
    
    # Convert to ms
    ms=$(python3 -c "print(f'{float(\"$dur_raw\") * 1000:.3f}')")

    if [ "$type" == "UPSCALE" ]; then
        upscale_results+=( $ms )
    else
        downscale_results+=( $ms )
    fi

    printf "Iteration %3d: %-9s | %10s ms\n" "$i" "$type" "$ms"
    
    sleep 0.1
done

echo "-----------------------------------------------------------------------"
echo "FINAL CRI LATENCY SUMMARY"
echo "-----------------------------------------------------------------------"
echo "OPERATION | METRIC | LATENCY (ms)"
echo "-----------------------------------------------------------------------"
echo "UPSCALE   | p50    | $(calculate_percentile 50 "${upscale_results[@]}") ms"
echo "UPSCALE   | p90    | $(calculate_percentile 90 "${upscale_results[@]}") ms"
echo "-----------------------------------------------------------------------"
echo "DOWNSCALE | p50    | $(calculate_percentile 50 "${downscale_results[@]}") ms"
echo "DOWNSCALE | p90    | $(calculate_percentile 90 "${downscale_results[@]}") ms"
echo "======================================================================="