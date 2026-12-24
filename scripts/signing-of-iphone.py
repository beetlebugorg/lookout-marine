#!/usr/bin/env python3
"""Finds what signs the app for one iPhone or iPad, in the Mac of a developer:

    signing-of-iphone.py DEVICE BUNDLE-ID

prints the identifier of the device, the identity, and the profile, one on each
line. DEVICE is the name of the device as Xcode shows it. It only reads: it makes
no profile and changes no keychain.
"""
import datetime, glob, hashlib, json, os, plistlib, subprocess, sys, tempfile

device, bundle = sys.argv[1:]
run = lambda *a: subprocess.run(a, capture_output=True, check=True).stdout


def stop(text):
    sys.exit("signing-of-iphone: " + text)


with tempfile.TemporaryDirectory() as t:
    run("xcrun", "devicectl", "list", "devices", "--json-output", t + "/d.json")
    all_devices = json.load(open(t + "/d.json"))["result"]["devices"]
fold = lambda s: (s or "").strip().casefold()
name = lambda d: d.get("deviceProperties", {}).get("name")
found = [d for d in all_devices if fold(name(d)) == fold(device)]
if not found:
    stop("this Mac knows no device %s, only: %s" % (device, ", ".join(filter(None, map(name, all_devices))) or "none"))
udid = found[0]["hardwareProperties"]["udid"]

# The hash of each certificate whose key is in the keychain.
own = {w[1] for w in (l.split() for l in run("security", "find-identity", "-v", "-p", "codesigning").decode().splitlines()) if len(w) > 2 and len(w[1]) == 40}
if not own:
    stop("the keychain has no identity that can sign. Add your Apple account in Xcode, Settings, Accounts")

home = os.path.expanduser("~/Library/")
best = None
for path in glob.glob(home + "Developer/Xcode/UserData/Provisioning Profiles/*.mobileprovision") + glob.glob(home + "MobileDevice/Provisioning Profiles/*.mobileprovision"):
    try:
        p = plistlib.loads(run("security", "cms", "-D", "-i", path))
    except (subprocess.CalledProcessError, plistlib.InvalidFileException):
        continue
    ident = p.get("Entitlements", {}).get("application-identifier", "")
    app = ident.partition(".")[2]
    fits = app == bundle or (app.endswith("*") and bundle.startswith(app[:-1]))
    expires = p.get("ExpirationDate", datetime.datetime.min)
    if not fits or udid not in p.get("ProvisionedDevices", []) or expires < datetime.datetime.now():
        continue
    for cert in p.get("DeveloperCertificates", []):
        sha = hashlib.sha1(cert).hexdigest().upper()
        # A profile of this app goes before one for all apps, then the newest.
        rank = (app == bundle, expires)
        if sha in own and (best is None or rank > best[0]):
            best = (rank, sha, path)
if not best:
    stop(
        "no profile fits %s and %s. Xcode makes one: a new iOS app with this bundle identifier and your team, run one time on the device"
        % (bundle, device)
    )
print(udid, best[1], best[2], sep="\n")
