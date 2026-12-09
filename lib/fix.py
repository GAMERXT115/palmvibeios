import os
import re

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)

IOS_CLIENT_ID = "https://googleusercontent.com"
REVERSED_ID = "com.googleusercontent.apps.384915080709-i7cfop74ipg56lrpi92o64ne0u7bp6n3"

# 1. Add GIDClientID & CFBundleURLTypes to ios/Runner/Info.plist
plist_path = os.path.join(ROOT_DIR, "ios", "Runner", "Info.plist")
if os.path.exists(plist_path):
    with open(plist_path, "r", encoding="utf-8") as f:
        plist = f.read()

    if "<key>GIDClientID</key>" not in plist:
        plist = plist.replace(
            "</dict>\n</plist>",
            f"\t<key>GIDClientID</key>\n\t<string>{IOS_CLIENT_ID}</string>\n</dict>\n</plist>",
            1,
        )
        print("Added GIDClientID to Info.plist!")

    if REVERSED_ID not in plist:
        url_block = f"""\t<key>CFBundleURLTypes</key>
\t<array>
\t\t<dict>
\t\t\t<key>CFBundleTypeRole</key>
\t\t\t<string>Editor</string>
\t\t\t<key>CFBundleURLSchemes</key>
\t\t\t<array>
\t\t\t\t<string>{REVERSED_ID}</string>
\t\t\t</array>
\t\t</dict>
\t</array>
</dict>\n</plist>"""
        plist = plist.replace("</dict>\n</plist>", url_block, 1)
        print("Added CFBundleURLTypes to Info.plist!")

    with open(plist_path, "w", encoding="utf-8") as f:
        f.write(plist)

# 2. Pass clientId explicitly in lib/server_config.dart so iOS never crashes
sc_path = os.path.join(LIB_DIR, "server_config.dart")
if os.path.exists(sc_path):
    with open(sc_path, "r", encoding="utf-8") as f:
        sc = f.read()

    new_sc = re.sub(
        r"GoogleSignIn\s*\(\s*\)",
        f"GoogleSignIn(clientId: '{IOS_CLIENT_ID}', scopes: ['email', 'profile'])",
        sc,
    )
    if new_sc != sc:
        with open(sc_path, "w", encoding="utf-8") as f:
            f.write(new_sc)
        print("Updated GoogleSignIn() with explicit iOS clientId in server_config.dart!")
