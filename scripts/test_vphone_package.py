#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the built vphone .deb without installing or running its contents."""

import argparse
import io
import plistlib
import tarfile
from pathlib import Path, PurePosixPath

from build_sileo_repo import (
    extract_control_text,
    parse_ar_members,
    parse_control_fields,
)


def checked_members(archive):
    members = {}
    for member in archive.getmembers():
        path = PurePosixPath(member.name)
        assert not path.is_absolute() and ".." not in path.parts, member.name
        name = str(path)
        assert name not in members, f"duplicate archive path: {name}"
        assert member.uid == member.gid == 0, f"not root-owned: {name}"
        assert member.isdir() or member.isfile(), f"unexpected file type: {name}"
        members[name] = member
    return members


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    deb_bytes = args.deb.read_bytes()
    ar = parse_ar_members(deb_bytes)
    assert ar["debian-binary"] == b"2.0\n"
    fields = dict(parse_control_fields(extract_control_text(deb_bytes)))
    source_fields = dict(parse_control_fields((root / "DEBIAN/control").read_text()))
    assert fields["Package"] == "dev.idroid.ext.appleauth"
    assert fields["Version"] == source_fields["Version"]
    assert fields["Architecture"] == "iphoneos-arm64"
    assert fields["Depends"] == "ellekit"

    data_name = next(name for name in ar if name.startswith("data.tar"))
    with tarfile.open(fileobj=io.BytesIO(ar[data_name]), mode="r:*") as archive:
        members = checked_members(archive)
        assert "var/jb/usr/lib/TweakInject.dylib" not in members
        required = {
            "var/jb/usr/libexec/idroid-anisetted": 0o755,
            "var/jb/usr/libexec/idroid-nacd": 0o755,
            "var/jb/usr/libexec/idroid-auth-selftest": 0o755,
            "var/jb/usr/lib/TweakInject/AuthCompat.dylib": 0o755,
            "var/jb/usr/lib/TweakInject/AuthCompat.plist": 0o644,
            "var/jb/Library/LaunchDaemons/dev.idroid.ext.anisetted.plist": 0o644,
            "var/jb/Library/LaunchDaemons/dev.idroid.ext.nacd.plist": 0o644,
        }
        for name, mode in required.items():
            member = members[name]
            assert member.isfile() and member.size > 0, name
            assert member.mode == mode, f"wrong mode: {name}"
        tmp = members["var/jb/tmp"]
        assert tmp.isdir() and tmp.mode == 0o755

        for daemon, port in (("anisetted", "6969"), ("nacd", "19836")):
            name = f"var/jb/Library/LaunchDaemons/dev.idroid.ext.{daemon}.plist"
            payload = archive.extractfile(members[name]).read()
            assert payload == (root / "pkg" / name).read_bytes(), name
            plist = plistlib.loads(payload)
            assert plist["Label"] == f"dev.idroid.ext.{daemon}"
            assert plist["ProgramArguments"] == [
                f"/var/jb/usr/libexec/idroid-{daemon}",
                "--port", port,
                "--state-dir", "/var/jb/var/db/idroid-auth",
            ]
            assert plist["ProgramArguments"][0].lstrip("/") in members
            assert plist["RunAtLoad"] is True and plist["KeepAlive"] is True
            for key, suffix in (("StandardOutPath", "stdout"), ("StandardErrorPath", "stderr")):
                assert plist[key] == f"/var/jb/tmp/{daemon}-{suffix}.log"
                parent = str(PurePosixPath(plist[key]).parent).lstrip("/")
                assert members[parent].isdir()

        name = "var/jb/usr/lib/TweakInject/AuthCompat.plist"
        payload = archive.extractfile(members[name]).read()
        assert payload == (root / "pkg" / name).read_bytes()
        filters = plistlib.loads(payload)["Filter"]
        assert "com.apple.Preferences" not in filters["Bundles"]
        assert "Preferences" not in filters["Executables"]

    control_name = next(name for name in ar if name.startswith("control.tar"))
    with tarfile.open(fileobj=io.BytesIO(ar[control_name]), mode="r:*") as archive:
        members = checked_members(archive)
        assert members["control"].isfile() and members["control"].mode == 0o644
        for name in ("postinst", "prerm"):
            assert members[name].isfile() and members[name].mode == 0o755, name
            assert archive.extractfile(members[name]).read() == (root / "DEBIAN" / name).read_bytes(), name

    print(f"PASS: {args.deb.name} ({fields['Version']}): metadata, payload, launchd and maintainer scripts")


if __name__ == "__main__":
    main()
