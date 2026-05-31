#!/usr/bin/env bash
###############################################################################
# patch-coredns.sh — add an in-cluster rewrite so pods can resolve the
# Keycloak issuer hostname (keycloak.zylos.local) to the Keycloak Service.
#
# kind/EKS note: only needed for the local kind cluster, where
# keycloak.zylos.local is a fake .local name CoreDNS doesn't know. In prod the
# issuer is a real, publicly-resolvable DNS name, so this is a no-op there.
#
# Idempotent: re-running detects the existing rewrite and exits cleanly.
###############################################################################
set -euo pipefail

REWRITE="rewrite name keycloak.zylos.local keycloak-service.keycloak.svc.cluster.local"

echo "==> Reading current CoreDNS Corefile..."
COREFILE="$(kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}')"

if grep -q "keycloak.zylos.local" <<<"${COREFILE}"; then
  echo "==> Rewrite already present. Nothing to do."
  exit 0
fi

echo "==> Injecting rewrite into the .:53 server block..."
# Insert the rewrite line immediately after the opening ".:53 {" line.
# CoreDNS orders plugins by its own chain (rewrite runs before kubernetes),
# so placement within the block doesn't matter functionally.
PATCHED="$(sed "/^\.:53 {/a\\    ${REWRITE}" <<<"${COREFILE}")"

echo "==> Applying patched Corefile..."
PATCH="$(jq -n --arg cf "${PATCHED}" '{data:{Corefile:$cf}}')"
kubectl -n kube-system patch configmap coredns --type merge -p "${PATCH}"

echo "==> Restarting CoreDNS to pick up the change..."
kubectl -n kube-system rollout restart deployment coredns
kubectl -n kube-system rollout status deployment coredns --timeout=60s

echo "==> Done. keycloak.zylos.local now resolves in-cluster."
