#!/bin/bash

set -euox pipefail

# The commit is what the tag pointed at when it was chosen, so that a moved tag is noticed.
GOPENPGP_VERSION="v2.11.1"
GOPENPGP_COMMIT="a16559623133c5e42e0c28ff6a56c8f31c019e7c"
GOMOBILE_VERSION="v0.0.0-20261210021432-8278c22f72ca"
IOS_DEPLOYMENT_TARGET="27.0"

export GOPATH="$(pwd)/go"
export PATH="$PATH:$GOPATH/bin"

OUTPUT_PATH="go/dist"
CHECKOUT_PATH="go/checkout"
GOPENPGP_PATH="$CHECKOUT_PATH/gopenpgp"

mkdir -p "$OUTPUT_PATH"
mkdir -p "$CHECKOUT_PATH"

rm -rf "$GOPENPGP_PATH"
git clone --depth 1 --branch "$GOPENPGP_VERSION" https://github.com/ProtonMail/gopenpgp.git "$GOPENPGP_PATH"
if [ "$(git -C "$GOPENPGP_PATH" rev-parse HEAD)" != "$GOPENPGP_COMMIT" ]; then
  echo "$GOPENPGP_PATH is not at $GOPENPGP_COMMIT ($GOPENPGP_VERSION)" >&2
  exit 1
fi

pushd "$GOPENPGP_PATH"
mkdir -p dist
go get golang.org/x/mobile/cmd/gomobile@"$GOMOBILE_VERSION"
go get golang.org/x/mobile/cmd/gobind@"$GOMOBILE_VERSION"
go build golang.org/x/mobile/cmd/gomobile
go build golang.org/x/mobile/cmd/gobind
go mod download github.com/ProtonMail/go-crypto
./gomobile init
./gomobile bind -tags mobile -target ios -iosversion "$IOS_DEPLOYMENT_TARGET" -v -x -ldflags="-s -w" -o dist/Gopenpgp.xcframework \
  github.com/ProtonMail/gopenpgp/v2/crypto \
  github.com/ProtonMail/gopenpgp/v2/armor \
  github.com/ProtonMail/gopenpgp/v2/constants \
  github.com/ProtonMail/gopenpgp/v2/models \
  github.com/ProtonMail/gopenpgp/v2/subtle \
  github.com/ProtonMail/gopenpgp/v2/helper
popd

rm -rf "$OUTPUT_PATH/Gopenpgp.xcframework"
cp -r "$GOPENPGP_PATH/dist/Gopenpgp.xcframework" "$OUTPUT_PATH"

