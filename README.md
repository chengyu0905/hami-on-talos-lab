# HAMi on Talos: GPU Sharing and Inference Validation

This repository is a sanitized operator lab derived from hands-on work with Talos Linux, NVIDIA GPUs, HAMi, Kubernetes, KServe, and vLLM. It focuses on the boundary that usually causes the most trouble on an immutable operating system: getting the NVIDIA runtime, HAMi device components, host library paths, scheduling, and workload resource requests to agree.

The repository intentionally contains no kubeconfig, Talos client configuration, machine secrets, certificates, tokens, private endpoints, node identities, or application data.

## What the lab demonstrates

- Load the NVIDIA kernel modules through a Talos machine-config patch.
- Use an explicit `nvidia` Kubernetes `RuntimeClass`.
- Install HAMi with a Talos-compatible writable host path under `/var/local/vgpu`.
- Request fractional NVIDIA GPU memory with `nvidia.com/gpumem`.
- Verify scheduling, allocation, runtime visibility, and cleanup.
- Run vLLM through a KServe `InferenceService` or `LLMInferenceService` with a HAMi GPU-memory request.
- Diagnose `CardInsufficientMemory`, `NodeUnfitPod`, RuntimeClass failures, and HAMi library-injection problems.

## Repository layout

```text
.
├── talos/
│   └── gpu.patch.yaml
├── kubernetes/
│   ├── nvidia/runtimeclass.yaml
│   ├── hami/values.yaml
│   ├── tests/
│   │   ├── 01-runtime-smoke.yaml
│   │   └── 02-memory-sharing.yaml
│   └── workloads/kserve-vllm/
│       ├── namespace.yaml
│       ├── inferenceservice.yaml
│       ├── llminferenceservice.yaml
│       ├── llmisvc-config/
│       │   ├── model-config.yaml
│       │   ├── workload-config.yaml
│       │   ├── router-config.yaml
│       │   └── llminferenceservice.yaml
│       └── prompt.json
├── docs/
│   ├── environment.md
│   ├── kserve-vllm.md
│   ├── validation.md
│   └── troubleshooting.md
└── scripts/
    ├── scan-public.sh
    ├── verify.sh
    └── verify-kserve-vllm.sh
```

## Prerequisites

- A Talos Linux node with a supported NVIDIA GPU.
- A Talos installer image containing the NVIDIA kernel and container-toolkit extensions that match the Talos release.
- `talosctl`, `kubectl`, and Helm access from an administrator workstation.
- A dedicated lab GPU node. The examples select a node labeled `gpu=on` and `hami-lab=true`.

Talos binds NVIDIA driver extensions to the Talos release. Follow the [official Talos NVIDIA GPU guide](https://docs.siderolabs.com/talos/v1.13/configure-your-talos-cluster/hardware-and-drivers/nvidia-gpu-proprietary) when building or upgrading the installer image.

## Workflow

### 1. Prepare the GPU node

Build and install the correct Talos image with NVIDIA extensions, then apply the kernel-module patch to the GPU node:

```bash
talosctl patch machineconfig --nodes <GPU_NODE_IP> --patch @talos/gpu.patch.yaml
```

After the required reboot, label one lab node:

```bash
kubectl label node <GPU_NODE_NAME> gpu=on hami-lab=true
```

### 2. Create the NVIDIA RuntimeClass

```bash
kubectl apply -f kubernetes/nvidia/runtimeclass.yaml
```

### 3. Install HAMi

```bash
helm repo add hami-charts https://project-hami.github.io/HAMi/
helm repo update
helm upgrade --install hami hami-charts/hami \
  --namespace kube-system \
  --create-namespace \
  --values kubernetes/hami/values.yaml
```

The minimal override keeps the runtime class explicit and moves HAMi's writable library/container state to `/var/local/vgpu`. Confirm this path choice against the HAMi chart and Talos versions you are validating.

### 4. Validate the runtime and GPU sharing

```bash
kubectl apply -f kubernetes/tests/01-runtime-smoke.yaml
kubectl logs -f nvidia-runtime-smoke

kubectl apply -f kubernetes/tests/02-memory-sharing.yaml
kubectl wait --for=condition=Ready pod/hami-share-a pod/hami-share-b --timeout=180s
kubectl logs hami-share-a
kubectl logs hami-share-b

bash scripts/verify.sh
```

See [docs/validation.md](docs/validation.md) for expected results and [docs/troubleshooting.md](docs/troubleshooting.md) for failure paths.

### 5. Validate a KServe and vLLM inference workload

After the lower-level tests pass, use the optional inference workload to validate the complete application path:

```bash
kubectl apply -f kubernetes/workloads/kserve-vllm/namespace.yaml
kubectl apply -f kubernetes/workloads/kserve-vllm/inferenceservice.yaml
bash scripts/verify-kserve-vllm.sh
```

This workload needs KServe, model-download access, at least 14,000 MiB of available GPU memory, and considerably more
time and disk space than the smoke tests. Two `v1alpha2` `LLMInferenceService` alternatives are included for clusters
with the additional LLMIsvc dependencies: an inline manifest and a composable `LLMInferenceServiceConfig` example.
Follow [docs/kserve-vllm.md](docs/kserve-vllm.md) and deploy only one variant.

## Scope and limitations

- The public smoke-test manifests are hardware-neutral and omit the original cluster topology.
- The KServe/vLLM example is intentionally separate from the hardware-neutral smoke tests and has explicit capacity
  requirements.
- The fractional-sharing proof assumes the two test Pods are placed on a single-GPU lab node. On a multi-GPU node, HAMi may place the Pods on different physical devices according to policy.
- `/var/local/vgpu` is an environment-specific Talos adaptation, not a claim that this is HAMi's universal default.
- This repository demonstrates an operator workflow; it is not an upstream support statement from Talos, NVIDIA, HAMi, or KServe.

## References

- [HAMi project](https://github.com/Project-HAMi/HAMi)
- [HAMi scheduler event log](https://project-hami.io/docs/next/developers/scheduler-event-log)
- [HAMi GPU isolation lab](https://project-hami.io/tutorials/labs/hami-isolation-k3s)
- [Talos Linux NVIDIA GPU guide](https://docs.siderolabs.com/talos/v1.13/configure-your-talos-cluster/hardware-and-drivers/nvidia-gpu-proprietary)
- [KServe: deploy your first model](https://kserve.github.io/website/docs/getting-started/deploy-your-first)
- [vLLM Docker deployment](https://docs.vllm.ai/en/stable/deployment/docker/)
