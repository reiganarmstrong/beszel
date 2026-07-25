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

- Ryzen temperature through the `k10temp` hwmon driver
- the Arc A750 at `/dev/dri/card0`
- the root NVMe controller at `/dev/nvme0`

Ansible installs the required userspace utilities, sets
`kernel.perf_event_paranoid=2`, adds the agent to the `video` and `render`
groups, and gives only the `beszel` user a device ACL for the NVMe controller.
The systemd capability bounding set limits the service to the three
capabilities required by `intel_gpu_top` and `smartctl`.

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
