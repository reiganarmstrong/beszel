# Intel Arc GPU power management

## Purpose

The Intel Arc A750 in this host is headless. It should enter PCI runtime
suspend when no process is using it. Beszel's Intel GPU collector and generic
temperature collector prevent effective suspension by polling the GPU.

The Ansible role therefore favors idle power over GPU and temperature
telemetry. Other Beszel host, Docker, storage, network, and systemd collection
remains enabled.

## Observed behavior

Troubleshooting used the kernel's PCI runtime-PM state and residency counters,
not engine utilization alone.

| Beszel configuration | Suspended residency |
| --- | ---: |
| Agent stopped | Approximately 85-90% |
| `SKIP_GPU=true` only | 0.5% |
| `SKIP_GPU=true`, i915 sensor blacklist | 0.2% |
| `SKIP_GPU=true`, `SENSORS=` | 86.0% |

`SKIP_GPU=true` stops Beszel from launching `intel_gpu_top`. It is not
sufficient on its own because Beszel's generic sensor collector reads all
hwmon temperatures before applying a whitelist or blacklist. An explicitly
empty `SENSORS` value makes Beszel skip temperature collection before touching
sysfs.

The remaining short wakeups are expected driver or platform activity. The
important signals are that the i915 runtime-PM usage count returns to zero,
the device reaches `D3hot`, and suspended residency dominates over a longer
sample.

## Managed configuration

These role defaults implement the working configuration:

```yaml
beszel_agent_gpu_monitoring_enabled: false
beszel_agent_temperature_monitoring_enabled: false
beszel_agent_gpu_runtime_pm_enabled: true
beszel_agent_gpu_pci_vendor_id: "0x8086"
beszel_agent_gpu_pci_device_id: "0x56a1"
beszel_agent_gpu_autosuspend_delay_ms: 1000
```

The role renders the following Beszel environment:

```dotenv
SKIP_GPU=true
SENSORS=
```

It also installs
`/etc/udev/rules.d/80-intel-arc-runtime-pm.rules`, applies the values
immediately, and removes the superseded manual
`beszel-agent.service.d/gpu-power.conf` override.

## Verification

Resolve the PCI sysfs path from the stable DRM device:

```sh
gpu_pci_device="$(readlink -f /sys/class/drm/card0/device)"
```

Inspect only PCI runtime-PM files:

```sh
cat "$gpu_pci_device/power/control"
cat "$gpu_pci_device/power/autosuspend_delay_ms"
cat "$gpu_pci_device/power/runtime_status"
cat "$gpu_pci_device/power/runtime_active_time"
cat "$gpu_pci_device/power/runtime_suspended_time"
cat "$gpu_pci_device/power_state"
```

Expected idle values include:

```text
power/control: auto
power/autosuspend_delay_ms: 1000
power/runtime_status: suspended
power_state: D3hot
```

`runtime_status` can briefly report `active`. Compare the active and suspended
time counters over at least 30 seconds instead of relying on one snapshot.
Also confirm that Beszel did not launch its Intel collector:

```sh
pgrep -a intel_gpu_top
systemctl show beszel-agent -p Environment --no-pager
```

## Measurement limitations

Avoid polling the i915 files under the GPU's `hwmon` directory while evaluating
runtime suspension. Reading temperature or cumulative energy resumes the
device and changes the behavior being measured.

On this host, `energy1_input` continued to imply approximately 42 W while the
PCI device spent most of the interval in `D3hot`. It is not a trustworthy
independent measurement across runtime suspend. Use a wall-power meter and
compare stable system averages with `power/control` set to `on` and `auto` for
an accurate measurement of system-level savings.

The Arc device and its internal bridge report PCIe Gen1 x1 through standard
tools. This is an Intel-documented reporting limitation and does not describe
the external link. Inspect the bottom-most external bridge when validating
actual PCIe link width and speed.

## Tradeoffs and rollback

The default configuration removes all Beszel temperature and GPU panels. CPU,
NVMe, and GPU temperatures cannot be selectively retained with Beszel's normal
sensor blacklist because filtering occurs after hwmon enumeration.

To prioritize telemetry instead, set:

```yaml
beszel_agent_gpu_monitoring_enabled: true
beszel_agent_temperature_monitoring_enabled: true
```

Apply the role again and repeat the runtime-residency test. Expect frequent
GPU wakeups while either collector polls i915.

## References

- [Beszel GPU monitoring](https://beszel.dev/guide/gpu)
- [Beszel sensor environment variables](https://beszel.dev/guide/environment-variables#sensors)
- [Beszel sensor collection source](https://github.com/henrygd/beszel/blob/main/agent/sensors.go)
- [Linux i915 hwmon source](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/i915/i915_hwmon.c)
- [Intel Arc PCIe reporting limitation](https://www.intel.com/content/www/us/en/support/articles/000094587/graphics.html)
