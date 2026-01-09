POD_NAME="spring-petclinic-rest"
CONTAINER_NAME="petclinic-rest-api"

wait_for_resize_to_finish() {
    # Ensure these are set in your environment or defined here

    
    local local_expected_mem=$1 # Pass "3Gi" or "2Gi"
    
    # Logic to convert Gi to Bytes for cgroup comparison
    local expected_bytes
    if [[ "$local_expected_mem" == "3Gi" ]]; then
        expected_bytes=3221225472
    elif [[ "$local_expected_mem" == "2Gi" ]]; then
        expected_bytes=2147483648
    else
        # Generic conversion for other Gi values
        expected_bytes=$(( ${local_expected_mem%Gi} * 1024 * 1024 * 1024 ))
    fi

    echo "Targeting Memory Limit: $expected_bytes bytes ($local_expected_mem)"
    echo "---------------------------------------------------------"

    while true; do
        # In cgroup v2, memory.max holds the limit in bytes
        actual_bytes=$(kubectl exec "$POD_NAME" -c "$CONTAINER_NAME" -- cat /sys/fs/cgroup/memory.max 2>/dev/null)

        if [[ -z "$actual_bytes" ]]; then
            echo "$(date +%T) - [RETRY] exec returned no data (Checking connection...)"
        elif [[ "$actual_bytes" == "$expected_bytes" ]]; then
            echo "$(date +%T) - [SUCCESS] cgroup memory matches expected: $actual_bytes"
            break
        else
            echo "$(date +%T) - [PENDING] Actual: $actual_bytes | Expected: $expected_bytes"
        fi
        
    done
}

# Example of the loop logic you likely have in your script:
# while true; do
#   kubectl patch pod $POD_NAME --patch '{"spec":{"containers":[{"name":"getting-started","resources":{"limits":{"memory":"3Gi"}}}]}}'
#   wait_for_resize_to_finish_cgroup "3Gi"
#   kubectl patch pod $POD_NAME --patch '{"spec":{"containers":[{"name":"getting-started","resources":{"limits":{"memory":"2Gi"}}}]}}'
#   wait_for_resize_to_finish_cgroup "2Gi"
# done

upscale_mem_durations=()
downscale_mem_durations=()

calculate_percentile() {
    local p=$1
    shift
    local sorted=($(printf '%s\n' "$@" | sort -n))
    local count=${#sorted[@]}
    if [ "$count" -eq 0 ]; then echo "0"; return; fi
    local index=$(python3 -c "import math; print(max(0, math.ceil($p / 100 * $count) - 1))")
    echo "${sorted[$index]}"
}

for i in {1..300} 
do
    echo "---------------------------------------------------------"
    echo "Iteration $i/300"

    # --- UPSCALE ---
    echo "increasing mem 2Gi -> 3Gi"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"memory":"3Gi"},"limits":{"memory":"3Gi"}}}]}}' --subresource=resize

    echo "waiting for resize to succeed"
    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "3Gi"
    end_ns=$(date +%s%N)
    
    duration_ms=$(( (end_ns - start_ns) / 1000000 ))
    upscale_mem_durations+=($duration_ms)
    echo "upscale resize succeeded after $duration_ms ms"

    sleep 0.3

    # --- DOWNSCALE ---
    echo "decreasing mem 3Gi -> 2Gi"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"memory":"2Gi"},"limits":{"memory":"2Gi"}}}]}}' --subresource=resize

    echo "waiting for resize to succeed"
    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "2Gi"
    end_ns=$(date +%s%N)
    
    duration_ms=$(( (end_ns - start_ns) / 1000000 ))
    downscale_mem_durations+=($duration_ms)
    echo "downscale resize succeeded after $duration_ms ms"

    sleep 0.3
done

# --- FINAL RESULTS ---
echo ""
echo "========================================================="
echo "MEMORY RESIZE BENCHMARK RESULTS (9 Iterations)"
echo "========================================================="
echo "UPSCALE (2Gi -> 3Gi):"
echo "  p50: $(calculate_percentile 50 "${upscale_mem_durations[@]}") ms"
echo "  p90: $(calculate_percentile 90 "${upscale_mem_durations[@]}") ms"
echo ""
echo "DOWNSCALE (3Gi -> 2Gi):"
echo "  p50: $(calculate_percentile 50 "${downscale_mem_durations[@]}") ms"
echo "  p90: $(calculate_percentile 90 "${downscale_mem_durations[@]}") ms"
echo "========================================================="