#!/usr/bin/env bash
set -euo pipefail

echo "== RuntimeClass =="
kubectl get runtimeclass nvidia

echo "== Selected GPU lab node =="
kubectl get nodes -l gpu=on,hami-lab=true

echo "== HAMi control-plane and device components =="
kubectl -n kube-system get pods -o wide | grep -i hami

echo "== Test Pods =="
kubectl get pod nvidia-runtime-smoke hami-share-a hami-share-b -o wide

echo "== Recent scheduling events =="
kubectl get events --sort-by=.lastTimestamp | tail -n 30

echo "== HAMi scheduler allocation/rejection summary =="
kubectl -n kube-system logs \
  -l app.kubernetes.io/component=hami-scheduler \
  --tail=300 2>/dev/null \
  | grep -E 'NodeFitPod|NodeUnfitPod|CardInsufficient|allocate' \
  || true

