#!/usr/bin/env bash
# Installs changelog-rebuild-custom and changelog-rebuild-semver onto your PATH.
# Usage: ./install.sh [install-dir]   (default: /usr/local/bin)
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
INSTALL_DIR="${1:-/usr/local/bin}"
TOOLS=(changelog-rebuild-custom changelog-rebuild-semver)

if [[ ! -d "$INSTALL_DIR" ]]; then
	echo "install.sh: $INSTALL_DIR does not exist" >&2
	exit 1
fi

SUDO=""
if [[ ! -w "$INSTALL_DIR" ]]; then
	SUDO="sudo"
fi

for tool in "${TOOLS[@]}"; do
	src="$SCRIPT_DIR/$tool"
	if [[ ! -f "$src" ]]; then
		echo "install.sh: $src not found" >&2
		exit 1
	fi
	$SUDO cp "$src" "$INSTALL_DIR/$tool"
	$SUDO chmod 755 "$INSTALL_DIR/$tool"
	echo "installed $INSTALL_DIR/$tool"
done

echo
echo "Done. Try:"
echo "  changelog-rebuild-custom --help"
echo "  changelog-rebuild-semver --help"
