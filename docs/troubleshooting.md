# Troubleshooting HAMi on Talos

Start with the layer where the failure first appears. A Pending Pod is usually a scheduling/allocation problem; a Pod that starts and then crashes is usually a runtime, library-injection, image, or application problem.

## First-response commands

```bash
kubectl describe pod <POD_NAME>
kubectl get events --sort-by=.lastTimestamp
kubectl -n kube-system get pods -o wide | grep -i hami
kubectl -n kube-system logs -l app.kubernetes.io/component=hami-scheduler --tail=300
kubectl -n kube-system logs -l app.kubernetes.io/component=hami-device-plugin --tail=300
kubectl get node <GPU_NODE_NAME> -o yaml
```

## Pod stays Pending with `CardInsufficientMemory`

Meaning: HAMi evaluated a device but its remaining tracked memory could not satisfy the Pod's `nvidia.com/gpumem` request.

Check:

1. Confirm the request value and unit in the Pod manifest.
2. Inspect all running GPU workloads on the node, not only the failing namespace.
3. Read the scheduler's v4 node summary and v5 per-device messages when available.
4. Check whether another request, such as GPU cores, exclusivity, type, or NUMA policy, also rejects the device.

Recovery options:

- reduce the request only if the workload has been measured at the lower limit;
- stop or reschedule another GPU workload;
- select a node/device with sufficient remaining capacity;
- correct an accidental full-card or exclusive request.

Do not treat lowering the memory request as a documentation-only fix. Re-run the workload and verify that allocation and runtime behavior are still correct.

## Scheduler logs `NodeUnfitPod`

`NodeUnfitPod` is a node-level summary, not the root cause. Its reason field can aggregate `CardInsufficientMemory`, `CardInsufficientCore`, `NumaNotFit`, `ExclusiveDeviceAllocateConflict`, or other per-device rejection reasons.

Increase scheduler verbosity in a controlled lab and inspect the per-device log lines. Fix the underlying reason rather than searching for a Kubernetes condition named `NodeUnfitPod`.

Reference: [HAMi scheduler event log](https://project-hami.io/docs/next/developers/scheduler-event-log).

## RuntimeClass or NVIDIA runtime failure

Symptoms include `RuntimeClassNotFound`, failure to create the Pod sandbox, NVML initialization errors, or a container with no GPU devices.

Check:

```bash
kubectl get runtimeclass nvidia -o yaml
kubectl describe pod <POD_NAME>
talosctl get extensions --nodes <GPU_NODE_IP>
talosctl read /proc/modules --nodes <GPU_NODE_IP> | grep nvidia
```

Confirm that the NVIDIA system extensions match the Talos release and that the machine was rebooted after the installer/extension change. A Kubernetes RuntimeClass object alone does not create the containerd runtime handler.

## HAMi library injection or path mismatch

The source Talos lab used `/var/local/vgpu` instead of a default path under `/usr/local`. Symptoms of a mismatch include missing `libvgpu.so`, an invalid preload path, a container that starts without the expected HAMi environment, or device-plugin init errors.

Check:

1. `devicePlugin.libPath` and `devicePlugin.monitor.ctrPath` in the Helm values.
2. Device-plugin volume mounts and init-container output.
3. The injected preload path and environment inside a test container.
4. Whether the selected host directory is writable on the exact Talos release.

Keep the Helm values, host mount, generated preload file, and injected container path consistent. Do not edit the generated DaemonSet manually as a long-term fix; express the required override through supported chart values or an explicit, reviewed patch.

## GPU node is invisible to HAMi

Check:

- the node has the expected `gpu=on` label;
- NVIDIA kernel modules are loaded;
- the `nvidia` RuntimeClass smoke test works before testing HAMi sharing;
- only the intended device plugin owns `nvidia.com/gpu`;
- the HAMi device-plugin Pod is scheduled to the GPU node and is Ready;
- node allocatable resources and HAMi device annotations are present.

This order separates Talos/NVIDIA runtime problems from HAMi scheduling problems and avoids changing multiple layers at once.

## KServe workload does not become Ready

Separate controller, scheduling, model-download, and runtime failures:

```bash
kubectl -n hami-vllm-lab describe inferenceservice gemma-4-12b-qat
kubectl -n hami-vllm-lab get pods
kubectl -n hami-vllm-lab get events --sort-by=.lastTimestamp
kubectl -n kserve logs -l control-plane=kserve-controller-manager --tail=200
```

- No generated Pod usually points to KServe admission, reconciliation, or Standard-mode configuration.
- A Pending Pod with `CardInsufficientMemory` means the requested 14,000 MiB is unavailable to HAMi on an eligible node.
- `RuntimeClassNotFound` or sandbox creation errors point back to the NVIDIA runtime layer.
- `ImagePullBackOff` requires checking the image reference and registry access.
- Init or startup failures commonly indicate insufficient ephemeral storage, model access, driver/CUDA incompatibility, or
  unsupported vLLM model arguments.
- A healthy Pod with an unready InferenceService can indicate probe, Service, or Gateway configuration issues.

For an `LLMInferenceService`, also verify that its controller, Gateway API dependencies, and installed CRD version match
the manifest. A `v1alpha1` source manifest may need migration before it can be used with a `v1alpha2` controller.
For the composed variant, confirm that all three `LLMInferenceServiceConfig` objects exist in `hami-vllm-lab`. A missing
or misspelled `baseRefs` target prevents configuration composition before normal workload troubleshooting applies.

Do not solve a model out-of-memory failure by lowering `nvidia.com/gpumem` without also measuring the model's startup and
inference memory requirements. The HAMi allocation and vLLM's `--gpu-memory-utilization` setting constrain different
layers and should be tested together.
