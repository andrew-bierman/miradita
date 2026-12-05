#!/usr/bin/env python3
"""Capture one Miradita storefront candidate on a dedicated macOS runner."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import signal
import struct
import subprocess
import tarfile
import tempfile
import zlib

BASE = "f94d27afc8f4d5caa2bb5e06828ea1f0db680ff0"
BASELINE_TAR_SHA = "4908aa008982b8ab3258d4a654c88c68e30e0d47eba1ec304b498481224d1d43"
PORTABLE_PROOF_SHA = "f6064cb5a857f1e3df2a3fbcb98722180edae5ee70719fce95368780d96f4c3e"
PROOF_SHA = "fdbe4437604f91143ce6fec09632556ecab1b295fde4590b6bad85df4bbcb382"
IPA_SHA = "77a993cc6d2cdea219fcdf4e56d537f75bf82a4e67244e3b332eb246d5981d"
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-26-5"
MODEL = "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB"
TEST = "MiraditaMobileUITests/MiraditaCleanMobileReleaseUITests/testAccountFreeDemoAndReturn"
ATTACHMENT = "release-mobile-synthetic-demo"
DIMENSIONS = {(2064, 2752), (2048, 2732), (2752, 2064), (2732, 2048)}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def command(*args, timeout=30, cwd=None, env=None):
    with subprocess.Popen(args, cwd=cwd, env=env, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, start_new_session=True) as process:
        try:
            stdout, stderr = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.communicate()
            raise ValueError(f"{args[0]} timed out after {timeout}s") from None
        if process.returncode:
            raise ValueError(f"{args[0]} exited {process.returncode}: {stderr.decode(errors='replace')[-1800:]}")
        return stdout


def safe_file(root, name):
    path = root / name
    require(path.is_relative_to(root) and path.resolve() == path and path.is_file(),
            f"Missing or unsafe evidence path: {name}")
    return path


def prepare(repo, snapshot, proof_path, source, baseline_archive=None):
    data = proof_path.read_bytes()
    require(digest(data) in (PROOF_SHA, PORTABLE_PROOF_SHA), "Preserved release source receipt digest differs")
    proof = json.loads(data)
    require(proof["base"] == BASE, "Release baseline differs")
    manifest = proof["before_manifest"] | proof["after_hashes"]
    require(len(manifest) == 136, "Release source manifest does not have 136 entries")
    if baseline_archive is None:
        tar_data = command("git", "-C", repo, "archive", BASE)
    else:
        tar_data = baseline_archive.read_bytes()
        require(digest(tar_data) == BASELINE_TAR_SHA, "Baseline archive digest differs")
    with tarfile.open(fileobj=io.BytesIO(tar_data)) as archive:
        archive.extractall(source, filter="data")
    for name, expected in manifest.items():
        origin = safe_file(snapshot, name)
        content = origin.read_bytes()
        require(digest(content) == expected, f"Preserved release input mismatch: {name}")
        target = source / name
        require(target.resolve().is_relative_to(source), f"Unsafe source path: {name}")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
    require(all(digest(safe_file(source, name).read_bytes()) == value
                for name, value in manifest.items()), "Prepared source verification failed")


def screenshot_size(data):
    require(len(data) >= 33 and data[:8] == b"\x89PNG\r\n\x1a\n"
            and data[8:16] == b"\x00\x00\x00\x0dIHDR", "Not a PNG with a valid IHDR")
    require(zlib.crc32(data[12:29]) == struct.unpack(">I", data[29:33])[0], "Invalid PNG header CRC")
    size = struct.unpack(">II", data[16:24])
    require(size in DIMENSIONS, f"Native iPad size required, received {size}")
    return size


def verify_test(summary):
    require(tuple(summary.get(key) for key in ("totalTestCount", "passedTests", "failedTests", "skippedTests"))
            == (1, 1, 0, 0), "Expected one passing demo test and no skipped tests")


def select_screenshot(entries):
    names = []
    test_identifier = TEST.split("/", 1)[1]
    for test in entries:
        identifier = test.get("testIdentifier", "")
        if identifier not in (test_identifier, test_identifier + "()"):
            continue
        for item in test.get("attachments", []):
            filename = item["exportedFileName"]
            if item["suggestedHumanReadableName"].startswith(ATTACHMENT + "_") and filename.endswith(".png"):
                require(Path(filename).name == filename, "Unexpected attachment path")
                names.append(filename)
    require(len(names) == 1, "Expected exactly one named synthetic demo PNG")
    return names[0]


def capture(source, scratch):
    def sim(*args, timeout=30):
        return command("xcrun", "simctl", *args, timeout=timeout)

    version = command("xcodebuild", "-version").decode().splitlines()
    require(version == ["Xcode 26.5", "Build version 17F42"], "Select Xcode 26.5 build 17F42")
    runtimes = json.loads(sim("list", "runtimes", "-j"))["runtimes"]
    require(any(r["identifier"] == RUNTIME and r["isAvailable"] and
                any(d["identifier"] == MODEL for d in r.get("supportedDeviceTypes", []))
                for r in runtimes), "Required iOS 26.5/iPad Pro 13-inch runtime unavailable")
    require(command("xcodegen", "--version").decode().strip() == "Version: 2.45.4",
            "XcodeGen 2.45.4 required")
    command("xcodegen", "generate", "--spec", "project.qualification.yml", cwd=source)
    result = scratch / "Demo.xcresult"
    env = dict(os.environ, TEST_RUNNER_MIRADITA_PLATFORM_QUALIFICATION="1")
    # Only the newly created simulator is booted or deleted.
    device = sim("create", f"Miradita Media {scratch.name}", MODEL, RUNTIME).decode().strip()
    try:
        sim("boot", device)
        sim("bootstatus", device, "-b", timeout=180)
        command("xcodebuild", "-project", source / "MiraditaQualification.xcodeproj",
                "-scheme", "MiraditaMobile", "-configuration", "Release",
                "-destination", f"platform=iOS Simulator,id={device}",
                "-derivedDataPath", scratch / "DerivedData",
                "-resultBundlePath", result, "-parallel-testing-enabled", "NO",
                f"-only-testing:{TEST}", "CODE_SIGNING_ALLOWED=NO", "test",
                timeout=480, cwd=source, env=env)
        summary = json.loads(command("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", result))
        verify_test(summary)
        attachments = scratch / "Attachments"
        command("xcrun", "xcresulttool", "export", "attachments", "--path", result,
                "--output-path", attachments)
        chosen = select_screenshot(json.loads((attachments / "manifest.json").read_bytes()))
        png = safe_file(attachments, chosen)
        data = png.read_bytes()
        size = screenshot_size(data)
        # Decode the PNG with Apple's image tool before taking it out of scratch.
        decoded = command("sips", "-g", "pixelWidth", "-g", "pixelHeight", png).decode()
        require(f"pixelWidth: {size[0]}" in decoded and f"pixelHeight: {size[1]}" in decoded,
                "Image decoder dimensions differ")
    finally:
        try:
            sim("shutdown", device)
        finally:
            sim("delete", device)
    return data, size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    base_input = parser.add_mutually_exclusive_group(required=True)
    base_input.add_argument("--repo", type=Path)
    base_input.add_argument("--baseline-archive", type=Path)
    parser.add_argument("--snapshot", required=True, type=Path)
    parser.add_argument("--proof", required=True, type=Path)
    parser.add_argument("--scratch-parent", required=True, type=Path)
    parser.add_argument("--output", type=Path)
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--verify-inputs", action="store_true")
    modes.add_argument("--isolated-runner", action="store_true")
    args = parser.parse_args()
    if args.isolated_runner:
        require(args.output is not None and not args.output.exists(), "Provide a new output directory")
    with tempfile.TemporaryDirectory(prefix="miradita-ipad-", dir=args.scratch_parent) as temp:
        scratch = Path(temp).resolve()
        source = scratch / "Source"
        source.mkdir()
        prepare(args.repo, args.snapshot.resolve(), args.proof.resolve(), source,
                args.baseline_archive)
        if args.verify_inputs:
            print("Verified baseline and all 136 build-4 release source inputs.")
            return
        data, size = capture(source, scratch)
        args.output.mkdir()
        try:
            (args.output / "Miradita-iPad-Demo.png").write_bytes(data)
            receipt = {"base": BASE, "release_source_receipt_sha256": PROOF_SHA,
                       "signed_build_4_ipa_sha256_reference": IPA_SHA, "release_manifest_files": 136,
                       "scenario": TEST, "runtime": RUNTIME, "model": MODEL, "pixels": size,
                       "png_sha256": digest(data), "store_slot": "APP_IPAD_PRO_3GEN_129",
                       "manual_visual_privacy_review_required": True}
            (args.output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
        except BaseException:
            shutil.rmtree(args.output)
            raise


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        raise SystemExit(str(error)) from None
