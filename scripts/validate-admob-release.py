#!/usr/bin/env python3
"""Reject an archive that cannot serve production AdMob ads. Never print IDs."""

import plistlib
import re
import sys
from pathlib import Path


def validate(archive: Path) -> None:
    apps = list((archive / "Products" / "Applications").glob("*.app"))
    if len(apps) != 1:
        raise ValueError("Expected an archive containing one iOS app")
    with (apps[0] / "Info.plist").open("rb") as source:
        info = plistlib.load(source)
    publisher_ids = []
    for key, separator in (("GADApplicationIdentifier", "~"), ("GADNativeAdUnitID", "/")):
        value = info.get(key, "")
        match = re.fullmatch(r"ca-app-pub-(\d{16})" + re.escape(separator) + r"\d{10}", value)
        if not match or match[1] == "3940256099942544":
            raise ValueError(f"{key} must be a production AdMob ID; check LocalSecrets.xcconfig")
        publisher_ids.append(match[1])
    if len(set(publisher_ids)) != 1:
        raise ValueError("AdMob app and native ad-unit IDs belong to different publishers")
    if not str(info.get("NSUserTrackingUsageDescription", "")).strip():
        raise ValueError("The archive is missing its ATT usage description")
    validate_privacy_manifests(apps[0])


def validate_privacy_manifests(app: Path) -> None:
    """App Store Connect rejects (ITMS-91064) a manifest whose NSPrivacyTracking
    and NSPrivacyTrackingDomains disagree: tracking needs domains, domains need tracking."""
    for manifest in app.rglob("PrivacyInfo.xcprivacy"):
        with manifest.open("rb") as source:
            privacy = plistlib.load(source)
        tracks = privacy.get("NSPrivacyTracking") is True
        has_domains = bool(privacy.get("NSPrivacyTrackingDomains"))
        if tracks != has_domains:
            raise ValueError(
                f"{manifest.relative_to(app)}: NSPrivacyTracking is "
                f"{'true' if tracks else 'false'} but NSPrivacyTrackingDomains is "
                f"{'not ' if has_domains else ''}empty"
            )


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2:
            raise ValueError("Usage: validate-admob-release.py /path/to/App.xcarchive")
        validate(Path(sys.argv[1]))
    except (ValueError, OSError, plistlib.InvalidFileException) as error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(1)
    print("Verified production AdMob app/unit IDs, publisher match, ATT usage text, and privacy manifests.")
