#!/usr/bin/env bash
set -euo pipefail

namespace="${1:-hami-vllm-lab}"
service_name="${2:-gemma-4-12b-qat}"

assert_equal() {
  local description="$1"
  local expected="$2"
  local actual="$3"

  if [[ "$actual" != "$expected" ]]; then
    echo "FAIL: ${description}: expected '${expected}', got '${actual:-<empty>}'" >&2
    exit 1
  fi

  echo "PASS: ${description}: ${actual}"
}

echo "== KServe InferenceService =="
kubectl -n "$namespace" get inferenceservice "$service_name"
service_ready="$(
  kubectl -n "$namespace" get inferenceservice "$service_name" \
    -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'
)"
assert_equal "InferenceService Ready condition" "True" "$service_ready"

pod_name="$(
  kubectl -n "$namespace" get pods \
    -l "serving.kserve.io/inferenceservice=${service_name}" \
    --field-selector status.phase=Running \
    -o jsonpath='{.items[0].metadata.name}'
)"

if [[ -z "$pod_name" ]]; then
  echo "No predictor Pod found for ${service_name}." >&2
  exit 1
fi

echo "== Predictor Pod =="
kubectl -n "$namespace" get pod "$pod_name"
pod_ready="$(
  kubectl -n "$namespace" get pod "$pod_name" \
    -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'
)"
assert_equal "predictor Pod Ready condition" "True" "$pod_ready"

echo "== Runtime and scheduler =="
runtime_class="$(kubectl -n "$namespace" get pod "$pod_name" -o jsonpath='{.spec.runtimeClassName}')"
scheduler_name="$(kubectl -n "$namespace" get pod "$pod_name" -o jsonpath='{.spec.schedulerName}')"
assert_equal "RuntimeClass" "nvidia" "$runtime_class"
assert_equal "scheduler" "hami-scheduler" "$scheduler_name"

echo "== vLLM GPU resources =="
kubectl -n "$namespace" get pod "$pod_name" \
  -o jsonpath='{range .spec.containers[?(@.name=="kserve-container")]}requests={.resources.requests}{"\n"}limits={.resources.limits}{"\n"}{end}'
gpu_limit="$(
  kubectl -n "$namespace" get pod "$pod_name" \
    -o jsonpath='{.spec.containers[?(@.name=="kserve-container")].resources.limits.nvidia\.com/gpu}'
)"
gpumem_limit="$(
  kubectl -n "$namespace" get pod "$pod_name" \
    -o jsonpath='{.spec.containers[?(@.name=="kserve-container")].resources.limits.nvidia\.com/gpumem}'
)"
assert_equal "HAMi vGPU limit" "1" "$gpu_limit"
assert_equal "HAMi GPU-memory limit in MiB" "14000" "$gpumem_limit"

echo "== Recent workload events =="
kubectl -n "$namespace" get events \
  --field-selector "involvedObject.name=${pod_name}" \
  --sort-by=.lastTimestamp

echo "== Recent vLLM logs =="
kubectl -n "$namespace" logs "$pod_name" -c kserve-container --tail=80
