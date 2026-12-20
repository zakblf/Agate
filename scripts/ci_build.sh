#!/bin/bash
# Builds one scheme of Agate.xcodeproj without signing, for CI: prints
# only the errors and deprecation warnings, and fails unless the build
# succeeded. Usage: scripts/ci_build.sh <scheme> <destination>
set -o pipefail
scheme="$1"
destination="$2"
log="build-$scheme.log"
xcodebuild build \
  -project Agate.xcodeproj -scheme "$scheme" \
  -destination "$destination" \
  -skipPackagePluginValidation \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  | tee "$log" | grep -E "error:|warning: .*deprecated|BUILD (SUCCEEDED|FAILED)" || true
grep -q "BUILD SUCCEEDED" "$log"
