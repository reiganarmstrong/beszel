# Beszel native-agent Ansible role

This role installs a pinned Beszel agent on a Debian-family systemd host and
configures the host access required for comprehensive monitoring. It does not
start Docker Compose or configure Tailscale.

## Managed resources

- `/usr/local/lib/beszel-agent/<version>/beszel-agent`
- `/usr/local/bin/beszel-agent`
- `/etc/beszel-agent/beszel-agent.env`
- `/etc/beszel-agent/agent_key` and `agent_token`
- `/etc/systemd/system/beszel-agent.service`
- `/etc/sysctl.d/99-beszel-intel-gpu.conf` when GPU monitoring is enabled
- `/etc/udev/rules.d/70-beszel-nvme.rules`
- `/etc/udev/rules.d/80-intel-arc-runtime-pm.rules`
- dedicated `beszel` user and `/var/lib/beszel-agent`

The archive checksum is mandatory. The service receives a narrow capability
bounding set and device policy rather than running as root or joining the
`docker` group. Systemd credentials make the root-only key and token readable
to the service without relaxing their on-disk permissions.

The default configuration prioritizes idle power on the headless Intel Arc
A750:

- PCI runtime power control is set to `auto`.
- The autosuspend delay is set to 1000 milliseconds.
- Beszel GPU monitoring is disabled with `SKIP_GPU=true`.
- Beszel temperature collection is disabled with an explicitly empty
  `SENSORS` value.

Disabling all temperatures is intentional. Beszel enumerates every hwmon
temperature before applying a sensor blacklist, and reading the i915
temperature wakes the card. Set both
`beszel_agent_gpu_monitoring_enabled: true` and
`beszel_agent_temperature_monitoring_enabled: true` only when telemetry is
more important than runtime suspension.

## Usage

```sh
cp inventory.example.yml inventory.yml
cp vars.example.yml vars.yml
$EDITOR vars.yml

ansible-playbook -i inventory.yml deploy.yml -e @vars.yml --check --diff
ansible-playbook -i inventory.yml deploy.yml -e @vars.yml
```

Keep `beszel_agent_enabled: false` during the initial host preparation. After
starting the hub, replace the ignored secret-file placeholders, set the value
to `true`, and apply the role again.

The role supports Ubuntu/Debian on x86_64 and expects the configured Intel GPU
and NVMe devices to exist. Change the variables explicitly if device names
change. The PCI vendor and device IDs are validated before the role installs
or applies the runtime-power configuration.
