#!/usr/bin/env python3
"""How a laptop cools itself: fan, temperatures, load and frequency, sampled over a while. Only reads.

Usage:
  tools/thermal-log.py [SECONDS] [--every SECONDS]   one line per sample, then the averages

The first line is the setup the samples ran under: the power profile, the CPU's energy preference, whether
thermald runs, the Intel DPTF policy chosen and the package power limits. Each sample shows the fan's speed,
its level and the speed it is driven towards (`dell_smm_hwmon`), so a fan held up by the firmware, rather than
by heat, shows as a high level at a low temperature.
"""

import argparse
import glob
import subprocess
import time


def read(path, default=""):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def number(path):
    try:
        return int(read(path))
    except ValueError:
        return None


def hwmon(name):
    for path in glob.glob("/sys/class/hwmon/hwmon*"):
        if read(f"{path}/name") == name:
            return path
    return None


def cpu_times():
    values = [int(x) for x in read("/proc/stat").splitlines()[0].split()[1:]]
    return sum(values), values[3] + values[4]


def mhz():
    freqs = [number(p) or 0 for p in glob.glob("/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq")]
    return sum(freqs) / len(freqs) / 1000 if freqs else 0


def fan_levels():
    """The fans' levels as the cooling devices report them, read from the hardware: "1/2"."""
    levels = []
    for path in sorted(glob.glob("/sys/class/thermal/cooling_device*")):
        if "fan" in read(f"{path}/type"):
            levels.append(f"{read(f'{path}/cur_state')}/{read(f'{path}/max_state')}")
    return levels


def setup():
    thermald = subprocess.run(["systemctl", "is-active", "thermald"], check=False, capture_output=True, text=True)
    policy = next(iter(glob.glob("/sys/devices/platform/*/uuids/current_uuid")), "")
    limits = [number(f"/sys/class/powercap/intel-rapl:0/constraint_{i}_power_limit_uw") for i in (0, 1)]
    watts = "/".join(f"{x // 10**6}W" if x is not None else "?" for x in limits)
    return (
        f"profile={read('/sys/firmware/acpi/platform_profile', '?')} "
        f"epp={read('/sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference', '?')} "
        f"thermald={thermald.stdout.strip()} dptf={read(policy, '?') if policy else 'none'} pl1/pl2={watts}"
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("seconds", nargs="?", type=float, default=120)
    parser.add_argument("--every", type=float, default=2)
    args = parser.parse_args()

    dell, core = hwmon("dell_smm"), hwmon("coretemp")
    fans = sorted(glob.glob(f"{dell}/fan*_input")) if dell else []
    print(setup())

    samples = []
    total, idle = cpu_times()
    end = time.monotonic() + args.seconds
    while time.monotonic() < end:
        time.sleep(args.every)
        new_total, new_idle = cpu_times()
        load = 100 * (1 - (new_idle - idle) / max(new_total - total, 1))
        total, idle = new_total, new_idle
        rpm = [number(f) or 0 for f in fans]
        target = [number(f.replace("_input", "_target")) for f in fans]
        temp = (number(f"{core}/temp1_input") or 0) / 1000 if core else 0
        samples.append((load, mhz(), temp, rpm))
        print(
            f"load={load:5.1f}% mhz={samples[-1][1]:5.0f} cpu={temp:4.1f}C "
            f"fan={rpm} target={target} level={fan_levels()}",
            flush=True,
        )

    if samples:
        n = len(samples)
        fan_avg = [round(sum(s[3][k] for s in samples) / n) for k in range(len(fans))]
        fan_max = [max(s[3][k] for s in samples) for k in range(len(fans))]
        print(
            f"average: load={sum(s[0] for s in samples) / n:.1f}% mhz={sum(s[1] for s in samples) / n:.0f} "
            f"cpu={sum(s[2] for s in samples) / n:.1f}C (max {max(s[2] for s in samples):.0f}C) "
            f"fan={fan_avg} (max {fan_max})"
        )


if __name__ == "__main__":
    main()
