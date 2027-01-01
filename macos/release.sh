#!/bin/zsh
# Makes the four files of a release in dist/release. It publishes nothing.
# Needs the two secrets in the login keychain: "Joindow signing keychain" opens the one with the certificate,
# and "Joindow update key" signs updates. Without that key, Joindow refuses an update.
set -e
cd "${0:A:h}"
keys=~/Library/Keychains/joindow-release.keychain-db
print -r -- "unlock-keychain -p $(security find-generic-password -s 'Joindow signing keychain' -w) $keys" | security -i > /dev/null
export JOINDOW_SIGN_KEYCHAIN=$keys JOINDOW_SIGN_ID=$(security find-identity -p codesigning $keys | awk '/"Joindow Release"/ { print $2; exit }')
[[ -n "$JOINDOW_SIGN_ID" ]] || { echo "the certificate is missing"; exit 1 }
./build.sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist) out=dist/release
rm -rf $out; mkdir -p $out/disk
ditto -c -k --keepParent dist/Joindow.app $out/Joindow.zip
security find-generic-password -s "Joindow update key" -w | swift sign-update.swift $version $out/Joindow.zip > $out/Joindow.zip.sig
cp -R dist/Joindow.app $out/disk/; ln -s /Applications $out/disk/Applications
hdiutil create -quiet -volname Joindow -srcfolder $out/disk -fs HFS+ -format UDZO -ov $out/Joindow.dmg; rm -rf $out/disk
(cd $out; shasum -a 256 Joindow.dmg Joindow.zip > SHA256SUMS)
codesign --verify --strict dist/Joindow.app; codesign -d -r- dist/Joindow.app 2>/dev/null
echo "Joindow $version:"; ls -l $out
