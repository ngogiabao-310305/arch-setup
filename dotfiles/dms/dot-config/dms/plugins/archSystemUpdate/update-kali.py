"""Update the local Kali VM through its QEMU guest agent."""

from base64 import b64decode
import json
import os
import subprocess
import sys
import textwrap
import time


VM = "kali"
UNIT = "dms-kali-update.service"
VIRSH = ("/usr/bin/virsh", "-c", "qemu:///system")
APT = ("/usr/bin/apt-get", "-o", "Acquire::Retries=2",
       "-o", "Acquire::http::Timeout=20", "-o", "Acquire::https::Timeout=20")
SYSTEMCTL = "/usr/bin/systemctl"


class UpdateError(Exception):
    pass


def host(*args):
    try:
        result = subprocess.run([*VIRSH, *args], capture_output=True, text=True,
                                env={**os.environ, "LC_ALL": "C"}, timeout=25)
    except subprocess.TimeoutExpired as exc:
        raise UpdateError("Libvirt timed out.") from exc
    if result.returncode != 0:
        raise UpdateError(result.stderr.strip() or result.stdout.strip())
    return result.stdout.strip()


def agent(command, **arguments):
    request = {"execute": command}
    if arguments:
        request["arguments"] = arguments
    response = json.loads(host("qemu-agent-command", VM, json.dumps(request), "--timeout", "4"))
    if "error" in response:
        raise UpdateError(response["error"]["desc"])
    return response["return"]


def guest(*command, timeout=15, check=True):
    process = agent("guest-exec", path=command[0], arg=command[1:],
                    env=["LC_ALL=C"], **{"capture-output": True})
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        status = agent("guest-exec-status", **process)
        if status["exited"]:
            stdout = b64decode(status.get("out-data", "")).decode(errors="replace").strip()
            stderr = b64decode(status.get("err-data", "")).decode(errors="replace").strip()
            code = status.get("exitcode", 128 + status.get("signal", 0))
            if check and code != 0:
                raise UpdateError(stderr or stdout or f"{command[0]} exited with status {code}.")
            return stdout
        time.sleep(0.4)
    raise UpdateError(f"Timed out while running {command[0]} in Kali.")


def connect_kali():
    state = host("domstate", VM)
    if state == "shut off":
        print("Starting the Kali VM...", flush=True)
        host("start", VM)
    elif state != "running":
        raise UpdateError(f"The Kali VM is {state}. Check it in Virtual Machine Manager.")

    for _ in range(25):
        try:
            info = agent("guest-get-osinfo")
        except UpdateError:
            time.sleep(2)
            continue
        if info.get("id") != "kali":
            raise UpdateError("The VM named kali is not running Kali Linux.")
        return
    raise UpdateError("The Kali QEMU guest agent is unavailable. Check the VM in Virtual Machine Manager.")


def unit_state():
    output = guest(SYSTEMCTL, "show", UNIT,
                   "-p", "LoadState,ActiveState,SubState,ExecMainStatus,InvocationID", check=False)
    fields = dict(line.split("=", 1) for line in output.splitlines() if "=" in line)
    if "ActiveState" not in fields:
        raise UpdateError("Could not read the update status in Kali.")
    return fields


def upgrade_in_progress(state):
    return state["ActiveState"] in ("activating", "deactivating") or (
        state["ActiveState"] == "active" and state.get("SubState") != "exited"
    )


def monitor_upgrade():
    previous = ""
    consecutive_errors = 0
    while True:
        try:
            state = unit_state()
            invocation = state.get("InvocationID", "")
            lines = guest("/usr/bin/journalctl", "--no-pager", "-n", "10", "-o", "cat",
                          f"_SYSTEMD_INVOCATION_ID={invocation}") if invocation else ""
        except UpdateError:
            consecutive_errors += 1
            if consecutive_errors >= 8:
                raise UpdateError("Lost contact with Kali. Reopen the updater to resume monitoring.")
            time.sleep(6)
            continue
        consecutive_errors = 0
        if lines and lines != "-- No entries --" and lines != previous:
            print(lines, flush=True)
            previous = lines
        if not upgrade_in_progress(state):
            if state.get("SubState") == "exited" and state.get("ExecMainStatus") == "0":
                try:
                    guest("/usr/bin/apt-get", "clean", timeout=60)
                except UpdateError as error:
                    print(f"Could not clean the APT cache. {error}", file=sys.stderr)
                print("\nKali Linux packages updated.")
                return
            raise UpdateError(f"APT in Kali exited with status {state.get('ExecMainStatus', 'unknown')}.")
        time.sleep(6)


def main():
    tracking = False
    try:
        connect_kali()
        previous = unit_state()
        if upgrade_in_progress(previous):
            tracking = True
            print("Kali is already updating. Reconnecting to monitor...", flush=True)
            monitor_upgrade()
            return 0

        print("Refreshing the Kali package indexes...", flush=True)
        guest(*APT, "-o", "APT::Update::Error-Mode=any", "update", timeout=240)
        plan = guest(*APT, "--simulate", "full-upgrade", timeout=90)
        installs = [line.split()[1] for line in plan.splitlines() if line.startswith("Inst ")]
        removes = [line.split()[1] for line in plan.splitlines() if line.startswith("Remv ")]
        configures = [line.split()[1] for line in plan.splitlines() if line.startswith("Conf ")]
        if not (installs or removes or configures):
            print("No Kali packages are pending.")
            return 0
        if installs:
            print(f"\nPackages to install or upgrade ({len(installs)})\n{textwrap.fill(', '.join(installs), 90)}")
        if removes:
            print(f"\nPackages to remove ({len(removes)})\n{textwrap.fill(', '.join(removes), 90)}")
        if configures and not (installs or removes):
            print(f"\nPackages to configure ({len(configures)})\n{textwrap.fill(', '.join(configures), 90)}")
        if input("\nApply these changes in Kali? [y/N] ").strip().lower() != "y":
            print("Kali update canceled.")
            return 0

        previous = unit_state()
        if upgrade_in_progress(previous):
            tracking = True
            print("A Kali update is running. Reconnecting to monitor...", flush=True)
            monitor_upgrade()
            return 0
        if previous["ActiveState"] == "active":
            guest(SYSTEMCTL, "stop", UNIT)
        elif previous["ActiveState"] == "failed":
            guest(SYSTEMCTL, "reset-failed", UNIT)
        tracking = True
        guest("/usr/bin/systemd-run", f"--unit={UNIT}", "--remain-after-exit",
              "--property=Type=exec", "--setenv=DEBIAN_FRONTEND=noninteractive", "--setenv=LC_ALL=C",
              *APT, "-o", "Dpkg::Options::=--force-confdef", "-o", "Dpkg::Options::=--force-confold",
              "-y", "full-upgrade")
        print("Updating packages in Kali...", flush=True)
        monitor_upgrade()
        return 0
    except (KeyboardInterrupt, EOFError):
        message = ("Monitoring ended. A running APT transaction will continue in Kali."
                   if tracking else "Kali update canceled.")
        print(f"\n{message}")
        return 0
    except (UpdateError, OSError, ValueError) as error:
        print(f"\nCould not update Kali: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
