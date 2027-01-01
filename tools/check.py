"""Run the template's Godot and GDScript checks on any desktop platform."""

from __future__ import annotations

import argparse
import hashlib
import io
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import urllib.request
import zipfile


sys.stdout.reconfigure(errors="replace")
sys.stderr.reconfigure(errors="replace")

ROOT = Path(__file__).resolve().parent.parent
TOOL_DIR = ROOT / "build" / "tools"
GDSTYLE_VERSION = "0.3.0"
GDSTYLE_RELEASES = {
    ("Windows", "x86_64"): (
        "gdstyle-x86_64-pc-windows-msvc.zip",
        "eca2f19b5f19b710d0343e5bff3a6b39b0a047ee01a8bd2aaf51f02b24f58cdc",
    ),
    ("Linux", "x86_64"): (
        "gdstyle-x86_64-unknown-linux-gnu.tar.gz",
        "afa1d2c49adfd077cf570c4270c495e3127df324af065d32cdc9218f6d1e110b",
    ),
    ("Darwin", "x86_64"): (
        "gdstyle-x86_64-apple-darwin.tar.gz",
        "190d9b64fdfc5cd9723f0a0c0a64426509dc0cd1d2252b318e88ef2eec868659",
    ),
    ("Darwin", "aarch64"): (
        "gdstyle-aarch64-apple-darwin.tar.gz",
        "4dee311782212fd60a9e3be01c9a52d7f763ccbc0f2eaca202923628b818313e",
    ),
}


def machine_name() -> str:
    machine = platform.machine().lower()
    return {"amd64": "x86_64", "arm64": "aarch64"}.get(machine, machine)


def resolve_executable(value: str | None) -> Path | None:
    if not value:
        return None
    path = Path(value).expanduser()
    if path.is_file():
        return path.resolve()
    found = shutil.which(value)
    return Path(found).resolve() if found else None


def find_godot(override: str | None) -> Path:
    if override:
        found = resolve_executable(override)
        if found:
            return found
        raise RuntimeError(f"Godot executable does not exist: {override}")

    candidates: list[Path] = []
    if platform.system() == "Windows":
        steam_root = os.environ.get("ProgramFiles(x86)")
        if steam_root:
            candidates.append(
                Path(steam_root)
                / "Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
            )
    elif platform.system() == "Darwin":
        candidates.append(Path("/Applications/Godot.app/Contents/MacOS/Godot"))
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    for name in ("godot", "godot4"):
        found = resolve_executable(name)
        if found:
            return found
    raise RuntimeError("Godot was not found. Pass --godot or set GODOT_BIN.")


def find_gdstyle(override: str | None) -> Path:
    if override:
        found = resolve_executable(override)
        if found:
            return found
        raise RuntimeError(f"gdstyle executable does not exist: {override}")

    binary = TOOL_DIR / ("gdstyle.exe" if platform.system() == "Windows" else "gdstyle")
    if binary.is_file():
        return binary

    release = GDSTYLE_RELEASES.get((platform.system(), machine_name()))
    if release is None:
        raise RuntimeError("No pinned gdstyle binary for this platform. Pass --gdstyle.")
    asset, expected_hash = release
    url = f"https://github.com/atelico/gdstyle/releases/download/v{GDSTYLE_VERSION}/{asset}"
    print(f"Downloading gdstyle {GDSTYLE_VERSION} for {platform.system()}...")
    with urllib.request.urlopen(url, timeout=60) as response:
        archive = response.read()
    if hashlib.sha256(archive).hexdigest() != expected_hash:
        raise RuntimeError("gdstyle download checksum did not match the pinned release.")

    member = "gdstyle.exe" if platform.system() == "Windows" else "gdstyle"
    TOOL_DIR.mkdir(parents=True, exist_ok=True)
    if asset.endswith(".zip"):
        with zipfile.ZipFile(io.BytesIO(archive)) as package:
            with package.open(member) as source, binary.open("wb") as target:
                shutil.copyfileobj(source, target)
    else:
        with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as package:
            source = package.extractfile(member)
            if source is None:
                raise RuntimeError("gdstyle binary is missing from release archive.")
            with source, binary.open("wb") as target:
                shutil.copyfileobj(source, target)
    if platform.system() != "Windows":
        binary.chmod(0o755)
    return binary


def run(
    command: list[str], marker: str | None = None, godot: bool = False, timeout: int = 60
) -> str:
    display = " ".join(command)
    print(f"\n$ {display}", flush=True)
    for attempt in range(3):
        try:
            result = subprocess.run(
                command,
                cwd=ROOT,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                encoding="utf-8",
                errors="replace",
                check=False,
                timeout=timeout,
            )
        except subprocess.TimeoutExpired as exc:
            partial = exc.stdout or b""
            if isinstance(partial, bytes):
                partial = partial.decode("utf-8", errors="replace")
            print(partial, flush=True)
            raise RuntimeError(f"Command timed out after {timeout}s: {display}") from exc
        output = result.stdout
        print(output, end="" if output.endswith("\n") else "\n", flush=True)
        if godot and any(
            error in output
            for error in ("SCRIPT ERROR:", "Parse Error:", "Failed loading resource", "Failed to load script")
        ):
            raise RuntimeError(f"Godot reported a script or resource error: {display}")
        if godot and any(
            warning in output
            for warning in ("ObjectDB instances were leaked at exit", "resources still in use at exit")
        ):
            raise RuntimeError(f"Godot reported leaked resources at exit: {display}")
        # Godot 4.7.2 can access-violate on Windows during process shutdown.
        if godot and platform.system() == "Windows" \
                and result.returncode & 0xFFFFFFFF == 0xC0000005 and attempt < 2:
            print(f"Godot shutdown crash; retrying ({attempt + 1}/2).", flush=True)
            continue
        if result.returncode != 0:
            raise RuntimeError(f"Command exited with status {result.returncode}: {display}")
        if marker and marker not in output:
            raise RuntimeError(f"Missing test result marker: {marker}")
        return output.strip()
    raise RuntimeError(f"Godot did not exit cleanly: {display}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN") or os.environ.get("GODOT_PATH"))
    parser.add_argument("--gdstyle", default=os.environ.get("GDSTYLE_BIN") or os.environ.get("GDSTYLE_PATH"))
    args = parser.parse_args()

    run([sys.executable, "-m", "unittest", "discover", "-s", "tests", "-p", "test_check_runner.py"])

    godot = find_godot(args.godot)
    gdstyle = find_gdstyle(args.gdstyle)
    if not run([str(godot), "--version"]).startswith(("4.7.", "4.8.")):
        raise RuntimeError("Weave supports Godot 4.7.x and 4.8.x. Set --godot to a supported executable.")
    if GDSTYLE_VERSION not in run([str(gdstyle), "--version"]):
        raise RuntimeError(f"This template expects gdstyle {GDSTYLE_VERSION}.")

    run([str(gdstyle), "fmt", "--check", "src", "tests", "addons/web_edge_authoring"])
    run([str(gdstyle), "check", "--max-warnings", "0", "src", "tests", "addons/web_edge_authoring"])

    check_dir = ROOT / "build" / "check"
    check_dir.mkdir(parents=True, exist_ok=True)
    base = [str(godot), "--headless", "--disable-crash-handler", "--path", str(ROOT)]
    run(base + ["--import", "--log-file", str(check_dir / "import.log")], godot=True, timeout=300)
    for script, marker in (
        ("resource_smoke", "RESOURCE PASS:"),
        ("smoke", "SMOKE PASS:"),
        ("moth_visual_smoke", "MOTH VISUAL PASS:"),
        ("insect_pickup_smoke", "INSECT PICKUP PASS:"),
        ("weapon_self_hit_smoke", "WEAPON SELF HIT PASS:"),
        ("match_fire_smoke", "MATCH FIRE PASS:"),
        ("forest_smoke", "FOREST PASS:"),
        ("guided_rocket_smoke", "GUIDED ROCKET PASS:"),
        ("guided_replication_smoke", "GUIDED REPLICATION PASS:"),
        ("combat_layout_smoke", "COMBAT LAYOUT PASS:"),
        ("weapon_carry_smoke", "WEAPON CARRY PASS:"),
        ("switchback_smoke", "SWITCHBACK PASS:"),
        ("branch_projectile_colliders_smoke", "BRANCH COLLIDERS PASS:"),
        ("xy_gameplay_smoke", "XY GAMEPLAY PASS:"),
        ("background_layers_smoke", "BACKGROUND LAYERS PASS:"),
        ("spider_rig_smoke", "SPIDER RIG PASS:"),
        ("spider_free_step_smoke", "SPIDER FREE STEP PASS:"),
        ("spider_turning_smoke", "SPIDER TURNING PASS:"),
        ("spider_pose_stability_smoke", "SPIDER POSE STABILITY PASS:"),
        ("spider_leg_reach_smoke", "SPIDER LEG REACH PASS:"),
        ("spider_web_step_smoke", "SPIDER WEB STEP PASS:"),
        ("spider_contact_gait_smoke", "CONTACT GAIT PASS:"),
        ("spider_idle_gait_smoke", "IDLE GAIT PASS:"),
        ("spider_web_gait_motion_smoke", "WEB GAIT MOTION PASS:"),
        ("web_deformation_smoke", "WEB DEFORMATION PASS:"),
        ("web_occupancy_smoke", "WEB OCCUPANCY PASS:"),
        ("web_visibility_smoke", "WEB VISIBILITY PASS:"),
        ("web_shader_field_smoke", "WEB SHADER FIELD PASS:"),
        ("web_support_query_smoke", "WEB SUPPORT QUERY PASS:"),
        ("web_deformation_integration_smoke", "WEB DEFORMATION INTEGRATION PASS:"),
        ("menu_smoke", "MENU PASS:"),
        ("motion_settings_smoke", "MOTION SETTINGS PASS:"),
        ("touch_smoke", "TOUCH PASS:"),
        ("multiplayer/player_command_smoke", "PLAYER COMMAND PASS:"),
        ("multiplayer/transport_smoke", "TRANSPORT PASS:"),
        ("multiplayer/player_simulation_smoke", "PLAYER SIMULATION PASS:"),
        ("multiplayer/command_authority_smoke", "COMMAND AUTHORITY PASS:"),
        ("multiplayer/match_state_smoke", "MATCH STATE PASS:"),
        ("multiplayer/projectile_replication_smoke", "PROJECTILE REPLICATION PASS:"),
        ("wind_selection_smoke", "WIND SELECTION PASS:"),
        ("action_camera_smoke", "ACTION CAMERA PASS:"),
        ("wind_flight_smoke", "WIND FLIGHT PASS:"),
        ("wind_match_smoke", "WIND MATCH PASS:"),
        ("wind_event_smoke", "WIND EVENT PASS:"),
        ("web_catch_smoke", "WEB CATCH PASS:"),
        ("loose_web_threads_smoke", "LOOSE THREADS PASS:"),
        ("web_anchor_authoring_smoke", "WEB ANCHOR AUTHORING PASS:"),
        ("web_edge_authoring_smoke", "WEB EDGE AUTHORING PASS:"),
        ("web_support_performance_smoke", "WEB SUPPORT PERFORMANCE PASS:"),
        ("silk_build_smoke", "SILK BUILD PASS:"),
        ("barricade_smoke", "BARRICADE PASS:"),
        ("inventory_smoke", "INVENTORY PASS:"),
    ):
        run(
            base + ["--script", f"res://tests/{script}.gd", "--log-file", str(check_dir / f"{script.replace('/', '_')}.log")],
            marker=marker,
            godot=True,
            timeout=40,
        )
    run(
        [sys.executable, "tools/check_gd_sync.py", "--godot", str(godot)],
        marker="GD-SYNC PASS:",
        timeout=60,
    )
    run(
        [sys.executable, "tools/check_gd_sync.py", "--godot", str(godot), "--lobby"],
        marker="GD-SYNC PASS:",
        timeout=60,
    )
    run(
        [sys.executable, "tools/check_multiplayer.py", "--godot", str(godot), "--scenario", "turns"],
        marker="MULTIPLAYER PASS:",
        timeout=65,
    )
    run(
        [sys.executable, "tools/check_multiplayer.py", "--godot", str(godot), "--scenario", "combat"],
        marker="MULTIPLAYER PASS:",
        timeout=65,
    )
    run(
        [sys.executable, "tools/check_multiplayer.py", "--godot", str(godot), "--scenario", "silk"],
        marker="MULTIPLAYER PASS:",
        timeout=65,
    )
    run(
        [sys.executable, "tools/check_multiplayer.py", "--godot", str(godot),
         "--scenario", "pickups", "--host-fps", "24", "--guest-fps", "144", "--latency-ms", "60"],
        marker="MULTIPLAYER PASS:",
        timeout=65,
    )
    for scenario in ("guided-host", "guided-guest", "forest", "forest-crawler", "barricade"):
        run(
            [sys.executable, "tools/check_multiplayer.py", "--godot", str(godot),
             "--scenario", scenario, "--host-fps", "24", "--guest-fps", "144", "--latency-ms", "60"],
            marker="MULTIPLAYER PASS:",
            timeout=65,
        )
    run(
        [sys.executable, "tools/check_lobby_errors.py", "--godot", str(godot)],
        marker="LOBBY ERRORS PASS",
        timeout=210,
    )
    for scenario in ("fire", "fire-leave"):
        run(
            [sys.executable, "tools/check_multiplayer.py", "--godot", str(godot),
             "--scenario", scenario, "--host-fps", "24", "--guest-fps", "144", "--latency-ms", "60"],
            marker="MULTIPLAYER PASS:",
            timeout=65,
        )
    print("\nLOCAL CHECKS PASS")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError, KeyError, zipfile.BadZipFile, tarfile.TarError) as exc:
        print(f"CHECKS FAILED: {exc}", file=sys.stderr)
        sys.exit(1)
