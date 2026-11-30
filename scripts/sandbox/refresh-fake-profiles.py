#!/usr/bin/env python3
"""
Upstream's build-system/fake-codesigning profiles carry a fixed ExpirationDate, and rules_apple refuses
expired profiles ("provisioning profile ExpirationDate (...) is in the past"). This copies the fake
codesigning directory and re-signs every profile with fresh dates using the bundled self-signed
identity, exactly as build-system/Make/GenerateProfiles.py does, plus the date bump.

usage (repo root, macOS):
    python3 scripts/sandbox/refresh-fake-profiles.py build-system/fake-codesigning build-system/sandbox-codesigning
"""
import datetime
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', '..', 'build-system', 'Make'))
import GenerateProfiles  # noqa: E402

VALID_DAYS = 365


def run(args, input_bytes=None):
    result = subprocess.run(args, input=input_bytes, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode != 0:
        raise RuntimeError('{} failed ({}): {}'.format(' '.join(args), result.returncode, result.stderr.decode(errors='replace')))
    return result.stdout


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    source, destination = sys.argv[1], sys.argv[2]

    if os.path.exists(destination):
        shutil.rmtree(destination)
    shutil.copytree(source, destination)

    p12_path = os.path.join(destination, 'certs', 'SelfSigned.p12')
    cert_der = run(['openssl', 'x509', '-inform', 'DER', '-in', os.path.join(destination, 'certs', 'Public.cer'), '-outform', 'DER'])
    # Read the CN from the public cert: works with both LibreSSL and OpenSSL 3 (the p12 path needs -legacy).
    subject = run(['openssl', 'x509', '-inform', 'DER', '-in', os.path.join(destination, 'certs', 'Public.cer'), '-noout', '-subject']).decode()
    match = re.search(r'CN\s*=\s*([^,/\n]+)', subject)
    identity = match.group(1).strip() if match else None
    if not identity:
        raise RuntimeError('could not read signing identity from ' + p12_path)
    print('signing identity: ' + identity)

    keychain = GenerateProfiles.setup_temp_keychain(p12_path, '')
    now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0, tzinfo=None)
    expires = now + datetime.timedelta(days=VALID_DAYS)
    try:
        profiles_dir = os.path.join(destination, 'profiles')
        for name in sorted(os.listdir(profiles_dir)):
            if not name.endswith('.mobileprovision'):
                continue
            path = os.path.join(profiles_dir, name)
            plist = plistlib.loads(run(['security', 'cms', '-D', '-i', path]))
            plist['CreationDate'] = now
            plist['ExpirationDate'] = expires
            plist['TimeToLive'] = VALID_DAYS
            plist['DeveloperCertificates'] = [cert_der]
            plist.pop('DER-Encoded-Profile', None)

            with tempfile.NamedTemporaryFile(suffix='.plist', delete=False) as tmp:
                tmp.write(plistlib.dumps(plist))
                tmp_path = tmp.name
            try:
                os.remove(path)
                run(['security', 'cms', '-S', '-k', keychain, '-N', identity, '-i', tmp_path, '-o', path])
            finally:
                os.unlink(tmp_path)

            check = plistlib.loads(run(['security', 'cms', '-D', '-i', path]))
            print('{:36} {}  expires {}'.format(name, check['Entitlements'].get('application-identifier'), check['ExpirationDate']))
    finally:
        GenerateProfiles.cleanup_temp_keychain(keychain)


if __name__ == '__main__':
    main()
