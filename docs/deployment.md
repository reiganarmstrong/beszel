# Deployment guide

No command in this guide was run while constructing the repository.

## 1. Prepare local files

```sh
cd /srv/beszel
./scripts/prepare.sh
```

Edit `.env`. Replace the example tailnet name with this host's DNS name:

```sh
tailscale status --json |
  jq -r '.Self.DNSName' |
  sed 's/\.$//'
```

The public URL should have the form:

```text
https://pc.<tailnet>.ts.net:9443
```

Run the read-only checks:

```sh
./scripts/preflight.sh
```

The role only changes `kernel.perf_event_paranoid` when Intel GPU monitoring is
enabled. The default power-conscious configuration does not require
`intel_gpu_top`.

## 2. Start the hub and Docker proxy

Review the resolved model before creating anything:

```sh
docker compose --env-file .env config
```

Start both Compose services:

```sh
docker compose pull
docker compose up -d
docker compose ps
```

The hub is now available only from the host at `http://127.0.0.1:8090`.
The Docker API proxy is also loopback-only.

## 3. Create the account and agent credentials

Open `http://127.0.0.1:8090` from the host, or temporarily use SSH local
forwarding from a trusted client:

```sh
ssh -L 8090:127.0.0.1:8090 pc
```

Create the initial Beszel account. In the hub:

1. Open **Settings → Tokens** and create a universal token.
2. Open **Add System** and copy the hub's public key.

Put only the values, with no placeholder brackets, in:

```text
secrets/agent_token
secrets/agent_key
```

Restrict local permissions:

```sh
chmod 600 secrets/agent_token secrets/agent_key
```

## 4. Review and apply the native agent role

Copy the example Ansible configuration:

```sh
cp ansible/inventory.example.yml ansible/inventory.yml
cp ansible/vars.example.yml ansible/vars.yml
```

Set `beszel_agent_enabled: true` in `ansible/vars.yml`, then review:

```sh
cd ansible
ansible-playbook -i inventory.yml deploy.yml -e @vars.yml --check --diff
```

Apply when the preview is correct:

```sh
ansible-playbook -i inventory.yml deploy.yml -e @vars.yml
```

The role installs packages and the verified agent binary, configures the NVMe
ACL, enables Intel Arc runtime power management, and enables the systemd unit.
It does not start or change the Compose services.

Verify collection:

```sh
systemctl status beszel-agent
journalctl -u beszel-agent -n 100 --no-pager
curl --fail http://127.0.0.1:2375/_ping
```

The system should register automatically through the universal token. Confirm
that CPU, memory, disk, network, Docker, and systemd panels populate in the
hub. GPU and temperature panels are intentionally absent.

Verify the headless Arc card without reading its hwmon files:

```sh
gpu_pci_device="$(readlink -f /sys/class/drm/card0/device)"
cat "$gpu_pci_device/power/control"
cat "$gpu_pci_device/power/autosuspend_delay_ms"
cat "$gpu_pci_device/power/runtime_status"
cat "$gpu_pci_device/power/runtime_suspended_time"
cat "$gpu_pci_device/power_state"
pgrep -a intel_gpu_top || true
```

After the one-second delay, an idle card should spend most of its time with
`runtime_status` set to `suspended` and `power_state` set to `D3hot`. The
suspended-time counter should continue increasing, and no `intel_gpu_top`
process should exist.

## 5. Add private Tailscale HTTPS

Confirm port `9443` is unused, then configure Serve:

```sh
sudo tailscale serve --bg --https=9443 http://127.0.0.1:8090
tailscale serve status
```

Open the `BESZEL_APP_URL` from a tailnet device. Do not enable Funnel.

## Updates

Change the pinned hub version and native-agent version/checksum together.
Review upstream release notes, then run:

```sh
./tests/validate.sh
docker compose pull
docker compose up -d
```

Update the agent through Ansible after changing
`beszel_agent_version`, `beszel_agent_archive_url`, and
`beszel_agent_archive_checksum`.

The socket proxy digest is immutable. To update it, inspect the current
multi-architecture digest, update `.env.example` and `compose.yaml`, validate,
then recreate the service.

## Recovery and removal

Restore `data/hub` before starting the hub if a backup exists. Restore the same
hub key/token configuration or reenroll the agent.

Stopping Compose does not remove data:

```sh
docker compose down
```

To disable the native agent without deleting its state, set
`beszel_agent_enabled: false` and reapply Ansible.
