#!/bin/sh
# Xcode Cloud runs this before every build.
# The "Release" workflow makes the App Store build: Pro is left out until it launches
# (see ProAccess.hidden). Every other workflow (the beta builds) keeps Pro.
set -e
if [ "$CI_WORKFLOW" = "Release" ]; then
    PLIST="$CI_PRIMARY_REPOSITORY_PATH/Ghost-Runner-1-0-Info.plist"
    /usr/libexec/PlistBuddy -c "Delete :GRHidePro" "$PLIST" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :GRHidePro bool true" "$PLIST"
    echo "Release build: Pro hidden"
fi
