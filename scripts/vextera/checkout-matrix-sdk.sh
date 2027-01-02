#!/bin/sh
set -eu

# Match the SDK tested with pubspec.lock, even when upstream dev advances.
revision=bf7130d60977cd82a4680fa859208cd9be7679de
mkdir ../matrix-dart-sdk
cd ../matrix-dart-sdk
git init -q
git fetch --depth=1 https://source.extera.xyz/Extera/matrix-dart-sdk.git "$revision"
git checkout --detach "$revision"
