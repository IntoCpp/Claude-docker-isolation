#!/bin/sh
# netguard: sets the firewall of the network namespace that the "dev"
# container joins, then idles. Only this container has NET_ADMIN; "dev" does
# not, so Claude cannot change these rules.
#
# Policy: internet allowed, local/private networks blocked (the Docker host,
# its other services, the LAN, cloud metadata endpoints).
set -eu

BLOCK4="${NETGUARD_BLOCK_IPV4:-10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 100.64.0.0/10}"
BLOCK6="${NETGUARD_BLOCK_IPV6:-fc00::/7 fe80::/10}"

log() { echo "[netguard] $*"; }

apply() { # $1 = iptables | ip6tables, $2 = list of networks
  cmd=$1; nets=$2
  $cmd -F OUTPUT
  $cmd -A OUTPUT -o lo -j ACCEPT
  # Replies to connections that came in (e.g. a published dev-server port).
  $cmd -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null \
    || log "warning: conntrack match unavailable for $cmd"
  for n in $nets; do
    $cmd -A OUTPUT -d "$n" -j REJECT
  done
}

apply iptables "$BLOCK4"
log "IPv4: blocked $BLOCK4"
if apply ip6tables "$BLOCK6" 2>/dev/null; then
  log "IPv6: blocked $BLOCK6"
else
  log "IPv6 not available; skipped"
fi

touch /tmp/netguard.ready
log "ready"
exec sleep infinity
