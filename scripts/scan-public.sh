#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

status=0

echo "Checking dangerous filenames..."
while IFS= read -r path; do
  echo "Refusing publication: dangerous filename: $path" >&2
  status=1
done < <(
  find . -type f \
    \( -iname 'kubeconfig' \
    -o -iname 'talosconfig' \
    -o -iname 'secrets.yaml' \
    -o -iname '*.key' \
    -o -iname '*.p12' \
    -o -iname '*.safetensors' \
    -o -iname '*.pth' \)
)

echo "Checking high-confidence secret material..."
if rg --hidden --line-number \
  --glob '!.git/**' \
  --glob '!scripts/scan-public.sh' \
  --glob '!SECURITY.md' \
  'BEGIN ([A-Z ]+)?PRIVATE KEY|client-certificate-data:|client-key-data:|bootstrapToken:|secretboxEncryptionSecret:|kind:[[:space:]]*Secret|^[[:space:]]*stringData:' .; then
  echo "Refusing publication: secret-like content found." >&2
  status=1
fi

echo "Checking credential token prefixes..."
if rg --hidden --line-number \
  --glob '!.git/**' \
  --glob '!scripts/scan-public.sh' \
  'github_pat_[[:alnum:]_]+|gh[opusr]_[[:alnum:]]{20,}|hf_[[:alnum:]]{20,}'; then
  echo "Refusing publication: token-like value found." >&2
  status=1
fi

if [[ "$status" -ne 0 ]]; then
  exit "$status"
fi

echo "Publication scan passed. Manual staged-diff review is still required."
