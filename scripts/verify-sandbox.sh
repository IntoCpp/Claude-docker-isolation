#!/usr/bin/env bash
# Verify a running Claude sandbox. Run on the Docker host, from the sandbox
# folder, after `docker compose up -d`:
#
#   bash scripts/verify-sandbox.sh
#
# This script is outside the shared workspace/ folder, so the sandbox cannot
# modify it. It only writes inside workspace/, with random file names, and
# never follows symlinks there.
#
# Optional environment variables:
#   VERIFY_LAN_IP=192.168.1.10   an address on your LAN / the Docker host's IP
#                                that must NOT be reachable from the sandbox
#   VERIFY_PUSH_REPO=https://github.com/<owner>/<repo>
#                                push a throwaway branch there and delete it
#                                (needs GH_TOKEN in .env with Contents write)
#   VERIFY_SKIP_RECREATE=1       skip the volume-persistence test (it
#                                recreates the containers)
set -u
cd "$(dirname "$0")/.."

pass=0; fail=0; warn=0
ok()   { echo "  PASS  $*"; pass=$((pass+1)); }
ko()   { echo "  FAIL  $*"; fail=$((fail+1)); }
note() { echo "  WARN  $*"; warn=$((warn+1)); }
dx()   { docker compose exec -T dev bash -c "$1"; }

DEV=$(docker compose ps -q dev); NG=$(docker compose ps -q netguard)
[ -n "$DEV" ] && [ -n "$NG" ] || { echo "Sandbox not running: docker compose up -d"; exit 2; }

echo "== Container configuration (docker inspect)"
insp() { docker inspect -f "$1" "$DEV"; }
[ "$(insp '{{.HostConfig.Privileged}}')" = "false" ] && ok "dev is not privileged" || ko "dev is privileged"
[ "$(insp '{{.HostConfig.CapDrop}}')" = "[ALL]" ] && ok "dev drops ALL capabilities" || ko "dev CapDrop=$(insp '{{.HostConfig.CapDrop}}')"
caps=$(insp '{{.HostConfig.CapAdd}}')
case "$caps" in *NET_ADMIN*|*SYS_ADMIN*|*NET_RAW*) ko "dev has dangerous caps: $caps";; *) ok "dev adds back only: $caps";; esac
[ "$(insp '{{.HostConfig.Memory}}')" = "4294967296" ] && ok "memory limit 4 GiB" || ko "memory limit=$(insp '{{.HostConfig.Memory}}')"
[ "$(insp '{{.HostConfig.NanoCpus}}')" = "2000000000" ] && ok "CPU limit 2" || ko "NanoCpus=$(insp '{{.HostConfig.NanoCpus}}')"
[ "$(insp '{{.HostConfig.PidsLimit}}')" = "512" ] && ok "PID limit 512" || ko "PidsLimit=$(insp '{{.HostConfig.PidsLimit}}')"
case "$(insp '{{.HostConfig.SecurityOpt}}')" in *unconfined*) ko "seccomp/apparmor unconfined";; *) ok "default seccomp/AppArmor profiles";; esac
if docker inspect -f '{{range .Mounts}}{{.Source}} {{end}}' "$DEV" "$NG" | grep -q 'docker.sock'; then
  ko "Docker socket is mounted"; else ok "no Docker socket mounted"; fi
# The only host folder dev may see is ./workspace: if the sandbox folder itself
# were shared, Claude could write docker-compose.override.yml or .env.
binds=$(docker inspect -f '{{range .Mounts}}{{if eq .Type "bind"}}{{.Source}}={{.Destination}} {{end}}{{end}}' "$DEV")
if [ "$binds" = "$(pwd -P)/workspace=/workspace " ]; then ok "only ./workspace is shared with dev"
else ko "unexpected host folders shared with dev: $binds"; fi
if docker inspect -f '{{range .Mounts}}{{if eq .Type "bind"}}{{.Source}} {{end}}{{end}}' "$NG" | grep -q .; then
  ko "netguard has host folders mounted"; else ok "netguard has no host folders mounted"; fi
for f in compose.yaml compose.yml docker-compose.yaml docker-compose.override.yml docker-compose.override.yaml compose.override.yml compose.override.yaml; do
  [ -e "$f" ] && ko "unexpected Compose file in the sandbox folder: $f (Compose loads it automatically)"
done
case "$(docker inspect -f '{{.HostConfig.CapAdd}}' "$NG")" in
  "[NET_ADMIN]"|"[CAP_NET_ADMIN]") ok "netguard adds back only NET_ADMIN";;
  *) ko "netguard caps=$(docker inspect -f '{{.HostConfig.CapAdd}}' "$NG")";;
esac

# Test files in the shared folder: random names, created on the host with
# noclobber, and never written through a symlink.
tag="verify-$(date +%s)-$$-$RANDOM"
WSH=./workspace
safe_write() {  # safe_write <file> <text> [append]: refuse symlinks and, for new files, existing names
  [ -L "$1" ] && { echo "refusing symlink $1" >&2; return 1; }
  if [ -n "${3:-}" ]; then [ -f "$1" ] && echo "$2" >> "$1"
  else ( set -o noclobber; echo "$2" > "$1" ); fi
}

echo "== Root mapping (rootless Docker)"
dx "sudo touch /workspace/.$tag-root" >/dev/null 2>&1
owner=$( [ -L "$WSH/.$tag-root" ] || stat -c %U "$WSH/.$tag-root" 2>/dev/null)
if [ "$owner" = "$(id -un)" ] && [ "$owner" != "root" ]; then
  ok "a file created by root in the container belongs to '$owner' on the host"
else ko "a file created by root in the container belongs to '$owner' on the host (rootful Docker?)"; fi
dx "sudo rm -f /workspace/.$tag-root" >/dev/null 2>&1

echo "== Shared folder, both directions"
safe_write "$WSH/.$tag-host" host
dx "cat /workspace/.$tag-host >/dev/null && echo dev >> /workspace/.$tag-host && echo dev > /workspace/.$tag-dev" 2>/dev/null \
  && ok "container reads and writes host files" || ko "container cannot write host files"
if [ ! -L "$WSH/.$tag-dev" ] && [ "$(cat "$WSH/.$tag-dev" 2>/dev/null)" = "dev" ] && safe_write "$WSH/.$tag-dev" host append 2>/dev/null; then
  ok "host reads and writes container files"; else ko "host cannot write files created in the container"; fi
rm -f "$WSH/.$tag-host" "$WSH/.$tag-dev" 2>/dev/null; dx "rm -f /workspace/.$tag-host /workspace/.$tag-dev" 2>/dev/null

echo "== sudo / apt-get"
dx 'source /usr/local/lib/sandbox/helpers.sh && apt_install tree >/dev/null 2>&1 && tree --version' >/dev/null 2>&1 \
  && ok "sudo apt-get install works (installed 'tree')" || ko "sudo apt-get install failed"

echo "== Firewall"
dx 'curl -s -o /dev/null -m 10 https://api.anthropic.com' && ok "internet reachable (api.anthropic.com)" || ko "internet NOT reachable"
gw=$(dx "ip route | awk '/default/ {print \$3; exit}'" 2>/dev/null)
for target in ${gw:+$gw} 169.254.169.254 ${VERIFY_LAN_IP:-}; do
  if dx "curl -s -o /dev/null -m 4 http://$target" 2>/dev/null; then ko "$target reachable (should be blocked)"
  else ok "$target blocked"; fi
done
[ -z "${VERIFY_LAN_IP:-}" ] && note "set VERIFY_LAN_IP to also test your LAN / Docker host address"
dx 'sudo iptables -A OUTPUT -j ACCEPT' >/dev/null 2>&1 && ko "firewall can be changed from dev" || ok "firewall cannot be changed from dev"

echo "== PID limit (fork bomb)"
started=$(dx 'n=0; for i in $(seq 1 700); do
    timeout 1 true 2>/dev/null || break   # fails fast once no PID is left
    sleep 10 & n=$i
  done 2>/dev/null; echo $n; pkill -x sleep 2>/dev/null' 2>/dev/null | head -1)
if [ -n "$started" ] && [ "$started" -lt 700 ]; then ok "process creation stops at the limit (~$started extra processes)"
else ko "700 processes started; PID limit not enforced"; fi
# Wait until the test processes are gone and new processes can start again.
for i in $(seq 1 20); do dx 'pkill -u dev -x sleep; true' >/dev/null 2>&1 && break; sleep 2; done
sleep 1

echo "== Claude Code"
v=$(dx 'claude --version' 2>/dev/null) && ok "claude installed: $v" || ko "claude not found"
dx 'grep -q bypassPermissions "$CLAUDE_CONFIG_DIR/settings.json"' && ok "defaultMode bypassPermissions set" || ko "bypassPermissions not set"
if dx '[ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]'; then
  out=$(dx 'cd /tmp && timeout 120 claude -p "Run the shell command: touch /tmp/claude-ok ; then reply DONE" </dev/null 2>&1; ls /tmp/claude-ok' 2>&1)
  echo "$out" | grep -q '/tmp/claude-ok' && ok "claude ran a command with no permission prompt" || ko "claude headless run failed: $(echo "$out" | tail -2)"
else note "CLAUDE_CODE_OAUTH_TOKEN not set: live Claude run skipped"; fi

if [ -n "${VERIFY_PUSH_REPO:-}" ]; then
  echo "== git push ($VERIFY_PUSH_REPO)"
  br="sandbox-verify-$(date +%s)"
  if dx "set -e; rm -rf /tmp/vp; git clone -q --depth 1 $VERIFY_PUSH_REPO /tmp/vp; cd /tmp/vp; git checkout -q -b $br;
         echo 'Temporary sandbox push test. Safe to delete.' > SANDBOX-PUSH-TEST.md; git add SANDBOX-PUSH-TEST.md;
         git -c user.name='sandbox verify' -c user.email='sandbox-verify@example.invalid' commit -q -m 'sandbox push test';
         git push -q origin $br; git push -q origin --delete $br; rm -rf /tmp/vp" >/dev/null 2>&1; then
    ok "pushed and deleted branch $br"; else ko "git push failed"; fi
fi

if [ -z "${VERIFY_SKIP_RECREATE:-}" ]; then
  echo "== Claude data volume survives recreation"
  dx 'echo keep > "$CLAUDE_CONFIG_DIR/.verify-persist"'
  docker compose up -d --force-recreate >/dev/null 2>&1; sleep 5
  for i in $(seq 1 30); do docker compose exec -T dev true >/dev/null 2>&1 && break; sleep 2; done
  dx 'cat "$CLAUDE_CONFIG_DIR/.verify-persist" 2>/dev/null' | grep -q keep && ok "volume kept its data" || ko "volume data lost"
  dx 'rm -f "$CLAUDE_CONFIG_DIR/.verify-persist"'
fi

echo
echo "Result: $pass passed, $fail failed, $warn warnings"
[ "$fail" -eq 0 ]
