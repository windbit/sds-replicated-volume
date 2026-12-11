#!/bin/sh

# Copyright 2023 Flant JSC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

LEADER_STARTUP_GRACE_SECONDS=180

within_startup_grace() {
  # При рестарте контейнера с тем же именем пода Lease может сохранить acquireTime.
  container_age=$(ps -p 1 -o etimes=) && [ "$container_age" -ge 0 ] &&
    [ "$container_age" -lt "$LEADER_STARTUP_GRACE_SECONDS" ] && return 0

  acquired_at=$(printf '%s' "$1" | jq -er '.spec.acquireTime | strings | select(length > 0)') || return 1
  acquired_epoch=$(date -u -d "$acquired_at" +%s 2>/dev/null) || return 1
  now_epoch=$(date -u +%s) || return 1
  leader_age=$((now_epoch - acquired_epoch))
  [ "$leader_age" -ge 0 ] && [ "$leader_age" -lt "$LEADER_STARTUP_GRACE_SECONDS" ]
}

if ! curl --connect-timeout 3 --max-time 5 -sf http://localhost:9999/ > /dev/null; then
  exit 1
fi

# Standby controllers proxy the linstor client to the leader: a slow leader must not restart both replicas.
if [ -z "${K8S_AWAIT_ELECTION_IDENTITY:-}" ] || [ -z "${K8S_AWAIT_ELECTION_LOCK_NAMESPACE:-}" ] || [ -z "${K8S_AWAIT_ELECTION_LOCK_NAME:-}" ] || [ -z "${KUBERNETES_SERVICE_HOST:-}" ] || [ -z "${KUBERNETES_SERVICE_PORT:-}" ]; then
  exit 0
fi
token=$(cat /var/run/secrets/kubernetes.io/serviceaccount/token) || exit 0
lease=$(printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -fsS --connect-timeout 2 --max-time 4 --cacert /var/run/secrets/kubernetes.io/serviceaccount/ca.crt --config - "https://${KUBERNETES_SERVICE_HOST}:${KUBERNETES_SERVICE_PORT}/apis/coordination.k8s.io/v1/namespaces/${K8S_AWAIT_ELECTION_LOCK_NAMESPACE}/leases/${K8S_AWAIT_ELECTION_LOCK_NAME}") || exit 0
holder=$(printf '%s' "$lease" | jq -er '.spec.holderIdentity | strings | select(length > 0)') || exit 0
if [ "$holder" != "$K8S_AWAIT_ELECTION_IDENTITY" ]; then
  exit 0
fi

# Резерв может стать лидером спустя часы после запуска пода, а API открывается после чтения базы.
if within_startup_grace "$lease" &&
  ! curl --connect-timeout 2 --max-time 3 -sf http://127.0.0.1:3370/ > /dev/null; then
  exit 0
fi

# Sometimes nodes can be shown as Online without established connection to them.
# This is a workaround for https://github.com/LINBIT/linstor-server/issues/331, https://github.com/LINBIT/linstor-server/issues/219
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

# Check if there are symptoms of lost connection in linstor controller logs
if [ -f /var/log/linstor-controller/linstor-Controller.log ] && tail -n 1000 /var/log/linstor-controller/linstor-Controller.log | grep -q 'Target decrypted buffer is too small'; then
  exit 1
fi
exit 0
