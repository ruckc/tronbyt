#!/usr/bin/env bash
# Install/upgrade tronbyt into the enzarb env-tronbyt namespace.
set -euo pipefail
cd "$(dirname "$0")"
CONTEXT="${KUBE_CONTEXT:-tronbyt}"
NAMESPACE="${NAMESPACE:-env-tronbyt}"
helm upgrade --install tronbyt ./charts/tronbyt \
  --kube-context "$CONTEXT" --namespace "$NAMESPACE" \
  -f values/env-tronbyt.yaml \
  --wait --timeout 10m "$@"
