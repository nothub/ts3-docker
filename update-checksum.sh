#!/usr/bin/env bash

# Renovate bumps the versions in the Dockerfile but not the sha256 of their
# tarballs.

set -o errexit
set -o nounset
set -o pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${root}"

tmp="$(mktemp)"
trap 'rm -f "${tmp}"' EXIT

# arg <name> prints the value of a Dockerfile ARG.
arg() {
    local value
    value="$(sed -n "s/^ARG $1=\"\(.*\)\"$/\1/p" Dockerfile)"
    if test -z "${value}"; then
        echo "ARG $1 not found in Dockerfile" >&2
        return 1
    fi
    printf '%s' "${value}"
}

# update <arg> <url> sets the ARG to the sha256 of the file at the url.
update() {
    local checksum
    echo "downloading $2" >&2
    curl --fail --silent --show-error --location --output "${tmp}" "$2"
    checksum="$(sha256sum "${tmp}" | cut -d ' ' -f 1)"
    sed -i "s/^ARG $1=.*/ARG $1=\"${checksum}\"/" Dockerfile
    echo "$1 ${checksum}"
}

version="$(arg VERSION)"
ts3snap_version="$(arg TS3SNAP_VERSION)"

update DOWNLOAD_CHECKSUM "https://files.teamspeak-services.com/releases/server/${version}/teamspeak3-server_linux_amd64-${version}.tar.gz"
update TS3SNAP_CHECKSUM "https://github.com/nothub/ts3snap/releases/download/v${ts3snap_version}/ts3snap_${ts3snap_version}_linux_amd64.tar.gz"
