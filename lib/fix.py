import os
import re

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)

# 1. Fix pubspec.yaml
pubspec_path = os.path.join(ROOT_DIR, "pubspec.yaml")
with open(pubspec_path, "r", encoding="utf-8") as f:
    pubspec = f.read()

pubspec = re.sub(r"google_sign_in:\s*\^?[^\s\n]+", "google_sign_in: 6.1.6", pubspec)
if "google_sign_in_ios:" not in pubspec:
    pubspec = pubspec.replace("google_sign_in: 6.1.6", "google_sign_in: 6.1.6\n  google_sign_in_ios: 5.7.1")

if "enable-swift-package-manager:" not in pubspec:
    pubspec = pubspec.replace(
        "flutter:\n  uses-material-design: true",
        "flutter:\n  config:\n    enable-swift-package-manager: false\n  uses-material-design: true",
        1,
    )

with open(pubspec_path, "w", encoding="utf-8") as f:
    f.write(pubspec)
print("Updated pubspec.yaml!")

# 2. Force-disable SwiftPM in .github/workflows/ios.yml
ios_wf = os.path.join(ROOT_DIR, ".github", "workflows", "ios.yml")
if os.path.exists(ios_wf):
    with open(ios_wf, "r", encoding="utf-8") as f:
        wf = f.read()
    if "--no-enable-swift-package-manager" not in wf and "flutter build ios" in wf:
        wf = wf.replace(
            "flutter build ios",
            "flutter config --no-enable-swift-package-manager\n          flutter build ios",
            1,
        )
        with open(ios_wf, "w", encoding="utf-8") as f:
            f.write(wf)
        print("Added --no-enable-swift-package-manager to ios.yml!")
