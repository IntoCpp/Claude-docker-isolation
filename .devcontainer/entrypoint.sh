#!/usr/bin/env bash
# Start-up script of the "dev" container. Runs as user "dev" on every start.
set -u

log() { echo "[sandbox] $*"; }

WS=/workspace
CFG="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

# 1. Claude's data volume: make sure it belongs to dev, and seed the sandbox
#    defaults (skip permission prompts, sandbox instructions) on first start.
#    The settings live here, inside the container, and NOT in the project's
#    .claude/settings.json: a project file would also disable prompts for
#    anyone who runs Claude on the host in the same folder.
sudo chown dev:dev "$CFG" 2>/dev/null || true
for f in settings.json CLAUDE.md; do
  if [ ! -e "$CFG/$f" ]; then
    cp "/etc/claude-sandbox/$f" "$CFG/$f" && log "seeded $CFG/$f"
  fi
done

# 2. Shared folder access. When the folder on the host belongs to another uid
#    (rootless Docker, or a host user that is not uid 1000), give both "dev"
#    and the container's root (= the host user under rootless Docker) access
#    through ACLs, so that files stay editable from both sides.
#    Re-applied whenever dev cannot write the folder (a chmod or an archive
#    extraction on the host resets the ACL mask).
if [ "$(stat -c %u "$WS")" != "$(id -u)" ] && [ ! -w "$WS" ]; then
  log "shared folder owned by uid $(stat -c %u "$WS") and not writable by dev; applying ACLs"
  sudo setfacl -R -m u:dev:rwX,d:u:dev:rwX,u:0:rwX,d:u:0:rwX "$WS" 2>/dev/null
  [ -w "$WS" ] \
    || log "warning: could not set ACLs on $WS (filesystem without ACL support?); use 'sudo' or fix ownership on the host"
fi

# 3. Git: identity from .env, and GitHub token as git credential helper.
[ -n "${GIT_USER_NAME:-}" ]  && git config --global user.name  "$GIT_USER_NAME"
[ -n "${GIT_USER_EMAIL:-}" ] && git config --global user.email "$GIT_USER_EMAIL"
if [ -n "${GH_TOKEN:-}" ]; then
  gh auth setup-git >/dev/null 2>&1 && log "git uses GH_TOKEN for github.com" \
    || log "warning: 'gh auth setup-git' failed"
fi

# 4. Re-install the project's toolchain (recorded by Claude in .sandbox/setup.sh).
#    A new project gets an empty template.
if [ ! -e "$WS/.sandbox/setup.sh" ] && [ -w "$WS" ]; then
  # cp keeps the folder's inherited ACL; chmod 664 widens its mask so the
  # host user can edit the file too.
  mkdir -p "$WS/.sandbox" && cp /etc/claude-sandbox/setup.sh "$WS/.sandbox/setup.sh" \
    && chmod 664 "$WS/.sandbox/setup.sh" \
    && log "created .sandbox/setup.sh"
fi
if [ -f "$WS/.sandbox/setup.sh" ]; then
  log "running .sandbox/setup.sh"
  bash "$WS/.sandbox/setup.sh" 2>&1 | sed 's/^/[setup] /' \
    || log "warning: .sandbox/setup.sh failed; see output above (docker compose logs dev)"
fi

[ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && log "note: CLAUDE_CODE_OAUTH_TOKEN is not set; run 'claude' and log in, or set it in .env"
log "ready"
exec "$@"
