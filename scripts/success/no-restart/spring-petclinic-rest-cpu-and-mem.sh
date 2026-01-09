#!/bin/bash

POD_NAME="spring-petclinic-rest"
CONTAINER_NAME="petclinic-rest-api"

wait_for_resize_to_finish() {
    local local_expected_cpu=$1
    local local_expected_mem=$2
    
    # --- CPU Quota Calculation ---
    local expected_quota
    if [[ "$local_expected_cpu" == *m ]]; then
        expected_quota=$(( ${local_expected_cpu%m} * 100 ))
    else
        expected_quota=$(( local_expected_cpu * 100000 ))
    fi

    # --- Memory Byte Calculation ---
    local expected_bytes
    if [[ "$local_expected_mem" == "3Gi" ]]; then
        expected_bytes=3221225472
    elif [[ "$local_expected_mem" == "2Gi" ]]; then
        expected_bytes=2147483648
    else
        expected_bytes=$(( ${local_expected_mem%Gi} * 1024 * 1024 * 1024 ))
    fi

    echo "Waiting for CPU: $expected_quota and Mem: $expected_bytes ($local_expected_mem)..."
    
    while true; do
        # Poll both cgroups
        cpu_raw=$(kubectl exec "$POD_NAME" -c "$CONTAINER_NAME" -- cat /sys/fs/cgroup/cpu.max 2>/dev/null)
        actual_quota=$(echo "$cpu_raw" | cut -d' ' -f1)
        
        actual_bytes=$(kubectl exec "$POD_NAME" -c "$CONTAINER_NAME" -- cat /sys/fs/cgroup/memory.max 2>/dev/null)

        if [[ "$actual_quota" == "$expected_quota" && "$actual_bytes" == "$expected_bytes" ]]; then
            echo "SUCCESS: Both CPU and Memory cgroups updated."
            break
        fi
        # Optional: Add a very small sleep here (e.g., sleep 0.1) if you want to reduce CPU churn on your local machine
    done
}

calculate_percentile() {
    local p=$1
    shift
    local sorted=($(printf '%s\n' "$@" | sort -n))
    local count=${#sorted[@]}
    if [ "$count" -eq 0 ]; then echo "0"; return; fi
    local index=$(python3 -c "import math; print(max(0, math.ceil($p / 100 * $count) - 1))")
    echo "${sorted[$index]}"
}

upscale_durations=()
downscale_durations=()

for i in {1..300} 
do
    echo "---------------------------------------------------------"
    echo "Iteration $i/300"

    # --- UPSCALE ---
    echo "increasing CPU 1000m -> 1150m and mem 2Gi -> 3Gi"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"cpu":"1150m","memory":"3Gi"},"limits":{"cpu":"1150m","memory":"3Gi"}}}]}}' --subresource=resize

    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "1150m" "3Gi"
    end_ns=$(date +%s%N)
    
    duration_ms=$(( (end_ns - start_ns) / 1000000 ))
    upscale_durations+=($duration_ms)
    echo "upscale resize succeeded after $duration_ms ms"

    sleep 0.3

    # --- DOWNSCALE ---
    echo "decreasing CPU 1150m -> 1000m and mem 3Gi -> 2Gi"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"cpu":"1000m","memory":"2Gi"},"limits":{"cpu":"1000m","memory":"2Gi"}}}]}}' --subresource=resize

    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "1000m" "2Gi"
    end_ns=$(date +%s%N)
    
    duration_ms=$(( (end_ns - start_ns) / 1000000 ))
    downscale_durations+=($duration_ms)
    echo "downscale resize succeeded after $duration_ms ms"

    sleep 0.3
done

# --- FINAL RESULTS ---
echo ""
echo "========================================================="
echo "FINAL COMBINED BENCHMARK RESULTS (300 Iterations)"
echo "========================================================="
echo "UPSCALE (1000m/2Gi -> 1150m/3Gi):"
echo "  p50: $(calculate_percentile 50 "${upscale_durations[@]}") ms"
echo "  p90: $(calculate_percentile 90 "${upscale_durations[@]}") ms"
echo ""
echo "DOWNSCALE (1150m/3Gi -> 1000m/2Gi):"
echo "  p50: $(calculate_percentile 50 "${downscale_durations[@]}") ms"
echo "  p90: $(calculate_percentile 90 "${downscale_durations[@]}") ms"
echo "========================================================="