import os
import re

LIB_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.dirname(LIB_DIR)

# 1. Write clean, valid ios/Runner/Info.plist
plist_path = os.path.join(ROOT_DIR, "ios", "Runner", "Info.plist")
clean_plist = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://apple.com">
<plist version="1.0">
<dict>
\t<key>CFBundleDevelopmentRegion</key>
\t<string>$(DEVELOPMENT_LANGUAGE)</string>
\t<key>CFBundleDisplayName</key>
\t<string>Palm Vibe</string>
\t<key>CFBundleExecutable</key>
\t<string>$(EXECUTABLE_NAME)</string>
\t<key>CFBundleIdentifier</key>
\t<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
\t<key>CFBundleInfoDictionaryVersion</key>
\t<string>6.0</string>
\t<key>CFBundleName</key>
\t<string>Palm Vibe</string>
\t<key>CFBundlePackageType</key>
\t<string>APPL</string>
\t<key>CFBundleShortVersionString</key>
\t<string>$(FLUTTER_BUILD_NAME)</string>
\t<key>CFBundleSignature</key>
\t<string>????</string>
\t<key>CFBundleVersion</key>
\t<string>$(FLUTTER_BUILD_NUMBER)</string>
\t<key>LSRequiresIPhoneOS</key>
\t<true/>
\t<key>UILaunchStoryboardName</key>
\t<string>LaunchScreen</string>
\t<key>UIMainStoryboardFile</key>
\t<string>Main</string>
\t<key>UISupportedInterfaceOrientations</key>
\t<array>
\t\t<string>UIInterfaceOrientationPortrait</string>
\t\t<string>UIInterfaceOrientationLandscapeLeft</string>
\t\t<string>UIInterfaceOrientationLandscapeRight</string>
\t</array>
\t<key>UISupportedInterfaceOrientations~ipad</key>
\t<array>
\t\t<string>UIInterfaceOrientationPortrait</string>
\t\t<string>UIInterfaceOrientationPortraitUpsideDown</string>
\t\t<string>UIInterfaceOrientationLandscapeLeft</string>
\t\t<string>UIInterfaceOrientationLandscapeRight</string>
\t</array>
\t<key>CADisableMinimumFrameDurationOnPhone</key>
\t<true/>
\t<key>UIApplicationSupportsIndirectInputEvents</key>
\t<true/>
\t<key>NSAppTransportSecurity</key>
\t<dict>
\t\t<key>NSAllowsArbitraryLoads</key>
\t<true/>
\t\t<key>NSAllowsLocalNetworking</key>
\t<true/>
\t</dict>
\t<key>CFBundleURLTypes</key>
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
\t<key>GIDClientID</key>
\t<string>https://googleusercontent.com</string>
\t<key>NSLocalNetworkUsageDescription</key>
\t<string>Palm Vibe needs access to your local network to connect to the media server.</string>
\t<key>NSBonjourServices</key>
\t<array>
\t\t<string>_http._tcp</string>
\t</array>
\t<key>UIFileSharingEnabled</key>
\t<true/>
\t<key>LSSupportsOpeningDocumentsInPlace</key>
\t<true/>
\t<key>UIBackgroundModes</key>
\t<array>
\t\t<string>fetch</string>
\t\t<string>remote-notification</string>
\t\t<string>audio</string>
\t</array>
\t<key>NSPhotoLibraryUsageDescription</key>
\t<string>Palm Vibe needs access to your library to save media files.</string>
\t<key>NSAppleMusicUsageDescription</key>
\t<string>Palm Vibe needs access to play media in the background.</string>
\t<key>NSFaceIDUsageDescription</key>
\t<string>Palm Vibe needs access to Face ID for secure authentication.</string>
\t<key>UIStatusBarHidden</key>
\t<false/>
\t<key>UIViewControllerBasedStatusBarAppearance</key>
\t<false/>
\t<key>ITSAppUsesNonExemptEncryption</key>
\t<false/>
</dict>
</plist>
"""
with open(plist_path, "w", encoding="utf-8") as f:
    f.write(clean_plist)
print("Fixed Info.plist (moved CFBundleURLTypes to root dict and fixed GIDClientID)!")

# 2. Ensure GoogleService-Info.plist is registered in Xcode project.pbxproj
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
        print("Registered GoogleService-Info.plist in project.pbxproj!")
