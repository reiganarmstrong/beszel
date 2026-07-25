#!/usr/bin/env bash
set -euo pipefail

repository_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repository_dir"

validation_temp_dir="$(mktemp -d)"
trap 'rm -rf -- "$validation_temp_dir"' EXIT

for script_path in scripts/*.sh tests/*.sh; do
  bash -n "$script_path"
done

docker compose --env-file .env.example config --quiet

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck scripts/*.sh tests/*.sh
fi

if command -v ansible-playbook >/dev/null 2>&1; then
  export ANSIBLE_LOCAL_TEMP="$validation_temp_dir/ansible-local"
  export ANSIBLE_REMOTE_TEMP="$validation_temp_dir/ansible-remote"
  export BESZEL_SYSTEMD_VERIFY_OUTPUT="$validation_temp_dir/beszel-agent.service"
  mkdir -p "$ANSIBLE_LOCAL_TEMP" "$ANSIBLE_REMOTE_TEMP"

  (
    cd ansible
    ansible-playbook -i inventory.example.yml deploy.yml \
      -e @vars.example.yml --syntax-check
  )

  ansible-playbook -i localhost, tests/render-systemd.yml
  systemd-analyze verify "$BESZEL_SYSTEMD_VERIFY_OUTPUT"
fi

if [[ -d .git ]]; then
  for forbidden_path in .env secrets/agent_key secrets/agent_token data; do
    if git ls-files --error-unmatch "$forbidden_path" >/dev/null 2>&1 ||
      git ls-files "$forbidden_path/" | grep -q .; then
      printf 'Tracked runtime or secret path: %s\n' "$forbidden_path" >&2
      exit 1
    fi
  done
fi

printf '%s\n' "Static validation passed. Nothing was deployed."
