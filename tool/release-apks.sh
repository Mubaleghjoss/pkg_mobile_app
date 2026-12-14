#!/usr/bin/env bash
set -euo pipefail
name=${1:?expected pkgenerus-N.N.N-C.apk}
[[ $name =~ ^pkgenerus-([0-9]+\.[0-9]+\.[0-9]+)-([1-9][0-9]{0,9})\.apk$ ]]
version=${BASH_REMATCH[1]} code=${BASH_REMATCH[2]}
(( code <= 2100000000 ))
tools=$(find "${ANDROID_SDK_ROOT:-$ANDROID_HOME}/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)
mkdir dist
signer=''
verify() {
  local abi=$1 apk=$2 out=$3 cert info libs expected
  unzip -tqq "$apk"
  cert=$("$tools/apksigner" verify --print-certs "$apk" | grep -E '^Signer #[0-9]+ certificate SHA-256 digest:')
  [[ -n $cert && $cert == "${signer:-$cert}" ]]
  signer=$cert
  info=$("$tools/aapt" dump badging "$apk")
  [[ $info == "package: name='id.pkgenerus.pkgenerus_app' versionCode='$code' versionName='$version'"* ]]
  libs=$(unzip -Z1 "$apk")
  expected=$abi
  if [[ $abi == universal ]]; then expected='arm64-v8a armeabi-v7a x86_64'; fi
  for lib in libapp.so libflutter.so; do
    for arch in $expected; do grep -Fxq "lib/$arch/$lib" <<< "$libs"; done
  done
  if [[ $abi != universal ]] && grep '^lib/' <<< "$libs" | grep -v "^lib/$abi/"; then exit 1; fi
  mkdir -p "$(dirname "$out")"
  cp "$apk" "$out"
  sha256sum "$out" | cut -d' ' -f1 > "$out.sha256"
  stat -c '%s' "$out" > "$out.size"
}
base=build/app/outputs/flutter-apk
flutter build apk --no-pub --release --dart-define=PKG_API_BASE=https://pkgenerus.my.id
verify universal "$base/app-release.apk" "dist/$name"
flutter build apk --no-pub --release --split-per-abi --target-platform=android-arm,android-arm64 --dart-define=PKG_API_BASE=https://pkgenerus.my.id
for abi in arm64-v8a armeabi-v7a; do
  verify "$abi" "$base/app-$abi-release.apk" "dist/$abi/$name"
done
