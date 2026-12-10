#!/usr/bin/env bash
# Prints a JSON array with one entry per (node version, stack) that is missing from manifest.yml.
# Set FORCE=true to list every tracked version regardless of the manifest.
set -euo pipefail

ROOTDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cfg="${ROOTDIR}/dependency/config.yml"
manifest="${ROOTDIR}/manifest.yml"

index="$(curl -fsSL https://nodejs.org/dist/index.json)"
schedule="$(curl -fsSL https://raw.githubusercontent.com/nodejs/Release/main/schedule.json)"
# node-lts = newest major whose LTS phase has started.
lts_major="$(jq -r --arg today "$(date -u +%F)" '
  to_entries
  | map(select((.value.lts // "") != "" and .value.lts <= $today) | (.key | ltrimstr("v") | tonumber))
  | max' <<<"${schedule}")"

stacks="$(yq -o=json -I=0 '.stacks' "${cfg}")"
out='[]'

while read -r entry; do
  line="$(jq -r .line <<<"${entry}")"
  if [[ "${line}" == "node-lts" ]]; then major="${lts_major}"; else major="${line%%.*}"; fi

  version="$(jq -r --arg m "${major}" '
    [.[].version | ltrimstr("v") | select(startswith($m + "."))]
    | sort_by(split(".") | map(tonumber)) | last // empty' <<<"${index}")"
  if [[ -z "${version}" ]]; then
    echo "no release found for ${line}" >&2
    continue
  fi
  sha="$(curl -fsSL "https://nodejs.org/dist/v${version}/SHASUMS256.txt" | awk -v f="node-v${version}.tar.gz" '$2 == f {print $1}')"

  for stack in $(jq -r '.[]' <<<"${stacks}"); do
    known="$(V="${version}" S="${stack}" yq \
      '[.dependencies[] | select(.name == "node" and .version == strenv(V) and (.cf_stacks | contains([strenv(S)])))] | length' \
      "${manifest}")"
    if [[ "${known}" != "0" && "${FORCE:-false}" != "true" ]]; then
      echo "node ${version} for ${stack} already in manifest.yml" >&2
      continue
    fi
    out="$(jq -c --argjson e "${entry}" --arg v "${version}" --arg sha "${sha}" --arg s "${stack}" '. + [{
      line: $e.line,
      version: $v,
      stack: $s,
      source_url: ("https://nodejs.org/dist/v" + $v + "/node-v" + $v + ".tar.gz"),
      source_sha256: $sha,
      deprecation_date: ($e.deprecation_date // "" | tostring),
      link: ($e.link // "")
    }]' <<<"${out}")"
  done
done < <(yq -o=json -I=0 '.lines[]' "${cfg}")

echo "${out}"
