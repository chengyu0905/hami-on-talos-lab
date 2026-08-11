# Validation procedure

## Learning goals

After completing the core lab, an operator should be able to verify four separate layers:

1. Talos loaded the required NVIDIA modules and runtime extension.
2. Kubernetes can start a Pod through the `nvidia` RuntimeClass.
3. HAMi advertises and schedules fractional GPU resources.
4. A container sees an allocated GPU and the expected HAMi-injected environment.

The optional [KServe and vLLM workload](kserve-vllm.md) adds a fifth layer: an inference service becomes Ready and serves
an OpenAI-compatible request while retaining the expected RuntimeClass, scheduler, and HAMi GPU resource fields.

## Preflight

```bash
kubectl get runtimeclass nvidia
kubectl get nodes -l gpu=on
kubectl -n kube-system get pods -o wide | grep -i hami
kubectl get node -l hami-lab=true \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{.status.allocatable}{"\n\n"}{end}'
```

Expected results:

- `RuntimeClass/nvidia` exists with handler `nvidia`.
- Exactly one node is selected for the sharing proof.
- HAMi scheduler and device-plugin Pods are running.
- The node reports `nvidia.com/gpu` and, depending on the HAMi version/configuration, memory/core extended resources or HAMi device annotations.

## Runtime smoke test

```bash
kubectl apply -f kubernetes/tests/01-runtime-smoke.yaml
kubectl wait --for=condition=Ready pod/nvidia-runtime-smoke --timeout=180s
kubectl logs nvidia-runtime-smoke
```

Expected result: `nvidia-smi` lists a GPU without `RuntimeClassNotFound`, NVML initialization, or device-mount errors.

## Fractional memory test

```bash
kubectl apply -f kubernetes/tests/02-memory-sharing.yaml
kubectl wait --for=condition=Ready pod/hami-share-a pod/hami-share-b --timeout=180s
kubectl get pods -o wide | grep hami-share
kubectl logs hami-share-a
kubectl logs hami-share-b
```

Expected results on the single-GPU lab node:

- Both Pods reach `Running` on the same node.
- Both containers can execute `nvidia-smi`.
- The Pods request separate 3000 MiB HAMi memory allocations and 30% GPU-core allocations.
- Scheduler logs show successful device filtering/scoring/binding rather than `CardInsufficientMemory` or `CardInsufficientCore`.

The exact in-container memory presentation depends on HAMi and driver versions. Record the observed `nvidia-smi`, environment, Pod annotations, and scheduler logs rather than assuming a specific display.

## Evidence capture

```bash
kubectl get pod hami-share-a hami-share-b -o yaml
kubectl -n kube-system logs -l app.kubernetes.io/component=hami-scheduler --tail=200
kubectl -n kube-system logs -l app.kubernetes.io/component=hami-device-plugin --tail=200
```

Before publishing output, redact node names, IP addresses, GPU UUIDs, registry locations, and organization-specific labels.

## Cleanup

```bash
kubectl delete -f kubernetes/tests/02-memory-sharing.yaml
kubectl delete -f kubernetes/tests/01-runtime-smoke.yaml
kubectl label node <GPU_NODE_NAME> hami-lab-
```

Uninstall HAMi only if the cluster was created solely for this lab:

```bash
helm uninstall hami --namespace kube-system
```

The KServe/vLLM workload has separate cleanup steps because deleting a test Pod does not remove an InferenceService or
its controller-managed resources. See [kserve-vllm.md](kserve-vllm.md#cleanup-and-recovery).
