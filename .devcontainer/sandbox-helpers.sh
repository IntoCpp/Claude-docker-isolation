# Helpers for .sandbox/setup.sh. Source this file:
#   source /usr/local/lib/sandbox/helpers.sh

# apt_install PKG...  Install the apt packages that are missing; no-op when all
# are present, so setup.sh stays fast on every container start.
apt_install() {
  local missing=() p
  for p in "$@"; do
    dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p")
  done
  [ ${#missing[@]} -eq 0 ] && return 0
  echo "apt_install: ${missing[*]}"
  sudo apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
}

# has_cmd NAME  True when NAME is on PATH. Use it to make other installers
# idempotent, e.g.:  has_cmd dotnet || { curl ... | bash ...; }
has_cmd() { command -v "$1" >/dev/null 2>&1; }
