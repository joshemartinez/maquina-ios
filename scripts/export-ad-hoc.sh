#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${IOS_SIGNING_P12_BASE64:?Configura IOS_SIGNING_P12_BASE64 en los secretos de GitHub}"
: "${IOS_SIGNING_P12_PASSWORD:?Configura IOS_SIGNING_P12_PASSWORD en los secretos de GitHub}"
: "${IOS_PROVISIONING_PROFILE_BASE64:?Configura IOS_PROVISIONING_PROFILE_BASE64 en los secretos de GitHub}"

bundle_id=dev.maquina.mobile
signing=$(mktemp -d "$RUNNER_TEMP/maquina-signing.XXXXXXXX")
keychain="$signing/ios.keychain-db"
keychain_password=$(openssl rand -hex 24)
profile_destination=''
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -f -- "$signing/certificate.p12" "$signing/profile.mobileprovision" "$signing/profile.plist" "$signing/export.plist"
  if [[ -n "$profile_destination" ]]; then rm -f -- "$profile_destination"; fi
}
trap cleanup EXIT

printf '%s' "$IOS_SIGNING_P12_BASE64" | base64 -D -o "$signing/certificate.p12"
printf '%s' "$IOS_PROVISIONING_PROFILE_BASE64" | base64 -D -o "$signing/profile.mobileprovision"
security cms -D -i "$signing/profile.mobileprovision" -o "$signing/profile.plist"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$signing/certificate.p12" -f pkcs12 -k "$keychain" -P "$IOS_SIGNING_P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
unset IOS_SIGNING_P12_BASE64 IOS_SIGNING_P12_PASSWORD IOS_PROVISIONING_PROFILE_BASE64

signing_info=$(python3 - "$signing" "$keychain" "$bundle_id" <<'PY'
import datetime, hashlib, plistlib, re, subprocess, sys, uuid
from pathlib import Path

directory, keychain, bundle_id = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
with (directory / 'profile.plist').open('rb') as file:
    profile = plistlib.load(file)
team, = profile['TeamIdentifier']
entitlements = profile['Entitlements']
if not re.fullmatch(r'[A-Z0-9]{10}', team) or entitlements.get('application-identifier') != f'{team}.{bundle_id}':
    sys.exit('El perfil Ad Hoc debe corresponder a dev.maquina.mobile en el equipo de Apple que lo emitió.')
if not profile.get('ProvisionedDevices') or profile.get('ProvisionsAllDevices') or entitlements.get('get-task-allow'):
    sys.exit('Se requiere un perfil de distribución Ad Hoc con los iPhone registrados.')
if profile['ExpirationDate'].replace(tzinfo=datetime.timezone.utc) <= datetime.datetime.now(datetime.timezone.utc):
    sys.exit('El perfil Ad Hoc de Maquina ha caducado.')
profile_id = str(uuid.UUID(profile['UUID'])).upper()
profile_fingerprints = {hashlib.sha1(certificate).hexdigest().upper() for certificate in profile['DeveloperCertificates']}
keychain_identities = subprocess.check_output(['security', 'find-identity', '-v', '-p', 'codesigning', keychain], text=True)
matched = profile_fingerprints.intersection(re.findall(r'\b[A-F0-9]{40}\b', keychain_identities))
if len(matched) != 1:
    sys.exit('El archivo .p12 debe contener una identidad de firma válida que figure en el perfil Ad Hoc.')
certificate, = matched
with (directory / 'export.plist').open('wb') as file:
    plistlib.dump({'method': 'release-testing', 'destination': 'export', 'teamID': team, 'signingStyle': 'manual',
        'signingCertificate': certificate, 'provisioningProfiles': {bundle_id: profile_id}}, file)
print(team, profile_id, certificate)
PY
)
read -r team profile_id certificate <<< "$signing_info"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles" "$RUNNER_TEMP/release"
profile_destination="$profiles/$profile_id.mobileprovision"
cp "$signing/profile.mobileprovision" "$profile_destination"

xcodebuild -project MaquinaMobile.xcodeproj -scheme MaquinaMobile -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$RUNNER_TEMP/MaquinaMobile.xcarchive" archive \
  CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_IDENTITY="$certificate" PROVISIONING_PROFILE_SPECIFIER="$profile_id"

xcodebuild -exportArchive -archivePath "$RUNNER_TEMP/MaquinaMobile.xcarchive" \
  -exportOptionsPlist "$signing/export.plist" -exportPath "$RUNNER_TEMP/maquina-export"
mv "$RUNNER_TEMP/maquina-export/MaquinaMobile.ipa" "$RUNNER_TEMP/release/Maquina-iOS.ipa"
