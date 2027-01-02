#!/usr/bin/env bash
# Validates the rendered config of every node with a throwaway secrets bundle, so it needs no 1Password access.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
export MINIJINJA_CONFIG_FILE="../.minijinja.toml"

workdir="$(mktemp -d)"
trap 'rm -rf "${workdir}"' EXIT

talosctl gen secrets -o "${workdir}/secrets.yaml"

declare -A secrets=(
    [CLUSTER_AGGREGATORCA_CRT]=.certs.k8saggregator.crt
    [CLUSTER_AGGREGATORCA_KEY]=.certs.k8saggregator.key
    [CLUSTER_CA_CRT]=.certs.k8s.crt
    [CLUSTER_CA_KEY]=.certs.k8s.key
    [CLUSTER_ETCD_CA_CRT]=.certs.etcd.crt
    [CLUSTER_ETCD_CA_KEY]=.certs.etcd.key
    [CLUSTER_ID]=.cluster.id
    [CLUSTER_SECRET]=.cluster.secret
    [CLUSTER_SECRETBOXENCRYPTIONSECRET]=.secrets.secretboxencryptionsecret
    [CLUSTER_SERVICEACCOUNT_KEY]=.certs.k8sserviceaccount.key
    [CLUSTER_TOKEN]=.secrets.bootstraptoken
    [MACHINE_CA_CRT]=.certs.os.crt
    [MACHINE_CA_KEY]=.certs.os.key
    [MACHINE_TOKEN]=.trustdinfo.token
)

config="$(minijinja-cli machineconfig.yaml.j2 -D schematic=validate)"
while read -r ref; do
    path="${secrets[${ref##*/}]:-}"
    if [[ -z "${path}" ]]; then
        echo "No throwaway value for ${ref}: add it to the secrets map in talos/validate.sh" >&2
        exit 1
    fi
    value="$(yq -r "${path}" "${workdir}/secrets.yaml")"
    config="$(sed -E "s|${ref}$|${value}|" <<<"${config}")"
done < <(grep -oE 'op://\S+' <<<"${config}" | sort -u)
printf '%s\n' "${config}" >"${workdir}/machineconfig.yaml"

for node in nodes/*.yaml; do
    echo "Validating ${node}"
    talosctl machineconfig patch "${workdir}/machineconfig.yaml" -p "@${node}" -o "${workdir}/node.yaml"
    talosctl validate --mode metal --strict --config "${workdir}/node.yaml"
done
