#!/bin/bash
# Replaces the installed RetroDECK with a local bundle. User data (~/retrodeck, ~/.var/app) is kept.
# Usage: install_bundle.sh RetroDECK.flatpak
# Revert: flatpak uninstall --user net.retrodeck.retrodeck && flatpak install flathub net.retrodeck.retrodeck
set -euo pipefail

app=net.retrodeck.retrodeck
bundle=${1:?usage: $0 RetroDECK.flatpak}

if pgrep -f "$app" >/dev/null; then
    echo "RetroDECK is running; close it first." >&2
    exit 1
fi

for scope in user system; do
    if flatpak info "--$scope" "$app" >/dev/null 2>&1; then
        echo "Removing $scope install (data kept)"
        flatpak uninstall "--$scope" -y "$app"
    fi
done

flatpak install --user -y --noninteractive --bundle "$bundle"
flatpak info --user "$app" | grep -E "Version|Commit|Installed"
