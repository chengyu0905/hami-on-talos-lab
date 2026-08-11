# KServe and vLLM workload validation

These optional workload variants extend the CUDA smoke tests into a real inference path:

```text
KServe InferenceService or LLMInferenceService
        -> Kubernetes Pod scheduled by hami-scheduler
        -> NVIDIA RuntimeClass
        -> HAMi GPU-memory allocation
        -> vLLM OpenAI-compatible endpoint
```

The manifests are sanitized, storage-neutral derivatives of configurations used in a Talos GPU environment. They keep
the KServe, vLLM, RuntimeClass, node-selection, and HAMi resource pattern while omitting cluster exports, routing domains,
private storage settings, credentials, and observed status. Treat it as a validation workload, not a production
deployment template.

## Prerequisites

- Complete the runtime and fractional-memory checks in [validation.md](validation.md) first.
- For the Standard variant, install the KServe `InferenceService` CRD and controller with Standard deployment support.
- For the advanced variant, install the `LLMInferenceService` controller, `v1alpha2` CRD, and its Gateway dependencies.
- Make at least 14,000 MiB of allocatable GPU memory available to HAMi on the selected node.
- Provide at least 16 GiB of container memory and 40 GiB of node ephemeral storage for this example.
- Ensure the node has the `gpu=on` and `hami-lab=true` labels.
- Accept the model license and create a Hugging Face token if the model download requires one.

The source configuration used `vllm/vllm-openai:latest`. The public manifest preserves that fact but marks the image for
replacement with a tested tag or digest. Image, CUDA, NVIDIA driver, KServe, and model compatibility must be validated
together before production use.

## Choose one KServe API

| Variant | Manifest | Use it when |
|---|---|---|
| Standard | `inferenceservice.yaml` | You want the smaller dependency surface and the repository verification script. |
| Advanced, inline | `llminferenceservice.yaml` | You want one self-contained `LLMInferenceService` resource. |
| Advanced, composed | `llmisvc-config/` | You want separate model, workload, and router configurations composed with `baseRefs`. |

All variants request the same model and HAMi GPU-memory allocation. Do not deploy them together unless the selected
node has enough capacity for independent 14,000 MiB allocations. The Standard variant is the primary documented path;
the two LLMIsvc variants preserve both the inline and reusable-configuration forms for comparison.

## Create the optional model-access Secret

Do not add the Secret manifest or token to this repository. If authentication is required, create it directly in the
cluster:

```bash
kubectl apply -f kubernetes/workloads/kserve-vllm/namespace.yaml
read -r -s -p "Hugging Face token: " HF_TOKEN && printf '\n'
kubectl -n hami-vllm-lab create secret generic hf-secret \
  --from-literal=HF_TOKEN="${HF_TOKEN}" \
  --dry-run=client -o yaml | kubectl apply -f -
unset HF_TOKEN
```

The Secret reference is optional in the manifest so that public or already-cached models do not require a placeholder
credential.

## Deploy

### Standard InferenceService

```bash
kubectl apply -f kubernetes/workloads/kserve-vllm/namespace.yaml
kubectl apply -f kubernetes/workloads/kserve-vllm/inferenceservice.yaml
kubectl -n hami-vllm-lab wait \
  --for=condition=Ready inferenceservice/gemma-4-12b-qat \
  --timeout=30m
```

The first start can take several minutes while the image and model are downloaded. Follow the controller and Pod state
rather than repeatedly reapplying the manifest:

```bash
kubectl -n hami-vllm-lab get inferenceservice gemma-4-12b-qat
kubectl -n hami-vllm-lab get pods
kubectl -n hami-vllm-lab get events --sort-by=.lastTimestamp
```

### Advanced LLMInferenceService

Confirm that the installed CRDs serve `v1alpha2`:

```bash
kubectl get customresourcedefinition llminferenceservices.serving.kserve.io \
  -o jsonpath='{range .spec.versions[*]}{.name}{" served="}{.served}{"\n"}{end}'
kubectl get customresourcedefinition llminferenceserviceconfigs.serving.kserve.io \
  -o jsonpath='{range .spec.versions[*]}{.name}{" served="}{.served}{"\n"}{end}'
```

Choose one of the following forms. The existing inline form keeps the model, workload, and router settings in one
`LLMInferenceService`:

```bash
kubectl apply -f kubernetes/workloads/kserve-vllm/namespace.yaml
kubectl apply -f kubernetes/workloads/kserve-vllm/llminferenceservice.yaml
kubectl -n hami-vllm-lab wait \
  --for=condition=Ready llminferenceservice/gemma-4-12b-qat-llmisvc \
  --timeout=30m
kubectl -n hami-vllm-lab get llminferenceservice,pods
```

The composed form keeps each reusable `LLMInferenceServiceConfig` in a separate file. Apply the three configs first,
then create the `LLMInferenceService` that references them through `spec.baseRefs`:

```bash
kubectl apply -f kubernetes/workloads/kserve-vllm/namespace.yaml
kubectl apply \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/model-config.yaml \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/workload-config.yaml \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/router-config.yaml
kubectl -n hami-vllm-lab get llminferenceserviceconfig
kubectl apply \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/llminferenceservice.yaml
kubectl -n hami-vllm-lab wait \
  --for=condition=Ready llminferenceservice/gemma-4-12b-qat-config-llmisvc \
  --timeout=30m
kubectl -n hami-vllm-lab get llminferenceservice,pods
```

Keep the referenced configs in the workload namespace. Inspect the `LLMInferenceService` conditions and events if
configuration composition does not complete before the workload is created.

This API adds routing and Gateway dependencies beyond the HAMi allocation path. If the CRD serves only `v1alpha1`, use
the manifest that matches that installed KServe release; do not change only the `apiVersion` and assume the schema is
otherwise identical.

## Verify KServe, HAMi, and vLLM

Run the repository check after the Standard InferenceService becomes Ready:

```bash
bash scripts/verify-kserve-vllm.sh
```

Expected results:

- the `InferenceService` reports `Ready=True`;
- its predictor Pod is `Running` and Ready;
- the generated Pod uses `schedulerName: hami-scheduler` and `runtimeClassName: nvidia`;
- the vLLM container requests one `nvidia.com/gpu` and 14,000 MiB through `nvidia.com/gpumem`;
- vLLM logs show that the API server is listening on port 8000;
- HAMi scheduler logs show a successful allocation instead of `CardInsufficientMemory` or `NodeUnfitPod`.

For the LLMIsvc alternative, make the same checks against its generated workload Pod. In addition, confirm the
`LLMInferenceService` conditions for workload and route readiness separately; route readiness does not prove that HAMi
allocated the requested GPU memory.

Inspect allocation evidence without assuming annotation names that may change between HAMi releases:

```bash
POD="$(kubectl -n hami-vllm-lab get pod \
  -l serving.kserve.io/inferenceservice=gemma-4-12b-qat \
  -o jsonpath='{.items[0].metadata.name}')"

kubectl -n hami-vllm-lab get pod "${POD}" -o yaml
kubectl -n kube-system logs \
  -l app.kubernetes.io/component=hami-scheduler \
  --tail=300 | grep -E 'NodeFitPod|NodeUnfitPod|CardInsufficient|allocate'
```

Redact node names, IP addresses, GPU UUIDs, model tokens, and organization-specific annotations before publishing this
output.

## Send an inference request

Port-forwarding the predictor Pod avoids making assumptions about the cluster's Gateway or DNS configuration:

```bash
POD="$(kubectl -n hami-vllm-lab get pod \
  -l serving.kserve.io/inferenceservice=gemma-4-12b-qat \
  -o jsonpath='{.items[0].metadata.name}')"

kubectl -n hami-vllm-lab port-forward "pod/${POD}" 8000:8000
```

In another terminal:

```bash
curl --fail-with-body \
  -H 'Content-Type: application/json' \
  --data @kubernetes/workloads/kserve-vllm/prompt.json \
  http://127.0.0.1:8000/v1/chat/completions
```

An HTTP 200 response with an assistant message confirms the end-to-end path from KServe to vLLM. It does not by itself
prove HAMi allocation; retain the Pod resource fields and sanitized scheduler evidence as separate checks.

## Cleanup and recovery

Delete the variant you deployed first so HAMi releases its tracked GPU allocation.

For the Standard variant:

```bash
kubectl delete -f kubernetes/workloads/kserve-vllm/inferenceservice.yaml
kubectl -n hami-vllm-lab wait \
  --for=delete pod \
  -l serving.kserve.io/inferenceservice=gemma-4-12b-qat \
  --timeout=5m
kubectl delete -f kubernetes/workloads/kserve-vllm/namespace.yaml
```

For the inline LLMIsvc variant:

```bash
kubectl delete -f kubernetes/workloads/kserve-vllm/llminferenceservice.yaml
kubectl -n hami-vllm-lab get pods
kubectl delete -f kubernetes/workloads/kserve-vllm/namespace.yaml
```

For the composed LLMIsvc variant, remove the service before its referenced configurations:

```bash
kubectl -n hami-vllm-lab delete \
  llminferenceservice/gemma-4-12b-qat-config-llmisvc
kubectl delete \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/model-config.yaml \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/workload-config.yaml \
  -f kubernetes/workloads/kserve-vllm/llmisvc-config/router-config.yaml \
  --ignore-not-found
kubectl -n hami-vllm-lab get pods
kubectl delete -f kubernetes/workloads/kserve-vllm/namespace.yaml
```

If deletion stalls, inspect the InferenceService finalizers, controller logs, and generated resources before removing
anything manually. Do not force-delete the namespace as the first recovery step.

## References

- [KServe: deploy your first model](https://kserve.github.io/website/docs/getting-started/deploy-your-first)
- [KServe: LLMInferenceService overview](https://kserve.github.io/website/docs/model-serving/generative-inference/llmisvc/llmisvc-overview)
- [KServe: LLMInferenceService configuration](https://kserve.github.io/website/docs/model-serving/generative-inference/llmisvc/llmisvc-configuration)
- [KServe: InferenceService node scheduling](https://kserve.github.io/website/docs/model-serving/node-scheduling/isvc-node-scheduling)
- [HAMi: allocate device memory](https://project-hami.io/docs/v2.9.0/userguide/nvidia-device/specify-device-memory-usage)
- [vLLM: Docker deployment](https://docs.vllm.ai/en/stable/deployment/docker/)
