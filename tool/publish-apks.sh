#!/usr/bin/env bash
# Run over SSH with a private, uniquely created staging directory under the release root.
set -euo pipefail
cd "$1"
stage=$2 name=$3
[[ $stage =~ ^\.upload-[0-9]+-[0-9]+$ && -d $stage && ! -L $stage ]]
[[ $name =~ ^pkgenerus-[0-9]+\.[0-9]+\.[0-9]+-([1-9][0-9]{0,9})\.apk$ ]]
code=${BASH_REMATCH[1]}
exec 9>.publish.lock
flock -x 9
for old in pkgenerus-*.apk; do
  if [[ $old =~ ^pkgenerus-[0-9]+\.[0-9]+(\.[0-9]+)?[-_]([1-9][0-9]*)\.apk$ ]]; then
    (( code > BASH_REMATCH[2] )) || { printf 'Not a newer versionCode\n' >&2; exit 1; }
  fi
done
for abi in arm64-v8a armeabi-v7a .; do
  [[ ! -L $abi && ! -L $stage/$abi ]]
  apk=$stage/$abi/$name
  [[ -f $apk && -s $apk && ! -L $apk ]]
  [[ $(stat -c '%s' "$apk") == "$(<"$apk.size")" ]]
  [[ $(sha256sum "$apk" | cut -d' ' -f1) == "$(<"$apk.sha256")" ]]
  unzip -tqq "$apk"
  chmod 644 "$apk" "$apk.sha256"
done
# The root APK commits the release for both old and new controllers.
for abi in arm64-v8a armeabi-v7a; do
  mkdir -p "$abi"
  mv -Tf "$stage/$abi/$name.sha256" "$abi/$name.sha256"
  mv -Tf "$stage/$abi/$name" "$abi/$name"
done
mv -T "$stage/$name" "$name"
