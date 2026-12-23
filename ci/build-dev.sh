#!/usr/bin/env bash
# Fast opt-in [meo-dev] builder: clones upstream main directly without
# release manifests or slow smoke gates so `git push` -> `pacman -Syu` works.
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
component="${1:?component name is required}"
output="$(realpath -m -- "${2:?output directory is required}")"
ref="${3:-}"

mkdir -p "$output/contexts" "$output/packages"
cp -- /etc/makepkg.conf "$output/makepkg.conf"
printf '\nOPTIONS+=(\x27!debug\x27)\n' >>"$output/makepkg.conf"

upstream_repo=""
default_ref="main"
case "$component" in
  meo-desktop|meo-icons|meo-icon-studio) upstream_repo="QwQdoge/meo-kde" ;;
  meoui-qml) upstream_repo="QwQdoge/MeoUI" ;;
  meo-plasma-login-manager) upstream_repo="QwQdoge/meo-login-manager"; default_ref="meo/6.7" ;;
  meo-settings) upstream_repo="QwQdoge/MeoSettings" ;;
  meo-config-schemas) upstream_repo="QwQdoge/meo-config-schemas" ;;
  meo-ai) upstream_repo="QwQdoge/meo-ai" ;;
  meo-repair) upstream_repo="QwQdoge/MeoArch-os-workspace" ;;
  meo-channel-dev) upstream_repo="" ;;
  *)
    echo "Unsupported dev component: $component" >&2
    exit 2
    ;;
esac
[ -n "$ref" ] || ref="$default_ref"

context="$output/contexts/$component"
rm -rf -- "$context"
cp -a -- "$repo_root/packages/$component" "$context"

makepkg_extra=()
if [ -n "$upstream_repo" ]; then
  mkdir -p "$context/src"
  # Mirror local recipe source files (e.g. meo-session.conf) into src/ since
  # makepkg --noextract skips populating $srcdir from local source=() entries.
  for local_item in "$context"/*; do
    base_item="$(basename -- "$local_item")"
    case "$base_item" in PKGBUILD|src|pkg|*.install) continue ;; esac
    ln -sf "$local_item" "$context/src/$base_item"
  done
  git clone --depth 1 --branch "$ref" "https://github.com/$upstream_repo.git" "$context/src/source"
  commit_ts="$(git -C "$context/src/source" log -1 --format=%ct)"
  short_sha="$(git -C "$context/src/source" rev-parse --short=7 HEAD)"
  base_pkgver="$(awk -F= '/^pkgver=/{print $2; exit}' "$context/PKGBUILD" | tr -d "'\"")"
  dev_pkgver="${base_pkgver}.dev.${commit_ts}.${short_sha}"
  sed -i -E "s|^pkgver=.*|pkgver=${dev_pkgver}|" "$context/PKGBUILD"
  sed -i -E "s|^pkgrel=.*|pkgrel=1|" "$context/PKGBUILD"
  export MEO_BUILD_PARALLEL_LEVEL="${MEO_BUILD_PARALLEL_LEVEL:-$(nproc)}"
  makepkg_extra+=(--noextract)
  echo "Building $component from $upstream_repo@$ref ($short_sha) as pkgver=$dev_pkgver"
else
  echo "Building local control package $component"
fi

(
  cd "$context"
  makepkg --config "$output/makepkg.conf" --syncdeps --noconfirm --needed "${makepkg_extra[@]}"
)

built=()
while IFS= read -r package_file; do built+=("$package_file"); done < <(
  cd "$context"
  makepkg --config "$output/makepkg.conf" --packagelist
)
[ "${#built[@]}" -gt 0 ] || { echo "No package produced for $component" >&2; exit 3; }
for package_file in "${built[@]}"; do
  [ -f "$package_file" ] || { echo "Expected package output is missing: $package_file" >&2; exit 3; }
  cp -- "$package_file" "$output/packages/"
done
ls -lh "$output/packages/"
