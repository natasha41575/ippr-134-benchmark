#!/bin/bash

POD_NAME="spring-petclinic-rest"
CONTAINER_NAME="petclinic-rest-api"

wait_for_resize_to_finish() {
    local local_expected_cpu=$1 # e.g., "200m"
    
    # Convert K8s CPU units (m) to cgroup v2 quota
    # 1000m (1 core) = 100000 quota | 100m = 10000 quota
    local expected_quota
    if [[ "$local_expected_cpu" == *m ]]; then
        expected_quota=$(( ${local_expected_cpu%m} * 100 ))
    else
        expected_quota=$(( local_expected_cpu * 100000 ))
    fi

    echo "Waiting for container '$CONTAINER_NAME' in pod '$POD_NAME' to enforce CPU quota of '$expected_quota' ($local_expected_cpu)..."
    echo "---------------------------------------------------------"

    while true; do
        # Execute check inside the container
        # We target cpu.max for cgroup v2 (GKE 1.26+) or cpu.cfs_quota_us for v1
        raw_output=$(kubectl exec "$POD_NAME" -c "$CONTAINER_NAME" -- cat /sys/fs/cgroup/cpu.max 2>/dev/null)
        actual_quota=$(echo "$raw_output" | cut -d' ' -f1)

        if [ "$actual_quota" = "$expected_quota" ]; then
            echo "Current Time: $(date)"
            echo "SUCCESS: Kernel cgroup limits updated."
            echo "Pod: $POD_NAME | Container: $CONTAINER_NAME"
            echo "Expected Quota: $expected_quota"
            echo "Actual Quota:   $actual_quota"
            echo "---------------------------------------------------------"
            break
        else
            echo "Current Time: $(date)"
            echo "STATUS: Waiting for Kubelet/CRI to update cgroups..."
            echo "Expected Quota: $expected_quota"
            echo "Actual Quota:   ${actual_quota:-"connecting..."} (Waiting...)"
            echo "---------------------------------------------------------"
        fi
    done
    
    echo "Watch finished for $POD_NAME."
}

upscale_durations=()
downscale_durations=()

# Helper function to calculate percentiles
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

for i in {1..300} 
do
    echo "---------------------------------------------------------"
    echo "Iteration $i/300"

    # --- UPSCALE ---
    echo "increasing CPU 1000m -> 1150m"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"cpu":"1150m"},"limits":{"cpu":"1150m"}}}]}}' --subresource=resize

    echo "waiting for resize to succeed"
    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "1150m"
    end_ns=$(date +%s%N)
    
    duration_ms=$(( (end_ns - start_ns) / 1000000 ))
    upscale_durations+=($duration_ms)
    echo "upscale resize succeeded after $duration_ms ms"

    sleep 0.3

    # --- DOWNSCALE ---
    echo "decreasing CPU 1150m -> 1000m"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"cpu":"1000m"},"limits":{"cpu":"1000m"}}}]}}' --subresource=resize

    echo "waiting for resize to succeed"
    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "1000m"
    end_ns=$(date +%s%N)
    
    duration_ms=$(( (end_ns - start_ns) / 1000000 ))
    downscale_durations+=($duration_ms)
    echo "downscale resize succeeded after $duration_ms ms"

    sleep 0.3
done

# --- FINAL RESULTS ---
echo ""
echo "========================================================="
echo "FINAL BENCHMARK RESULTS (100 Iterations)"
echo "========================================================="
echo "UPSCALE (1000m -> 1150m):"
echo "  p50: $(calculate_percentile 50 "${upscale_durations[@]}") ms"
echo "  p90: $(calculate_percentile 90 "${upscale_durations[@]}") ms"
echo ""
echo "DOWNSCALE (1150m -> 1000m):"
echo "  p50: $(calculate_percentile 50 "${downscale_durations[@]}") ms"
echo "  p90: $(calculate_percentile 90 "${downscale_durations[@]}") ms"
echo "========================================================="
