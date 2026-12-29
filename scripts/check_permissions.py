#!/usr/bin/env python3
"""Verify that the privileged permissions of the FaceUnlock priv-app are
covered by the XML files installed with the module.

Usage: check_permissions.py <AndroidManifest.xml> <xml-dir>

Every permission in REQUIRED_PERMISSIONS must appear in at least one XML
file under <xml-dir> (privapp-permissions entries, default-permissions
exceptions, or feature declarations). Other manifest permissions are
reported for information only.

Exit status is 1 when a required permission is not covered.
"""
import os
import sys
import xml.etree.ElementTree as ET

ANDROID = "{http://schemas.android.com/apk/res/android}"

REQUIRED_PERMISSIONS = {
    "android.permission.CAMERA",
    "android.permission.SYSTEM_CAMERA",
    "android.permission.WRITE_SECURE_SETTINGS",
    "android.permission.MANAGE_BIOMETRIC",
    "android.permission.USE_BIOMETRIC_INTERNAL",
    "android.permission.SCHEDULE_EXACT_ALARM",
}


def manifest_permissions(path):
    tree = ET.parse(path)
    return {
        el.get(ANDROID + "name")
        for el in tree.iter("uses-permission")
        if el.get(ANDROID + "name")
    }


def xml_names(xdir):
    names = set()
    for fn in sorted(os.listdir(xdir)):
        if not fn.endswith(".xml"):
            continue
        tree = ET.parse(os.path.join(xdir, fn))
        for el in tree.iter():
            for attr in ("name", ANDROID + "name"):
                value = el.get(attr)
                if value:
                    names.add(value)
    return names


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    requested = manifest_permissions(sys.argv[1])
    covered = xml_names(sys.argv[2])

    missing = sorted(p for p in REQUIRED_PERMISSIONS if p not in covered)
    for perm in sorted(REQUIRED_PERMISSIONS):
        print(f"  {'ok' if perm in covered else 'MISSING'}: {perm}")
    for perm in sorted(requested - REQUIRED_PERMISSIONS):
        print(f"  info (normal permission): {perm}")

    if missing:
        print(f"FAIL: {len(missing)} required permission(s) not covered by any XML")
        return 1
    print("OK: all required priv-app permissions are covered")
    return 0


if __name__ == "__main__":
    sys.exit(main())
