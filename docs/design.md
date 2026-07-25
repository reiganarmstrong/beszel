# Design notes

## Goals

The deployment provides detailed monitoring for this workstation while
keeping all cleartext listeners on loopback, minimizing direct Docker access,
and keeping publishable configuration separate from runtime state.

## Component boundaries

The hub is a pinned Beszel container with persistent PocketBase state in
`data/hub`. It has no direct hardware or Docker access. Its only published
port is the loopback HTTP listener used by the local agent and optional
Tailscale Serve proxy.

The Docker socket proxy is the only container that mounts
`/var/run/docker.sock`. It permits the Docker `/containers` API family while
blocking POST and explicit lifecycle actions. Its unauthenticated TCP endpoint
is bound to `127.0.0.1`, and the native agent is its only intended client.

The agent runs natively because container isolation obscures or complicates
systemd, hardware sensor, host network, filesystem, GPU, and S.M.A.R.T.
collection. It initiates a WebSocket connection to the hub and disables its
SSH listener.

## Hardware access

The host exposes:

- the Arc A750 at `/dev/dri/card0`
- the root NVMe controller at `/dev/nvme0`

The default deployment does not grant the agent access to the GPU device or
the `video` and `render` groups. It disables Beszel GPU and temperature
collection because both the Intel collector and the generic hwmon scan prevent
effective runtime suspension. Ansible identifies the A750 by PCI vendor and
device ID, sets runtime power control to `auto`, and applies a one-second
autosuspend delay. The same settings are persisted through a udev rule without
depending on a boot-specific PCI address.

The agent retains the narrow capabilities and device ACL required for NVMe
S.M.A.R.T. collection. If GPU monitoring is explicitly enabled, the role also
installs `intel-gpu-tools`, grants the GPU device and group access, adds
`CAP_PERFMON`, and configures `kernel.perf_event_paranoid`.

The NVMe device and GPU device are explicit variables so a hardware change
fails visibly instead of silently monitoring a different device.

## Networking

| Listener | Bind | Purpose |
| --- | --- | --- |
| Hub HTTP | `127.0.0.1:8090` | Browser proxy and agent WebSocket |
| Docker API proxy | `127.0.0.1:2375` | Filtered container metadata |
| Optional Tailscale HTTPS | tailnet address, port `9443` | Private user access |

Tailscale Serve must proxy WebSockets for
`/api/beszel/agent-connect`; its built-in HTTP reverse proxy supports this.
The native local agent uses the loopback hub URL, so local collection remains
independent of Tailscale.

## Persistence and recovery

Historical records, users, alerts, settings, and the hub key live under
`data/hub`. Losing this directory requires recreating the hub account and
reenrolling agents. Beszel's built-in backup feature or a filesystem backup
can protect it, but off-site backup automation is outside this repository.

Agent state lives in `/var/lib/beszel-agent`. It contains the stable system
fingerprint and can be recreated after reenrollment if necessary.
