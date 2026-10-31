import os

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)
PLIST = os.path.join(ROOT_DIR, "ios", "Runner", "Info.plist")

with open(PLIST, "r", encoding="utf-8") as f:
    text = f.read()

url_scheme_block = """\t<key>CFBundleURLTypes</key>
\t<array>
\t\t<dict>
\t\t\t<key>CFBundleTypeRole</key>
\t\t\t<string>Editor</string>
\t\t\t<key>CFBundleURLSchemes</key>
\t\t\t<array>
\t\t\t\t<string>com.googleusercontent.apps.384915080709-i7cfop74ipg56lrpi92o64ne0u7bp6n3</string>
\t\t\t</array>
\t\t</dict>
\t</array>
</dict>"""

if "com.googleusercontent.apps.384915080709-i7cfop74ipg56lrpi92o64ne0u7bp6n3" not in text:
    text = text.replace("</dict>", url_scheme_block, 1)
    with open(PLIST, "w", encoding="utf-8") as f:
        f.write(text)
    print("Added Google Sign-In URL scheme to ios/Runner/Info.plist!")
else:
    print("Info.plist already has the Google Sign-In URL scheme.")
