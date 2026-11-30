#!/bin/bash
# Replaces the installed RetroDECK with a local bundle in the same installation (user or system).
# User data (~/retrodeck, ~/.var/app) is kept.
# Usage: install_bundle.sh RetroDECK.flatpak  (over SSH: ssh -t, for the sudo password prompt)
# RUNTIME overrides the runtime the bundle needs (runtime/runtime-version in the RetroDECK manifest).
# Revert: flatpak uninstall net.retrodeck.retrodeck && flatpak install flathub net.retrodeck.retrodeck
set -euo pipefail

app=net.retrodeck.retrodeck
runtime=${RUNTIME:-org.kde.Platform//6.11}
bundle=${1:?usage: $0 RetroDECK.flatpak}

step_start=$SECONDS
step() {
    echo "  done in $((SECONDS - step_start)) s"
    step_start=$SECONDS
    echo "[$1/4] $2"
}

[[ -f $bundle ]] || { echo "Bundle not found: $bundle" >&2; exit 1; }

if flatpak ps --columns=application | grep -qx "$app"; then
    echo "RetroDECK is running; close it first." >&2
    exit 1
fi

scope=--user
flatpak info --system "$app" >/dev/null 2>&1 && scope=--system

# polkit only skips the password for local sessions, so use sudo for system changes.
fp=(flatpak "$scope")
if [[ $scope == --system && $EUID -ne 0 ]]; then
    fp=(sudo flatpak "$scope")
    sudo -v -p "sudo password for $USER (system-wide flatpak changes): "
fi

echo "Target: $scope installation"
echo "Installed: $(flatpak info "$scope" "$app" 2>/dev/null | sed -n 's/^ *Version: //p' || echo none)"
echo "Bundle:    $bundle ($(du -h "$bundle" | cut -f1))"

echo "[1/4] Checking runtime $runtime"
# Bundles carry no runtime source, so fetch the runtime from Flathub if missing.
if flatpak info "$scope" "$runtime" >/dev/null 2>&1; then
    echo "  already installed"
else
    echo "  downloading from Flathub (about 400 MB)"
    "${fp[@]}" install -y flathub "$runtime"
fi

step 2 "Removing current RetroDECK (user data kept)"
if flatpak info "$scope" "$app" >/dev/null 2>&1; then
    "${fp[@]}" uninstall -y "$app"
else
    echo "  not installed"
fi

step 3 "Installing bundle; flatpak shows no progress while importing, expect 1-3 minutes"
"${fp[@]}" install -y --bundle "$bundle"

step 4 "Verifying"
flatpak info "$scope" "$app" | grep -E "Version|Runtime|Commit|Installed"
echo "  done in $((SECONDS - step_start)) s. RetroDECK is ready."
