import plistlib, os
app = os.path.join("Payload", "Runner.app")
p = plistlib.load(open(os.path.join(app, "Info.plist"), "rb"))
print("GIDClientID:", p.get("GIDClientID"))
print("URL schemes:", [s for t in p.get("CFBundleURLTypes", []) for s in t.get("CFBundleURLSchemes", [])])
print("GoogleService-Info.plist bundled:", os.path.exists(os.path.join(app, "GoogleService-Info.plist")))