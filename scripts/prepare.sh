#!/usr/bin/env bash
set -euo pipefail

repository_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repository_dir"

install -d -m 0750 data/hub secrets

if [[ ! -e .env ]]; then
  cp .env.example .env
  chmod 0600 .env
fi

for credential_name in agent_key agent_token; do
  credential_path="secrets/$credential_name"
  if [[ ! -e "$credential_path" ]]; then
    cp "${credential_path}.example" "$credential_path"
    chmod 0600 "$credential_path"
  fi
done

printf '%s\n' \
  "Prepared ignored local files beneath $repository_dir." \
  "Review .env and replace both values in secrets/ before deployment."
