#!/bin/sh

if ! curl --connect-timeout 3 --max-time 5 -sf http://localhost:9999/ > /dev/null; then
  exit 1
fi

if [ -z "${K8S_AWAIT_ELECTION_IDENTITY:-}" ] || [ -z "${K8S_AWAIT_ELECTION_LOCK_NAMESPACE:-}" ] || [ -z "${K8S_AWAIT_ELECTION_LOCK_NAME:-}" ] || [ -z "${KUBERNETES_SERVICE_HOST:-}" ] || [ -z "${KUBERNETES_SERVICE_PORT:-}" ]; then
  exit 0
fi

# При недоступном Kubernetes API не перезапускаем оба контроллера из-за общей проверки.
token=$(cat /var/run/secrets/kubernetes.io/serviceaccount/token) || exit 0
lease=$(printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -fsS --connect-timeout 2 --max-time 4 --cacert /var/run/secrets/kubernetes.io/serviceaccount/ca.crt --config - "https://${KUBERNETES_SERVICE_HOST}:${KUBERNETES_SERVICE_PORT}/apis/coordination.k8s.io/v1/namespaces/${K8S_AWAIT_ELECTION_LOCK_NAMESPACE}/leases/${K8S_AWAIT_ELECTION_LOCK_NAME}") || exit 0
holder=$(printf '%s' "$lease" | jq -er '.spec.holderIdentity | strings | select(length > 0)') || exit 0
if [ "$holder" != "$K8S_AWAIT_ELECTION_IDENTITY" ]; then
  exit 0
fi

nodes=$(linstor -m --output-version=v1 node list) || exit 1
[ -n "$nodes" ] || exit 1
satellites=$(printf '%s' "$nodes" | jq -r '.[][] | select(.type == "SATELLITE" and .connection_status == "ONLINE").name') || exit 1
if [ -z "$satellites" ]; then
  exit 0
fi

pools=$(linstor -m --output-version=v1 storage-pool list -s DfltDisklessStorPool -n $satellites) || exit 1
[ -n "$pools" ] || exit 1
reports=$(printf '%s' "$pools" | jq -r '.[][].reports[]?.message') || exit 1
if printf '%s\n' "$reports" | grep -q 'No active connection to satellite'; then
  exit 1
fi

if [ -f /var/log/linstor-controller/linstor-Controller.log ] && tail -n 1000 /var/log/linstor-controller/linstor-Controller.log | grep -q 'Target decrypted buffer is too small'; then
  exit 1
fi
exit 0
