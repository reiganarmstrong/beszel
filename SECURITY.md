# Security policy

## Deployment boundary

This repository is designed for a single trusted Ubuntu host and private
tailnet access. The hub binds to loopback and should be published only with
Tailscale Serve. Do not enable Tailscale Funnel or forward Beszel through the
router.

The Docker socket proxy also binds to loopback. Never change its bind address
to `0.0.0.0`, a LAN address, or a Tailscale address. Although mutating Docker
API requests are disabled, container inspection and log data can contain
sensitive information.

## Agent privileges

The agent runs as a dedicated `beszel` user. The systemd service grants only
the capabilities and devices required for Intel GPU and NVMe S.M.A.R.T.
collection:

- `CAP_PERFMON` for `intel_gpu_top`
- `CAP_SYS_RAWIO` and `CAP_SYS_ADMIN` for `smartctl`
- `/dev/dri/card0` and `/dev/nvme0`

The role applies a device-specific ACL instead of adding the agent to the
`docker` or `disk` group. The agent reads Docker data through the restricted
loopback proxy and uses outbound WebSocket mode, so it does not expose an SSH
collector port.

## Secrets

`secrets/agent_key` and `secrets/agent_token` are ignored and copied to
root-owned files under `/etc/beszel-agent` with mode `0640`. Do not put either
value directly in Compose, Ansible inventory, committed variables, shell
history, issues, or logs.

If a token is exposed, revoke it in the Beszel hub, issue a replacement, update
the local secret file, and reapply the role. If the hub key is replaced,
reenroll the agent with the new public key.

## Reporting

For vulnerabilities in this deployment repository, contact the repository
owner privately. Report vulnerabilities in Beszel itself through the upstream
[security policy](https://github.com/henrygd/beszel/security).
