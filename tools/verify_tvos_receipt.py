"""Validate a sanitized tvOS status snapshot without contacting Apple."""
import argparse
from datetime import date
import json
from pathlib import Path
import re


def validate(record):
    outcomes = {
        "internalInstall": {"pending", "passed", "failed"},
        "internalLaunch": {"pending", "passed", "failed"},
        "betaReview": {"pending", "in-review", "approved", "rejected", "not-required"},
        "appReview": {"pending", "in-review", "approved", "rejected"},
        "manualRelease": {"pending", "held", "released"},
    }
    if not isinstance(record, dict) or set(record) != {"version", "build", "observed", *outcomes}:
        raise ValueError("Use exactly the sanitized receipt fields")
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", record["version"]) or not re.fullmatch(r"[1-9][0-9]*", record["build"]):
        raise ValueError("Supply a version and positive build number")
    if date.fromisoformat(record["observed"]).isoformat() != record["observed"]:
        raise ValueError("Use YYYY-MM-DD")
    for key, choices in outcomes.items():
        if record[key] not in choices:
            raise ValueError(f"Unexpected status for {key}")
    if record["internalLaunch"] != "pending" and record["internalInstall"] != "passed":
        raise ValueError("Launch evidence requires installation")
    if record["manualRelease"] == "released" and (
        record["appReview"] != "approved" or record["internalLaunch"] != "passed"
    ):
        raise ValueError("Check App Review and internal launch before recording release")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("receipt", type=Path)
    try:
        validate(json.loads(parser.parse_args().receipt.read_text()))
    except (OSError, ValueError, TypeError):
        parser.exit(1, "Invalid receipt. Check the template fields and release prerequisites.\n")
    print("Receipt format is valid. Verify each status independently with the Apple operator.")
