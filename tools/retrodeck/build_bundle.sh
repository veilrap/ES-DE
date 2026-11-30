#!/bin/bash
# Builds a RetroDECK flatpak bundle from RetroDECK main and its latest components release,
# with the ES-DE binary built from this checkout's HEAD.
# Usage: build_bundle.sh <work dir>
# Needs docker. Output: <work dir>/RetroDECK/out/RetroDECK.flatpak
set -euo pipefail

src=$(git -C "$(dirname "$(readlink -f "$0")")" rev-parse --show-toplevel)
work=$(realpath -m "${1:?usage: $0 <work dir>}")
rev=$(git -C "$src" rev-parse --short HEAD)
mkdir -p "$work/es-de" "$work/home"

# ES-DE builds against Ubuntu 24.04 libraries, matching the libs bundled in RetroDECK's component.
docker build -q -t esde-builder - <<'EOF'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y build-essential git cmake gettext libharfbuzz-dev \
    libicu-dev libsdl2-dev libavcodec-dev libavfilter-dev libavformat-dev libavutil-dev \
    libfreeimage-dev libfreetype6-dev libgit2-dev libcurl4-openssl-dev libpugixml-dev \
    libasound2-dev libgl1-mesa-dev libpoppler-cpp-dev libpipewire-0.3-dev libbluetooth-dev patchelf
EOF
docker build -q -t rd-flatpak-builder - <<'EOF'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y software-properties-common sudo git \
    && add-apt-repository -y ppa:flatpak/stable && apt-get update \
    && apt-get install -y flatpak flatpak-builder p7zip-full xmlstarlet bzip2 curl jq unzip
EOF

echo "== Building ES-DE $rev"
git -C "$src" archive HEAD | tar -x -C "$work/es-de"
docker run --rm -u "$(id -u):$(id -g)" -v "$work/es-de:/es-de" -w /es-de esde-builder \
    bash -c 'cmake -DCMAKE_BUILD_TYPE=Release -DRETRODECK=on . >/dev/null && make -j"$(nproc)" >/dev/null &&
        patchelf --set-rpath "\$ORIGIN/../lib" es-de'

echo "== Fetching RetroDECK main and components"
rd=$work/RetroDECK
[[ -d $rd ]] || git clone -q https://github.com/RetroDECK/RetroDECK "$rd"
git -C "$rd" checkout -q main
git -C "$rd" pull -q --ff-only
# Start clean: the downloader checks each archive against a .sha already in the folder.
[[ -d $rd/components ]] && rm -r "${rd:?}/components"
(cd "$rd" && bash automation_tools/fetch_components.sh --cicd components >/dev/null)
echo "Components release: $(cat "$rd/components/components-version")"

echo "== Swapping bin/es-de into the es-de component"
component=$(mktemp -d -p "$work")
tar -xzf "$rd/components/es-de.tar.gz" -C "$component"
# The component's libs live in ../lib; the shipped binary finds them through its RUNPATH.
runpath() { readelf -d "$1" | sed -n 's/.*RUNPATH.*\[\(.*\)\]/\1/p'; }
if [[ $(runpath "$work/es-de/es-de") != "$(runpath "$component/bin/es-de")" ]]; then
    echo "RUNPATH mismatch: built '$(runpath "$work/es-de/es-de")'," \
        "shipped '$(runpath "$component/bin/es-de")'" >&2
    exit 1
fi
install -m755 "$work/es-de/es-de" "$component/bin/es-de"
echo "$(cat "$component/component_version")+$rev" > "$component/component_version"
tar -czf "$rd/components/es-de.tar.gz" -C "$component" .
sha256sum "$rd/components/es-de.tar.gz" | cut -d' ' -f1 > "$rd/components/es-de.tar.gz.sha"
rm -r "${component:?}"

echo "== Building flatpak"
# Answers: keep build cache, use provided components.
docker run --rm --privileged -u "$(id -u):$(id -g)" -e HOME=/home/builder \
    -v "$work/home:/home/builder" -v "$rd:/work" -w /work rd-flatpak-builder bash -c '
        git config --global --add safe.directory "*"
        printf "N\n4\n" | bash ./retrodeck_builder.sh --force-main \
            --flatpak-builder-args=--disable-rofiles-fuse'

ls -la "$rd/out/RetroDECK.flatpak"
