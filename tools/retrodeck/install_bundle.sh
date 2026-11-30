#!/bin/bash
# Replaces the installed RetroDECK with a local bundle in the same installation (user or system).
# User data (~/retrodeck, ~/.var/app) is kept.
# Usage: install_bundle.sh RetroDECK.flatpak  (run in a local Desktop Mode terminal: SteamOS polkit
# allows flatpak changes only from the active local session, and asks for the password on --bundle)
# RUNTIME overrides the runtime the bundle needs (runtime/runtime-version in the RetroDECK manifest).
# Revert: flatpak uninstall net.retrodeck.retrodeck && flatpak install flathub net.retrodeck.retrodeck
set -euo pipefail

app=net.retrodeck.retrodeck
runtime=${RUNTIME:-org.kde.Platform//6.11}
bundle=${1:?usage: $0 RetroDECK.flatpak}

if flatpak ps --columns=application | grep -qx "$app"; then
    echo "RetroDECK is running; close it first." >&2
    exit 1
fi

scope=--user
flatpak info --system "$app" >/dev/null 2>&1 && scope=--system
echo "Installing into $scope"

# Bundles carry no runtime source, so fetch the runtime from Flathub first.
flatpak install "$scope" -y flathub "$runtime"

if flatpak info "$scope" "$app" >/dev/null 2>&1; then
    flatpak uninstall "$scope" -y "$app"
fi
flatpak install "$scope" -y --bundle "$bundle"
flatpak info "$scope" "$app" | grep -E "Version|Runtime|Commit|Installed"
