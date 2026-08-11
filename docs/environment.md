# Validation environment

The source lab was operated as a real Kubernetes GPU environment. The public repository records only the assumptions needed to reproduce the workflow.

| Component | Recorded value or assumption |
|---|---|
| Talos Linux | v1.13.6 in the most recent source configuration |
| GPU runtime | NVIDIA kernel modules plus NVIDIA container-toolkit system extension |
| Kubernetes RuntimeClass | `nvidia` |
| HAMi | v2.9.0 image tag in the recorded Helm values |
| HAMi scheduler | `hami-scheduler` |
| HAMi NVIDIA resources | `nvidia.com/gpu`, `nvidia.com/gpumem`, `nvidia.com/gpucores` |
| HAMi host path used in this lab | `/var/local/vgpu` |
| CUDA validation image | `nvcr.io/nvidia/cuda:12.8.0-base-ubuntu22.04` |
| Higher-level workloads exercised in the source lab | KServe Standard-mode InferenceService and LLMInferenceService with vLLM |
| HAMi allocation used by the public inference example | 1 vGPU with 14,000 MiB `nvidia.com/gpumem` |

## Assumptions

- The Talos installer image already contains NVIDIA extensions compatible with its exact Talos release.
- The GPU node has both `gpu=on` and `hami-lab=true` labels.
- The `nvidia` RuntimeClass handler exists in containerd through the Talos NVIDIA container-toolkit extension.
- HAMi is the device-management layer used for the lab. Do not run a competing NVIDIA device plugin for the same resource unless the integration is explicitly supported and configured.
- Test resource values are in the units expected by the HAMi NVIDIA device implementation; `nvidia.com/gpumem` is requested in MiB-style integer values in these examples.
- KServe/vLLM image, model, CUDA, driver, and CRD compatibility must be revalidated as one version set. The public
  workload retains the source image reference but does not claim that a floating `latest` tag is production-safe.

## Sanitization

The public files omit node names, IP addresses, DNS names, disk serials, installer schematic IDs, GPU UUIDs, credentials,
source application namespaces, generated KServe resources, and workload data. Reproduction output should be captured
with those identifiers redacted before publication.
