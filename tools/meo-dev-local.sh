#!/usr/bin/env bash
# Zero-cloud-wait local dev builder for MeoArch.
# Clones upstream main directly on this machine, compiles with makepkg using
# meo-repo's PKGBUILD recipes, updates a local [meo-dev-local] pacman repo,
# and upgrades via pacman immediately after `git push` to main.
#
# Usage:
#   bash tools/meo-dev-local.sh meo-desktop
#   bash tools/meo-dev-local.sh meoui-qml meo-desktop
#   bash tools/meo-dev-local.sh --ref my-branch meo-desktop
#   curl -fsSL https://raw.githubusercontent.com/QwQdoge/meo-repo/main/tools/meo-dev-local.sh | bash -s -- meo-desktop
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
  echo "Run this script as your normal user (with sudo), not as root (makepkg refuses root)." >&2
  exit 2
fi

REF=""
SKIP_INSTALL=0
COMPONENTS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --ref)
      REF="${2:?--ref requires a branch or tag}"
      shift 2
      ;;
    --no-install)
      SKIP_INSTALL=1
      shift
      ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      COMPONENTS+=("$1")
      shift
      ;;
  esac
done

if [ "${#COMPONENTS[@]}" -eq 0 ]; then
  echo "Usage: $0 [--ref <branch>] [--no-install] <component> [component...]" >&2
  echo "Supported: meo-desktop meoui-qml meo-icons meo-icon-studio meo-plasma-login-manager meo-settings meo-config-schemas meo-ai meo-repair" >&2
  exit 2
fi

CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/meo-dev"
LOCAL_REPO_DIR="/var/cache/meo-dev/os/x86_64"
REPO_CACHE="$CACHE_ROOT/meo-repo"
BUILD_ROOT="$CACHE_ROOT/build"

# Ensure base build tools exist before cloning meo-repo or building
for cmd in git makepkg repo-add; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Installing missing build prerequisites (base-devel git)..."
    sudo pacman -S --needed --noconfirm base-devel git
    break
  fi
done

# Locate or refresh meo-repo recipes
SCRIPT_PATH="${BASH_SOURCE[0]:-}"
SCRIPT_DIR=""
if [ -n "$SCRIPT_PATH" ] && [ -f "$SCRIPT_PATH" ]; then
  SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_PATH")" 2>/dev/null && pwd -P || true)"
fi
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/../ci/build-dev.sh" ]; then
  MEO_REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
else
  mkdir -p "$CACHE_ROOT"
  if [ -d "$REPO_CACHE/.git" ]; then
    git -C "$REPO_CACHE" fetch --depth 1 origin main
    git -C "$REPO_CACHE" reset --hard origin/main
  else
    git clone --depth 1 --branch main https://github.com/QwQdoge/meo-repo.git "$REPO_CACHE"
  fi
  MEO_REPO_ROOT="$REPO_CACHE"
fi

# Ensure local [meo-dev-local] pacman repo directory exists
sudo install -d -m755 "$LOCAL_REPO_DIR"
sudo chown -R "$(id -u):$(id -g)" "$LOCAL_REPO_DIR"

# Build each requested component from upstream main
BUILT_PKGS=()
for component in "${COMPONENTS[@]}"; do
  run_out="$BUILD_ROOT/${component}-$(date +%s)"
  echo "=== Building $component from upstream@$REF ==="
  bash "$MEO_REPO_ROOT/ci/build-dev.sh" "$component" "$run_out" "$REF"
  for pkg in "$run_out/packages"/*.pkg.tar.*; do
    case "$pkg" in *.sig) continue ;; esac
    cp -f -- "$pkg" "$LOCAL_REPO_DIR/"
    BUILT_PKGS+=("$LOCAL_REPO_DIR/$(basename -- "$pkg")")
  done
  rm -rf -- "$run_out"
done

# Update local pacman repository database
repo-add --remove "$LOCAL_REPO_DIR/meo-dev-local.db.tar.gz" "${BUILT_PKGS[@]}"

# Register [meo-dev-local] in pacman.d (opt-in, highest priority above meo-beta/meo)
LOCAL_CONF="/etc/pacman.d/meo-dev-local.conf"
if [ ! -f "$LOCAL_CONF" ] || grep -q 'SigLevel = Optional' "$LOCAL_CONF"; then
  sudo install -Dm644 /dev/stdin "$LOCAL_CONF" <<'EOF'
[meo-dev-local]
SigLevel = Never
Server = file:///var/cache/meo-dev/os/$arch
EOF
fi
if ! grep -q "$LOCAL_CONF" /etc/pacman.conf; then
  # Insert before meo-channel.conf if present so [meo-dev-local] wins priority
  if grep -q '/etc/pacman.d/meo-channel.conf' /etc/pacman.conf; then
    sudo sed -i "\|/etc/pacman.d/meo-channel.conf|i Include = $LOCAL_CONF" /etc/pacman.conf
  else
    printf '\n# Opt-in local MeoArch dev repository\nInclude = %s\n' "$LOCAL_CONF" | sudo tee -a /etc/pacman.conf >/dev/null
  fi
fi

if [ "$SKIP_INSTALL" -eq 0 ]; then
  echo "=== Syncing [meo-dev-local] and upgrading via pacman -Syu ==="
  sudo pacman -Sy --noconfirm
  sudo pacman -S --needed --noconfirm "${COMPONENTS[@]}"
  echo "=== Done! Updated from upstream@$REF via local [meo-dev-local] ==="
else
  echo "=== Built into $LOCAL_REPO_DIR (run 'sudo pacman -Syu' to install) ==="
fi
