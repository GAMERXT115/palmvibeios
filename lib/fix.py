import os
import re

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)

# 1. Update pubspec.yaml: pin compatible google_sign_in & disable SwiftPM
pubspec_path = os.path.join(ROOT_DIR, "pubspec.yaml")
with open(pubspec_path, "r", encoding="utf-8") as f:
    pubspec = f.read()

pubspec = re.sub(r"google_sign_in:\s*\^?[^\s\n]+", "google_sign_in: 6.1.6", pubspec)

if "enable-swift-package-manager:" not in pubspec:
    pubspec = re.sub(
        r"^flutter:\s*$",
        "flutter:\n  config:\n    enable-swift-package-manager: false",
        pubspec,
        count=1,
        flags=re.MULTILINE,
    )

with open(pubspec_path, "w", encoding="utf-8") as f:
    f.write(pubspec)
print("Updated pubspec.yaml (google_sign_in: 6.1.6 + SwiftPM disabled)!")

# 2. Ensure ios/Podfile sets platform :ios, '13.0'
podfile_path = os.path.join(ROOT_DIR, "ios", "Podfile")
if os.path.exists(podfile_path):
    with open(podfile_path, "r", encoding="utf-8") as f:
        podfile = f.read()
    new_podfile = re.sub(
        r"^#?\s*platform\s+:ios,\s*'[^']+'",
        "platform :ios, '13.0'",
        podfile,
        count=1,
        flags=re.MULTILINE,
    )
    if new_podfile != podfile:
        with open(podfile_path, "w", encoding="utf-8") as f:
            f.write(new_podfile)
        print("Updated ios/Podfile to platform :ios, '13.0'!")
