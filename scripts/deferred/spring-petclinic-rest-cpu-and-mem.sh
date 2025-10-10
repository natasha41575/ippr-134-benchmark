#!/bin/bash

POD_NAME="spring-petclinic-rest"
CONTAINER_NAME="petclinic-rest-api"

wait_for_resize_to_finish() {
    local local_expected_mem=$1 # First argument is expected memory
    local local_expected_cpu=$2 # Second argument is expected CPU
    echo "Waiting for container '$CONTAINER_NAME' in pod '$POD_NAME' to have mem request of '$local_expected_mem' and cpu request of '$local_expected_cpu'..."
     
    while true; do
        actual_mem=$(kubectl get pod "$POD_NAME" --output=json | jq -r "if .kind == \"Pod\" then . else .object end | .status.containerStatuses[]? | select(.name == \"$CONTAINER_NAME\") | .resources.requests.memory? // \"query_failed\"")
        actual_cpu=$(kubectl get pod "$POD_NAME" --output=json | jq -r "if .kind == \"Pod\" then . else .object end | .status.containerStatuses[]? | select(.name == \"$CONTAINER_NAME\") | .resources.requests.cpu? // \"query_failed\"")
        if [ "$actual_mem" = "$local_expected_mem" ] && [ "$actual_cpu" = "$local_expected_cpu" ]; then
            echo "Watching pod '$POD_NAME' for container '$CONTAINER_NAME' to have mem request of '$local_expected_mem' and cpu request of '$local_expected_cpu'."
            echo "---------------------------------------------------------"
            echo "Current Time: $(date)"
            echo "SUCCESS: Container resources are updated."
            echo "Pod: $POD_NAME"
            echo "Container: $CONTAINER_NAME"
            echo "Expected mem: $local_expected_mem"
            echo "Actual mem:   $actual_mem"
            echo "Expected CPU: $local_expected_cpu"
            echo "Actual CPU:   $actual_cpu"
            echo "---------------------------------------------------------"
            break # Exit the 'while read' loop
        else
            echo "Watching pod '$POD_NAME' for container '$CONTAINER_NAME' to have mem request of '$local_expected_mem'."
            echo "Press [Ctrl+C] to stop..."
            echo "---------------------------------------------------------"
            echo "Current Time: $(date)"
            echo "STATUS: Waiting for resource update..."
            echo "Pod: $POD_NAME"
            echo "Container: $CONTAINER_NAME"
            echo "Expected mem: $local_expected_mem"
            echo "Actual mem:   $actual_mem (Waiting...)"
            echo "Expected CPU: $local_expected_cpu"
            echo "Actual CPU:   $actual_cpu (Waiting...)"
        fi
    done
    
    echo "Watch finished for $POD_NAME."
}

wait_for_resize_to_be_deferred() {
    local local_expected_cpu=$1
    echo "Waiting for container '$CONTAINER_NAME' in pod '$POD_NAME' to have CPU request of '$expected_cpu'..."
     
    while true; do
        pod_status=$(kubectl get pod "$POD_NAME" --output=json)
        if echo "$pod_status" | grep -q "Deferred"; then
            echo "Watching pod '$POD_NAME' for container '$CONTAINER_NAME' to have resizeStatus of 'Deferred'."
            echo "---------------------------------------------------------"
            echo "Current Time: $(date)"
            echo "SUCCESS: Status is deferred."
            echo "Pod: $POD_NAME"
            echo "Pod status: $pod_status"
            break 
        else
            echo "Watching pod '$POD_NAME' for container '$CONTAINER_NAME' to have resizeStatus of 'Deferred'."
            echo "---------------------------------------------------------"
            echo "Current Time: $(date)"
            echo "Waiting for resize status to be deferred..."
            echo "Pod: $POD_NAME"
            echo "Pod status: $pod_status"
        fi
    done
    
    echo "Watch finished for $POD_NAME."
}

for i in {1..3} 
do

    kubectl apply -f manifests/ballast-pods.yaml
    kubectl apply -f manifests/spring-petclinic-rest.yaml
    sleep 2

    echo "increasing mem 2Gi -> 5Gi and cpu 1000m -> 2"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"memory":"5Gi", "cpu":"2"},"limits":{"memory":"5Gi", "cpu":"2"}}}]}}' --subresource=resize

    echo "waiting for resize to be deferred"
    start_ns=$(date +%s%N)
    wait_for_resize_to_be_deferred
    end_ns=$(date +%s%N)
    duration_ns=$((end_ns - start_ns))
    duration_ms=$((duration_ns / 1000000))
    echo "[time to deferred] after $duration_ms ms"

    echo "deleting pod to make room for resize"
    kubectl delete -f manifests/ballast-pods.yaml

    echo "waiting for resize to succeed"
    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "5Gi" "2"
    end_ns=$(date +%s%N)
    duration_ns=$((end_ns - start_ns))
    duration_ms=$((duration_ns / 1000000))
    echo "[deletion] upscale resize succeeded after $duration_ms ms"


    kubectl delete -f manifests/spring-petclinic-rest.yaml
    sleep 2

    kubectl apply -f manifests/ballast-pods.yaml
    kubectl apply -f manifests/spring-petclinic-rest.yaml
    sleep 2

    echo "increasing mem 2Gi -> 5Gi and cpu 1000m -> 2"
    kubectl patch pod "$POD_NAME" \
    -p '{"spec":{"containers":[{"name":"'"$CONTAINER_NAME"'","resources":{"requests":{"memory":"5Gi", "cpu":"2"},"limits":{"memory":"5Gi", "cpu":"2"}}}]}}' --subresource=resize

    echo "waiting for resize to be deferred"
    start_ns=$(date +%s%N)
    wait_for_resize_to_be_deferred
    end_ns=$(date +%s%N)
    duration_ns=$((end_ns - start_ns))
    duration_ms=$((duration_ns / 1000000))
    echo "[time to deferred] after $duration_ms ms"

    echo "downsizing other pod(s) to make room for resize"
    kubectl patch pod nginx-1 -p '{"spec":{"containers":[{"name":"nginx","resources":{"requests":{"cpu":"10m", "memory":"10Mi"},"limits":{"cpu":"10m", "memory":"10Mi"}}}]}}' --subresource=resize &
    kubectl patch pod nginx-2 -p '{"spec":{"containers":[{"name":"nginx","resources":{"requests":{"cpu":"10m", "memory":"10Mi"},"limits":{"cpu":"10m", "memory":"10Mi"}}}]}}' --subresource=resize &
    kubectl patch pod nginx-3 -p '{"spec":{"containers":[{"name":"nginx","resources":{"requests":{"cpu":"10m", "memory":"10Mi"},"limits":{"cpu":"10m", "memory":"10Mi"}}}]}}' --subresource=resize &

    echo "waiting for resize to succeed"
    start_ns=$(date +%s%N)
    wait_for_resize_to_finish "5Gi" "2"
    end_ns=$(date +%s%N)
    duration_ns=$((end_ns - start_ns))
    duration_ms=$((duration_ns / 1000000))
    echo "[downscale] upscale resize succeeded after $duration_ms ms"

    kubectl delete -f manifests/spring-petclinic-rest.yaml
    kubectl delete -f manifests/ballast-pods.yaml
    sleep 2
done
