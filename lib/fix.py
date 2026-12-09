import os
import re

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)

IOS_CLIENT_ID = "https://googleusercontent.com"
REVERSED_ID = "com.googleusercontent.apps.384915080709-i7cfop74ipg56lrpi92o64ne0u7bp6n3"

# 1. Ensure Info.plist has BOTH GIDClientID and CFBundleURLSchemes
plist_path = os.path.join(ROOT_DIR, "ios", "Runner", "Info.plist")
with open(plist_path, "r", encoding="utf-8") as f:
    plist = f.read()

if "<key>GIDClientID</key>" not in plist:
    plist = re.sub(
        r"</dict>\s*</plist>\s*$",
        f"\t<key>GIDClientID</key>\n\t<string>{IOS_CLIENT_ID}</string>\n</dict>\n</plist>\n",
        plist,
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
</dict>
</plist>
"""
    plist = re.sub(r"</dict>\s*</plist>\s*$", url_block, plist)
    print("Added CFBundleURLSchemes to Info.plist!")

with open(plist_path, "w", encoding="utf-8") as f:
    f.write(plist)

# 2. Register GoogleService-Info.plist in ios/Runner.xcodeproj/project.pbxproj
pbx_path = os.path.join(ROOT_DIR, "ios", "Runner.xcodeproj", "project.pbxproj")
if os.path.exists(pbx_path):
    with open(pbx_path, "r", encoding="utf-8") as f:
        pbx = f.read()

    if "GoogleService-Info.plist" not in pbx:
        file_ref_id = "99A1B2C3D4E5F60718293A4B"
        build_file_id = "99A1B2C3D4E5F60718293A4C"

        pbx = pbx.replace(
            "/* Begin PBXBuildFile section */\n",
            f"/* Begin PBXBuildFile section */\n\t\t{build_file_id} /* GoogleService-Info.plist in Resources */ = {{isa = PBXBuildFile; fileRef = {file_ref_id} /* GoogleService-Info.plist */; }};\n",
            1,
        )
        pbx = pbx.replace(
            "/* Begin PBXFileReference section */\n",
            f"/* Begin PBXFileReference section */\n\t\t{file_ref_id} /* GoogleService-Info.plist */ = {{isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = text.plist.xml; path = \"GoogleService-Info.plist\"; sourceTree = \"<group>\"; }};\n",
            1,
        )
        pbx = re.sub(
            r"(/\* Runner \*/ = \{\s*isa = PBXGroup;\s*children = \(\n)",
            rf"\1\t\t\t\t{file_ref_id} /* GoogleService-Info.plist */,\n",
            pbx,
            count=1,
        )
        pbx = re.sub(
            r"(/\* Resources \*/ = \{\s*isa = PBXResourcesBuildPhase;\s*buildActionMask = 2147483647;\s*files = \(\n)",
            rf"\1\t\t\t\t{build_file_id} /* GoogleService-Info.plist in Resources */,\n",
            pbx,
            count=1,
        )
        with open(pbx_path, "w", encoding="utf-8") as f:
            f.write(pbx)
        print("Registered GoogleService-Info.plist in Xcode project.pbxproj!")
    else:
        print("GoogleService-Info.plist already in project.pbxproj.")

# 3. Ensure server_config.dart passes clientId explicitly to GoogleSignIn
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
        print("Updated GoogleSignIn() in server_config.dart!")
