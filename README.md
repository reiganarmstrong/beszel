# Local Beszel deployment

This repository defines a private [Beszel](https://beszel.dev/) monitoring
deployment for an Ubuntu PC with a Ryzen 5 5600X, Intel Arc A750, NVMe storage,
Docker, systemd, and Tailscale.

The Beszel hub and a restricted Docker API proxy run in Docker Compose. A
native, unprivileged systemd agent observes the host without receiving direct
access to the Docker socket. Runtime data, enrollment credentials, local
inventory, and host-specific configuration are ignored so the repository is
safe to publish.

Nothing in this repository is deployed automatically.

## Architecture

| Component | Role | Host exposure |
| --- | --- | --- |
| `hub` | Beszel dashboard, history, alerts, and account management | `127.0.0.1:8090` |
| `docker-socket-proxy` | Read-only filter for Docker container endpoints | `127.0.0.1:2375` |
| `beszel-agent.service` | Native host, hardware, Docker, and systemd collector | Outbound WebSocket only |
| Tailscale Serve | Optional private HTTPS frontend | `https://pc.<tailnet>.ts.net:9443` |

The native agent is configured to collect:

- Ryzen CPU load
- memory and swap utilization
- root filesystem capacity and NVMe disk I/O
- NVMe S.M.A.R.T. health
- host network throughput
- Docker container health and resource usage
- systemd unit status and resource usage

GPU and temperature collection are intentionally disabled. Polling the Intel
Arc A750's i915 hwmon interface prevents effective PCI runtime suspension on
this host. The Ansible role instead enables runtime power management for the
headless card and configures a one-second autosuspend delay.

## Repository layout

| Path | Purpose | Tracked? |
| --- | --- | --- |
| `compose.yaml` | Beszel hub and restricted Docker API proxy | Yes |
| `.env.example` | Safe image, port, path, timezone, and URL defaults | Yes |
| `.env` | Local Compose configuration | No |
| `data/` | Live Beszel/PocketBase state | No |
| `secrets/` | Hub public key and agent registration token | Examples only |
| `ansible/` | Native agent installation and host preparation | Yes |
| `scripts/` | Local preparation and read-only preflight checks | Yes |
| `docs/` | Design, security, deployment, update, and recovery notes | Yes |
| `tests/` | Static validation used locally and in GitHub Actions | Yes |

## Prepare without deploying

The preparation script writes only ignored files beneath this repository:

```sh
./scripts/prepare.sh
$EDITOR .env
./scripts/preflight.sh
```

`preflight.sh` is read-only. It checks the host, hardware, ports, ignored
credential files, and resolved Compose model. It does not pull images, start
containers, install packages, change sysctl settings, or configure Tailscale.

## Deployment overview

Deployment is intentionally staged because the hub must generate a public key
and registration token before the agent can start:

1. Start only the Compose hub and socket proxy.
2. Open the hub locally and create the first account.
3. Create a universal agent token and copy the hub public key.
4. Store them in `secrets/agent_token` and `secrets/agent_key`.
5. Apply the Ansible role with `beszel_agent_enabled: true`.
6. Optionally publish the hub privately with Tailscale Serve on HTTPS port
   `9443`.

See [the deployment guide](docs/deployment.md) for exact commands and
verification steps. See [the design notes](docs/design.md) for the trust
boundaries and hardware-access rationale. See
[GPU power management](docs/gpu-power-management.md) for the measured behavior,
configuration tradeoffs, and diagnostic procedure.

## Secret and data hygiene

- Never commit `.env`, `data/`, or real files in `secrets/`.
- Never expose TCP port `2375` beyond loopback. It is a filtered Docker API,
  not a user-facing service.
- Keep the hub bound to loopback and use Tailscale Serve without Funnel.
- Back up `data/hub` separately if historical monitoring data matters.
- Run `./tests/validate.sh` before publishing changes.
