#!/usr/bin/env bash

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m' # No Color

# Check for root privileges
if [ "$(id -u)" = "0" ]; then
    printf "%bError: This script must not be run as root%b\n" "$RED" "$NC"
    exit 1
fi

# Check if running on Linux
if [ "$(uname)" != "Linux" ]; then
    printf "%bError: This installer only supports Linux systems%b\n" "$RED" "$NC"
    exit 1
fi

# Detect architecture
ARCH=$(uname -m)
case "$ARCH" in
x86_64)
    ARCH="amd64"
    ;;
aarch64)
    ARCH="arm64"
    ;;
*)
    printf "%bError: Unsupported architecture: %s%b\n" "$RED" "$ARCH" "$NC"
    printf "This installer only supports x86_64 (amd64) and aarch64 (arm64) architectures\n"
    exit 1
    ;;
esac

REPO_URL="https://github.com/duxlabs-dev/dux-shell"
ASSET="duxinstall-$ARCH.gz"

# The web redirect has no per-ip quota; api.github.com allows 60 unauthenticated requests per hour per ip
LATEST_VERSION=$(curl -sI "$REPO_URL/releases/latest" | tr -d '\r' | awk 'tolower($1) == "location:" { sub(".*/releases/tag/", "", $2); print $2 }')

if [ -z "$LATEST_VERSION" ]; then
    API_RESPONSE=$(curl -sL https://api.github.com/repos/duxlabs-dev/dux-shell/releases/latest)
    LATEST_VERSION=$(printf "%s" "$API_RESPONSE" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
fi

if [ -z "$LATEST_VERSION" ]; then
    printf "%bError: Could not fetch latest version%b\n" "$RED" "$NC"
    if printf "%s" "$API_RESPONSE" | grep -q "rate limit"; then
        printf "GitHub API rate limit reached for your IP address (60 requests per hour). Wait an hour or install from a different network.\n"
    fi
    exit 1
fi

printf "%bInstalling Duxinstall for %s from %s...%b\n" "$GREEN" "$ARCH" "$LATEST_VERSION" "$NC"

TEMP_DIR=$(mktemp -d)
trap 'cd / && rm -rf "$TEMP_DIR"' EXIT
cd "$TEMP_DIR" || exit 1

RELEASE_URL="$REPO_URL/releases/download/$LATEST_VERSION"
download() {
    rm -f installer.gz expected.sha256
    curl -fL "$RELEASE_URL/$ASSET" -o installer.gz || return 1
    curl -fL "$RELEASE_URL/$ASSET.sha256" -o expected.sha256 || return 1
    EXPECTED_CHECKSUM=$(awk '{print $1}' expected.sha256)
    ACTUAL_CHECKSUM=$(sha256sum installer.gz | awk '{print $1}')
    [ -n "$EXPECTED_CHECKSUM" ] && [ "$EXPECTED_CHECKSUM" = "$ACTUAL_CHECKSUM" ]
}

printf "%bDownloading installer...%b\n" "$GREEN" "$NC"
# CI replaces the installer on the latest release when it changes on master; a retry rides out the swap
if ! download; then
    printf "Retrying in 10 seconds...\n"
    sleep 10
    if ! download; then
        printf "%bError: Could not download or verify the installer%b\n" "$RED" "$NC"
        printf "Expected checksum: %s\n" "$EXPECTED_CHECKSUM"
        printf "Got:               %s\n" "$ACTUAL_CHECKSUM"
        exit 1
    fi
fi

gunzip installer.gz
chmod +x installer
./installer "$@"
