#!/bin/bash
# Rebuilds ES-DE from this checkout's HEAD, commits it on top of the last RetroDECK build in
# <work dir>/RetroDECK/retrodeck-repo and copies that repo to <ssh host>:retrodeck-repo.
# Needs a previous build_bundle.sh run in <work dir> (docker images, repo, ES-DE build tree).
# Usage: update_es_de.sh <work dir> <ssh host>
# Then on the host: sudo flatpak update --system -y net.retrodeck.retrodeck
set -euo pipefail

src=$(git -C "$(dirname "$(readlink -f "$0")")" rev-parse --show-toplevel)
work=$(realpath "${1:?usage: $0 <work dir> <ssh host>}")
host=${2:?usage: $0 <work dir> <ssh host>}
rev=$(git -C "$src" rev-parse --short HEAD)
repo=$work/RetroDECK/retrodeck-repo
[[ -d $repo/objects ]] || { echo "No repo at $repo; run build_bundle.sh first." >&2; exit 1; }

echo "[1/3] Building ES-DE $rev (only changed files recompile)"
stage=$(mktemp -d -p "$work")
git -C "$src" archive HEAD | tar -x -C "$stage"
# No timestamps: rsync gives changed files a fresh mtime and leaves unchanged ones alone.
rsync -rlc "$stage/" "$work/es-de/"
rm -r "${stage:?}"
docker run --rm -u "$(id -u):$(id -g)" -v "$work/es-de:/es-de" -w /es-de esde-builder \
    bash -c 'cmake -DCMAKE_BUILD_TYPE=Release -DRETRODECK=on . >/dev/null && make -j"$(nproc)" >/dev/null &&
        patchelf --set-rpath "\$ORIGIN/../lib" es-de'

echo "[2/3] Committing es-de into the last RetroDECK build"
docker run --rm -u "$(id -u):$(id -g)" -e rev="$rev" -v "$repo:/repo" -v "$work/es-de/es-de:/es-de:ro" \
    rd-flatpak-builder bash -c '
        set -euo pipefail
        ref=app/net.retrodeck.retrodeck/x86_64/master
        c=files/retrodeck/components/es-de
        parent=$(ostree rev-parse --repo=/repo $ref)
        runpath() { readelf -d "$1" | sed -n "s/.*RUNPATH.*\[\(.*\)\]/\1/p"; }
        shipped=$(mktemp)
        ostree cat --repo=/repo $ref /$c/bin/es-de > "$shipped"
        if [[ $(runpath /es-de) != "$(runpath "$shipped")" ]]; then
            echo "RUNPATH mismatch: built $(runpath /es-de), shipped $(runpath "$shipped")" >&2
            exit 1
        fi
        overlay=$(mktemp -d)
        mkdir -p $overlay/$c/bin
        install -m755 /es-de $overlay/$c/bin/es-de
        echo "$(ostree cat --repo=/repo $ref /$c/component_version | cut -d+ -f1)+$rev" \
            > $overlay/$c/component_version
        chmod 644 $overlay/$c/component_version
        keep=()
        for k in xa.metadata xa.ref xa.installed-size xa.download-size \
            ostree.ref-binding ostree.collection-binding; do
            keep+=(--keep-metadata=$k)
        done
        # A root-owned tar sets ownership on the overlay only; --owner-uid would rewrite
        # every file in the tree (minutes).
        tar -C $overlay --owner=0 --group=0 --numeric-owner -cf $overlay.tar .
        ostree commit --repo=/repo -b $ref --tree=ref=$parent --tree=tar=$overlay.tar \
            "${keep[@]}" -s "ES-DE $rev" >/dev/null
        flatpak build-update-repo --no-update-appstream /repo >/dev/null
        echo "  changed files:"
        ostree diff --repo=/repo $parent $ref | sed "s/^/    /"'

echo "[3/3] Copying repo to $host (only new objects transfer)"
rsync -a --delete "$repo/" "$host:retrodeck-repo/"
echo "Done. On $host: sudo flatpak update --system -y net.retrodeck.retrodeck"
