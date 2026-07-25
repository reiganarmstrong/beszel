#!/usr/bin/env bash
set -euo pipefail

repository_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repository_dir"

errors=0
warnings=0

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  errors=$((errors + 1))
}

warn() {
  printf 'WARNING: %s\n' "$*" >&2
  warnings=$((warnings + 1))
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    fail "Required command is unavailable: $1"
  fi
}

require_command docker
require_command systemctl
require_command systemd-analyze

if [[ "$(uname -m)" != "x86_64" ]]; then
  fail "This configuration targets x86_64, not $(uname -m)."
fi

if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  if [[ "${ID:-}" != "ubuntu" ]]; then
    warn "The target was designed for Ubuntu; detected ${PRETTY_NAME:-unknown}."
  fi
else
  fail "/etc/os-release is unavailable."
fi

for device_path in /dev/dri/card0 /dev/nvme0; do
  if [[ ! -e "$device_path" ]]; then
    fail "Required monitoring device is unavailable: $device_path"
  fi
done

if [[ -r /sys/module/i915/version ]] ||
  lspci -nnk 2>/dev/null | grep -q 'Kernel driver in use: i915'; then
  :
else
  warn "The Intel i915 driver could not be confirmed."
fi

if [[ -r /proc/sys/kernel/perf_event_paranoid ]]; then
  perf_paranoid="$(< /proc/sys/kernel/perf_event_paranoid)"
  if ((perf_paranoid > 2)); then
    warn "kernel.perf_event_paranoid is $perf_paranoid; Ansible will set it to 2."
  fi
fi

for sensor_name in k10temp i915 nvme; do
  if ! grep -qsx "$sensor_name" /sys/class/hwmon/hwmon*/name; then
    warn "Expected hwmon sensor is not currently visible: $sensor_name"
  fi
done

if [[ ! -f .env ]]; then
  warn ".env is absent; run ./scripts/prepare.sh before deployment."
fi

for credential_name in agent_key agent_token; do
  credential_path="secrets/$credential_name"
  example_path="${credential_path}.example"

  if [[ ! -f "$credential_path" ]]; then
    warn "$credential_path is absent; the agent must remain disabled."
    continue
  fi

  if cmp -s "$credential_path" "$example_path"; then
    warn "$credential_path still contains its placeholder value."
  fi

  credential_mode="$(stat -c '%a' "$credential_path")"
  if [[ "$credential_mode" != "600" ]]; then
    warn "$credential_path has mode $credential_mode; use chmod 600."
  fi
done

if command -v ss >/dev/null 2>&1; then
  for port in 8090 2375 9443; do
    if ss -H -ltn "sport = :$port" | grep -q .; then
      warn "TCP port $port is already listening; confirm it is intentional."
    fi
  done
fi

if command -v docker >/dev/null 2>&1; then
  if ! docker compose version >/dev/null 2>&1; then
    fail "Docker Compose is unavailable."
  elif ! docker compose --env-file .env.example config --quiet; then
    fail "Compose configuration did not render successfully."
  fi
fi

if ((errors > 0)); then
  printf 'Preflight failed with %d error(s) and %d warning(s).\n' \
    "$errors" "$warnings" >&2
  exit 1
fi

printf 'Preflight passed with %d warning(s). Nothing was changed.\n' "$warnings"
