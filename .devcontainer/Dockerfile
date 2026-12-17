# Claude Code sandbox image.
#
# Language-neutral on purpose: no C++/C#/Python/web toolchain is baked in.
# Claude installs what the project needs at runtime (sudo apt-get, ...) and
# records it in .sandbox/setup.sh so a rebuilt container gets it back.

FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8 LC_ALL=C.UTF-8

# Base tools: everything Claude needs to install toolchains later.
# iptables is only used by the netguard service (the dev container has no
# NET_ADMIN capability, so it cannot change the firewall).
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl wget gnupg git openssh-client sudo acl iptables \
      build-essential pkg-config unzip zip xz-utils jq less nano vim-tiny \
      procps iproute2 dnsutils bash-completion tzdata \
 && mkdir -p -m 755 /etc/apt/keyrings \
 && wget -qO /etc/apt/keyrings/githubcli-archive-keyring.gpg \
      https://cli.github.com/packages/githubcli-archive-keyring.gpg \
 && chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends gh \
 && rm -rf /var/lib/apt/lists/*

# Non-root user "dev" (uid 1000) with passwordless sudo.
# Claude Code refuses to skip permission prompts when it runs as root.
RUN (userdel -r ubuntu 2>/dev/null || true) \
 && useradd -m -u 1000 -s /bin/bash dev \
 && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev \
 && chmod 0440 /etc/sudoers.d/dev \
 && git config --system safe.directory '*' \
 && mkdir -p /workspace /home/dev/.claude \
 && chown dev:dev /workspace /home/dev/.claude

USER dev
ENV PATH=/home/dev/.local/bin:$PATH \
    CLAUDE_CONFIG_DIR=/home/dev/.claude

# Claude Code, native installer (installs to ~/.local/bin/claude).
# Note: like most installers, this downloads and runs a script (curl | bash).
RUN curl -fsSL https://claude.ai/install.sh | bash \
 && claude --version

# Sandbox scripts last, so editing them does not re-download Claude Code.
USER root
COPY claude/ /etc/claude-sandbox/
COPY setup-template.sh /etc/claude-sandbox/setup.sh
COPY sandbox-helpers.sh /usr/local/lib/sandbox/helpers.sh
COPY entrypoint.sh netguard.sh /usr/local/bin/
RUN chmod 0755 /usr/local/bin/entrypoint.sh /usr/local/bin/netguard.sh \
 && chmod 0644 /usr/local/lib/sandbox/helpers.sh /etc/claude-sandbox/* \
 && touch /etc/claude-sandbox/IN_SANDBOX

USER dev
WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sleep", "infinity"]
