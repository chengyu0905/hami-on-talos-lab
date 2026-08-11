# Security and publication policy

This repository contains only sanitized examples. Do not add live cluster credentials or generated machine state.

Never commit:

- kubeconfig or Talos client configuration;
- Talos secrets or generated control-plane/worker machine configurations;
- Kubernetes Secret objects containing `data` or `stringData`;
- private keys, deployment certificates, API tokens, passwords, or `.env` files;
- real node names, private subnets, DNS names, disk serials, registry credentials, or customer/application identifiers;
- model weights, user backups, database state, or workload data.
- generated KServe resources or status exports that contain internal URLs, IP addresses, UIDs, or node assignments.

Run the local publication check before committing:

```bash
bash scripts/scan-public.sh
```

If a real credential is committed, treat it as exposed: rotate it first, then remove it from Git history.
