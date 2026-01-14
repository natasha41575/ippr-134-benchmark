#!/bin/bash

# Configuration
ITERATIONS=200
export TIMEFORMAT='%3R'

POD_NAME="getting-started"
CONTAINER_NAME="getting-started"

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

echo "Starting API Server Response time benchmark ($ITERATIONS iterations)..."
echo "-----------------------------------------------------------------------"
echo "ITERATION | TYPE      | RESULT (ms)"
echo "-----------------------------------------------------------------------"

for i in $(seq 1 $ITERATIONS); do
    if (( i % 2 == 0 )); then
        type="UPSCALE"
        cpu="1150m"
        mem="3Gi"
    else
        type="DOWNSCALE"
        cpu="1000m"
        mem="2Gi"
    fi

    # Execute and time the CRI update
    dur_raw=$( { time kubectl patch pod "$POD_NAME" \
    -p "{\"spec\":{\"containers\":[{\"name\":\"$CONTAINER_NAME\",\"resources\":{\"requests\":{\"cpu\":\"$cpu\",\"memory\":\"$mem\"},\"limits\":{\"cpu\":\"$cpu\",\"memory\":\"$mem\"}}}]}}" \
    --subresource=resize > /dev/null; } 2>&1 )
    
    # Convert to ms
    ms=$(python3 -c "print(f'{float(\"$dur_raw\") * 1000:.3f}')")

    if [ "$type" == "UPSCALE" ]; then
        upscale_results+=( $ms )
    else
        downscale_results+=( $ms )
    fi

    printf "Iteration %3d: %-9s | %10s ms\n" "$i" "$type" "$ms"
    
    sleep 3
done

echo "-----------------------------------------------------------------------"
echo "FINAL API SERVER LATENCY SUMMARY"
echo "-----------------------------------------------------------------------"
echo "OPERATION | METRIC | LATENCY (ms)"
echo "-----------------------------------------------------------------------"
echo "UPSCALE   | p50    | $(calculate_percentile 50 "${upscale_results[@]}") ms"
echo "UPSCALE   | p90    | $(calculate_percentile 90 "${upscale_results[@]}") ms"
echo "-----------------------------------------------------------------------"
echo "DOWNSCALE | p50    | $(calculate_percentile 50 "${downscale_results[@]}") ms"
echo "DOWNSCALE | p90    | $(calculate_percentile 90 "${downscale_results[@]}") ms"
echo "======================================================================="