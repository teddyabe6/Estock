#!/bin/sh
# One server's own phone app, made from the one GitHub builds for everybody.
# Run by ../app.sh, in a container of its own.
#
#   SERVER    the API the app talks to: https://suqe.et/api/v1
#   APP       suqe, or suqe-owner: the owner's app, which reads the bank's
#             messages. Both get the same key, so that a phone takes one over
#             the other.
#   /key      this server's key for the app; made here the first time
#   /work     APP-unsigned.apk goes in, APP.apk comes out
#
# KEEP_X86=1 leaves in the code for a computer's processor, for an emulator.
# What was done is said in a line or two; what the tools say goes to stderr.
set -eu
umask 077
app="${APP:-suqe}"
key=/key/suqe-release.jks

if [ ! -f "$key" ]; then
  # Once and for all: a phone takes an update only from the key its app was
  # signed with first. Good for thirty years; nobody has to remember the
  # password, which is kept beside it in the form Gradle reads too.
  STOREPASS="$(head -c 24 /dev/urandom | base64 | tr '+/' '-_')"
  export STOREPASS
  rm -f /key/new.jks
  keytool -genkeypair -keystore /key/new.jks -storetype PKCS12 -storepass:env STOREPASS \
    -alias suqe -keyalg RSA -keysize 4096 -validity 10950 -dname "CN=Suqe" >&2
  printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=suqe\nstoreFile=suqe-release.jks\n' \
    "$STOREPASS" "$STOREPASS" > /key/new.properties
  mv /key/new.properties /key/key.properties
  mv /key/new.jks "$key"
  echo "Made the key the app is signed with."
fi
KEYPASS="$(sed -n 's/^storePassword=//p' /key/key.properties)"
export KEYPASS

cd "$(mktemp -d)"
cp "/work/$app-unsigned.apk" app.apk

# Whose app it is: see mobile/lib/core/server_address.dart.
place=assets/flutter_assets/assets/server.txt
if ! unzip -l app.apk "$place" > /dev/null; then
  echo "This app was built before one could be given a server." >&2
  exit 1
fi
mkdir -p "$(dirname "$place")"
printf '%s\n' "$SERVER" > "$place"
zip -q -X app.apk "$place"

# Phones have ARM processors. The rest is a third of the download.
if [ -z "${KEEP_X86:-}" ]; then zip -q -d app.apk 'lib/x86_64/*' 'lib/x86/*' >&2; fi

zipalign -p 4 app.apk aligned.apk
rm -f "/work/$app.apk"
apksigner sign --ks "$key" --ks-key-alias suqe --ks-pass env:KEYPASS --key-pass env:KEYPASS \
  --v4-signing-enabled false --out "/work/$app.apk" aligned.apk

# As a phone would look at it before installing it.
zipalign -c -p 4 "/work/$app.apk" >&2
apksigner verify --print-certs "/work/$app.apk" >&2
[ "$(unzip -p "/work/$app.apk" "$place")" = "$SERVER" ]
echo "Signed $app.apk for $SERVER."
