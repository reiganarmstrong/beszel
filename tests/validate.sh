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
  export BESZEL_ENV_VERIFY_OUTPUT="$validation_temp_dir/beszel-agent.env"
  export BESZEL_UDEV_VERIFY_OUTPUT="$validation_temp_dir/80-intel-arc-runtime-pm.rules"
  export BESZEL_GPU_SYSTEMD_VERIFY_OUTPUT="$validation_temp_dir/beszel-agent-gpu.service"
  export BESZEL_GPU_ENV_VERIFY_OUTPUT="$validation_temp_dir/beszel-agent-gpu.env"
  mkdir -p "$ANSIBLE_LOCAL_TEMP" "$ANSIBLE_REMOTE_TEMP"

  (
    cd ansible
    ansible-playbook -i inventory.example.yml deploy.yml \
      -e @vars.example.yml --syntax-check
  )

  ansible-playbook -i localhost, tests/render-systemd.yml
  systemd-analyze verify "$BESZEL_SYSTEMD_VERIFY_OUTPUT"
  systemd-analyze verify "$BESZEL_GPU_SYSTEMD_VERIFY_OUTPUT"

  grep -Fxq "SKIP_GPU=true" "$BESZEL_ENV_VERIFY_OUTPUT"
  grep -Fxq "SENSORS=" "$BESZEL_ENV_VERIFY_OUTPUT"
  if grep -Eq "^(GPU_COLLECTOR|INTEL_GPU_DEVICE)=" "$BESZEL_ENV_VERIFY_OUTPUT"; then
    printf '%s\n' "Disabled GPU monitoring rendered an active collector." >&2
    exit 1
  fi
  grep -Fq 'ATTR{vendor}=="0x8086"' "$BESZEL_UDEV_VERIFY_OUTPUT"
  grep -Fq 'ATTR{device}=="0x56a1"' "$BESZEL_UDEV_VERIFY_OUTPUT"
  grep -Fq 'ATTR{power/control}="auto"' "$BESZEL_UDEV_VERIFY_OUTPUT"
  grep -Fq 'ATTR{power/autosuspend_delay_ms}="1000"' "$BESZEL_UDEV_VERIFY_OUTPUT"

  grep -Fxq "GPU_COLLECTOR=intel_gpu_top" "$BESZEL_GPU_ENV_VERIFY_OUTPUT"
  grep -Fxq "INTEL_GPU_DEVICE=drm:/dev/dri/card0" "$BESZEL_GPU_ENV_VERIFY_OUTPUT"
  if grep -Eq "^(SKIP_GPU|SENSORS)=" "$BESZEL_GPU_ENV_VERIFY_OUTPUT"; then
    printf '%s\n' "Enabled GPU monitoring rendered disabled collectors." >&2
    exit 1
  fi
  grep -Fq "CAP_PERFMON" "$BESZEL_GPU_SYSTEMD_VERIFY_OUTPUT"
  grep -Fq "DeviceAllow=/dev/dri/card0 rw" "$BESZEL_GPU_SYSTEMD_VERIFY_OUTPUT"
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
