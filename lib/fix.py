import os

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)
PUBSPEC = os.path.join(ROOT_DIR, "pubspec.yaml")

with open(PUBSPEC, "r", encoding="utf-8") as f:
    text = f.read()

if "enable-swift-package-manager:" not in text:
    text = text.replace(
        "flutter:\n  uses-material-design: true",
        "flutter:\n  config:\n    enable-swift-package-manager: false\n  uses-material-design: true",
        1,
    )
    with open(PUBSPEC, "w", encoding="utf-8") as f:
        f.write(text)
    print("Disabled SwiftPM in pubspec.yaml to fix duplicate symbols!")
else:
    print("pubspec.yaml already has enable-swift-package-manager configured.")
