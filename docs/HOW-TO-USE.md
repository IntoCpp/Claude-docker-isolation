# How to use the Claude sandbox

This guide takes you from nothing to Claude working in a sandbox on a new project. Allow 15 minutes the first time (mostly the one-time host setup), and 2–5 minutes for each new project afterwards.

Contents:

1. [How it works](#1-how-it-works)
2. [Before you start: checklist](#2-before-you-start-checklist)
3. [One-time host setup](#3-one-time-host-setup)
4. [Credentials](#4-credentials)
5. [Start a new project](#5-start-a-new-project)
6. [Connect: CLI, VS Code, Codespaces](#6-connect-cli-vs-code-codespaces)
7. [Running Claude without permission prompts](#7-running-claude-without-permission-prompts)
8. [First prompts: set up your kind of development](#8-first-prompts-set-up-your-kind-of-development)
9. [When Claude says something is blocked](#9-when-claude-says-something-is-blocked)
10. [Day-to-day commands](#10-day-to-day-commands)
11. [Security: what this protects against, and what it does not](#11-security-what-this-protects-against-and-what-it-does-not)
12. [Verify your sandbox](#12-verify-your-sandbox)
13. [Troubleshooting](#13-troubleshooting)

---

## 1. How it works

```
 your PC ──ssh──▶ Docker host ──▶ ┌──────────── sandbox (one per project) ───────────┐
 (terminal or                      │ netguard   firewall: internet yes, LAN/host no   │
  VS Code)                         │ dev        you + Claude, user "dev" with sudo     │
                                   │            /workspace  = ./workspace (project)   │
                                   │            ~/.claude   = Docker volume           │
                                   └───────────────────────────────────────────────────┘
```

- **One project = one copy of this folder = one sandbox.** Containers and volumes are named after the folder, so projects never mix.
- The `dev` container is where you and Claude work. It has `sudo`, but few Linux capabilities, capped memory, CPU and processes, and no way to reach your local network.
- The `netguard` container only holds the firewall. It is the one place with the `NET_ADMIN` capability, and Claude has no access to it.
- Only the `workspace/` subfolder is shared: files are the same on the host and in `/workspace`. The rest of the folder (`docker-compose.yml`, `.env`, `.devcontainer/`, `scripts/`) stays on the host, out of Claude's reach. This matters: Docker Compose automatically loads `docker-compose.override.yml`, `compose.yaml` and `.env` from that folder, and you run `scripts/` on the host. If Claude could write there, it could loosen its own limits or run code on your machine.

## 2. Before you start: checklist

| Item | Needed for | Notes |
| --- | --- | --- |
| A Linux Docker host (Ubuntu 24.04 recommended), or Docker Desktop on Windows/macOS | everything | Docker Engine 25+ with Compose v2.24+ (`docker compose version`). |
| Rootless Docker for the user who runs the sandboxes | strong isolation on Linux | [Section 3](#3-one-time-host-setup). One-time, needs an admin (sudo) for 3 commands. |
| About 3 GB of free disk space per host, plus your projects | the image | `df -h` |
| SSH access to the Docker host with an alias in `~/.ssh/config` | remote use | Key authentication recommended. |
| A Claude **Pro or Max** subscription | Claude | You create a token once with `claude setup-token` ([section 4](#4-credentials)). |
| A GitHub account and a fine-grained token per project repository | `git push` | **Optional.** |
| VS Code with the **Remote - SSH** and **Dev Containers** extensions | VS Code | **Optional.** |
| Network: the Docker host can reach the internet (HTTPS) | build, Claude, packages | No inbound port is needed: nothing listens on the network. |

## 3. One-time host setup

### 3.1 Install Docker

Follow Docker's official instructions for your distribution (Docker Engine + `docker-compose-plugin` + `docker-ce-rootless-extras`). On Docker Desktop, skip to [section 4](#4-credentials).

### 3.2 Rootless Docker (Linux, recommended)

With rootless Docker, the Docker daemon runs as your ordinary user. "root" inside a container is then **your user on the host, not host root**. If Claude ever escaped the container, it would land as an ordinary user. An existing ("rootful") Docker daemon and its containers are not affected: both can run side by side.

**Once, as an administrator** (replace `<user>` with the account that will run the sandboxes):

```bash
# 1. uidmap provides newuidmap/newgidmap
sudo apt-get update && sudo apt-get install -y uidmap

# 2. Ubuntu 24.04 restricts unprivileged user namespaces with AppArmor;
#    allow only rootlesskit (profile from Docker's rootless documentation)
sudo tee /etc/apparmor.d/usr.bin.rootlesskit > /dev/null <<'EOF'
abi <abi/4.0>,
include <tunables/global>

"/usr/bin/rootlesskit" flags=(unconfined) {
  userns,

  include if exists <local/usr.bin.rootlesskit>
}
EOF
sudo apparmor_parser -r /etc/apparmor.d/usr.bin.rootlesskit

# 3. keep the user's services (the rootless daemon) running after logout
sudo loginctl enable-linger <user>
```

Check that `<user>` has entries in `/etc/subuid` and `/etc/subgid` (`grep <user> /etc/subuid /etc/subgid`). `adduser` creates them by default.

**Then as `<user>` (no sudo):**

```bash
dockerd-rootless-setuptool.sh install
# If a rootful Docker is also installed and you can use it, the tool refuses;
# add --force to install the rootless daemon next to it.

docker context use rootless     # the docker CLI now talks to the rootless daemon
docker info | grep -i rootless  # should list "name=rootless"
```

`docker context use default` switches back to the system-wide daemon at any time.

> **Docker Desktop** (Windows/macOS) and **GitHub Codespaces** already run containers inside a virtual machine: an escape would land in that VM, not on your PC. Rootless mode does not apply there.

### 3.3 SSH alias (remote Docker host)

On your PC, in `~/.ssh/config`:

```
Host docker-host
    HostName <ip-or-name-of-the-docker-host>
    User <user>
    IdentityFile ~/.ssh/<your-key>
```

All commands below use `docker-host`. To use another account later, change `User` here.

## 4. Credentials

All secrets go into the project's `.env` file (copied from `.env.example`). `.env` is git-ignored and is never copied into the image. **Everything in `.env` is visible to Claude** (see [section 11](#11-security-what-this-protects-against-and-what-it-does-not)).

| Variable | What | How to get it |
| --- | --- | --- |
| `CLAUDE_CODE_OAUTH_TOKEN` | Claude login (Pro/Max subscription) | On any machine where you are logged in to Claude Code, run `claude setup-token` and copy the token. It is long-lived; you can revoke it from your Claude account. |
| `GH_TOKEN` | `git push` to GitHub | GitHub → Settings → Developer settings → Fine-grained personal access tokens → *Only select repositories*: **this project's repository only**. Permissions: *Contents: Read and write* (add *Pull requests* if Claude should open PRs). Give it an expiry date. |
| `GIT_USER_NAME`, `GIT_USER_EMAIL` | git commit identity | Your name and e-mail (or the GitHub `noreply` address). |

No token for Claude? Leave it empty, run `claude` in the container and use `/login`. The login is kept in the project's volume.

## 5. Start a new project

On the Docker host (or on your PC with Docker Desktop):

```bash
git clone --depth 1 https://github.com/IntoCpp/Claude-docker-isolation my-project
cd my-project
rm -rf .git                  # the template's history is not your project's
# your project goes in workspace/, in its own git repository:
git clone https://github.com/<you>/<project> workspace   # an existing project
# or: mkdir workspace        # a new one (ask Claude to run `git init` there)
cp .env.example .env
nano .env                    # fill in the tokens (section 4)
docker compose up -d --build # first build: a few minutes
```

You can also use GitHub's **"Use this template"** button (if enabled on the repository) and clone the new repository instead.

The folder has two parts:

| Part | What it is |
| --- | --- |
| `workspace/` | **Your project**, in its own git repository. Claude works and commits here. On first start, `workspace/.sandbox/setup.sh` is created; commit it with the project, so the toolchain follows it to any new sandbox. |
| Everything else (`docker-compose.yml`, `.devcontainer/`, `.env`, `scripts/`, docs) | **The sandbox.** It stays on the host and is never visible inside the container. `/workspace/` is git-ignored here, so you can keep the sandbox folder in its own repository (for example a fork of this template) without mixing in your project. |

## 6. Connect: CLI, VS Code, Codespaces

### 6.1 Command line, Docker on the same machine

```bash
cd my-project
docker compose up -d           # start (add --build after changing .devcontainer/)
docker compose exec dev claude # Claude, prompts off
docker compose exec dev bash   # a shell in the sandbox
```

### 6.2 Command line, remote Docker host

```bash
ssh docker-host
cd ~/my-project
docker compose exec dev claude
```

Alternative from your PC, without opening a shell on the host: `docker context create docker-host --docker "host=ssh://docker-host"` then `docker --context docker-host compose ...`. The compose file must then exist on your PC too. The SSH route above is simpler.

### 6.3 VS Code (local, or remote over SSH)

1. Install the **Remote - SSH** and **Dev Containers** extensions.
2. Remote host: *Remote-SSH: Connect to Host…* → `docker-host`, then *File → Open Folder* → `~/my-project`.
3. Run *Dev Containers: Reopen in Container*. VS Code starts both services from `docker-compose.yml`, so the same limits and firewall apply, and opens `/workspace` as user `dev`.
4. Open a terminal in VS Code and run `claude`, or use the Claude Code extension (installed automatically in the container).

With rootless Docker, VS Code uses the `docker` CLI of the remote user, which follows the current context (`docker context use rootless`, [section 3.2](#32-rootless-docker-linux-recommended)).

### 6.4 GitHub Codespaces

1. Push your copy of the sandbox folder (with `.devcontainer/` and `docker-compose.yml`) to its own GitHub repository.
2. GitHub → Settings → Codespaces → Secrets: add `CLAUDE_CODE_OAUTH_TOKEN` (and optionally `GIT_USER_NAME`, `GIT_USER_EMAIL`) for the repository.
3. Repository → *Code → Codespaces → Create codespace*.
4. In the Codespace terminal, clone your project into `/workspace` (`git clone https://github.com/<you>/<project> /workspace`), or ask Claude to.

Notes:

- Codespaces provides its own GitHub token for the sandbox repository. To push your project from `/workspace`, add `GH_TOKEN` as a Codespaces secret too.
- CPU and memory come from the Codespace machine type. The compose limits still apply inside it.
- If the secrets do not reach the `dev` container, create a `.env` file in the Codespace (it is git-ignored) and rebuild the container.
- **Status: not yet tested.**

## 7. Running Claude without permission prompts

This is the point of the sandbox: Claude never stops to ask before editing a file or running a command.

Two equivalent ways, both already set up:

1. **Plain `claude`.** The container's Claude settings (`~/.claude/settings.json`, from `.devcontainer/claude/settings.json`) contain:

   ```json
   { "permissions": { "defaultMode": "bypassPermissions" } }
   ```

2. **The command-line flag**, explicit and independent of settings:

   ```bash
   claude --dangerously-skip-permissions
   claude --dangerously-skip-permissions -p "run the tests and fix what fails"   # non-interactive
   claude --dangerously-skip-permissions --continue                              # resume the last session
   ```

Why the settings are inside the container and not in the project's `.claude/settings.json`: a project file would also switch prompts off for anyone who runs Claude **on the host** in this folder, outside the sandbox. Keep prompts-off strictly inside the container.

Claude Code refuses `--dangerously-skip-permissions` when it runs as root. That is why the container uses the user `dev`, with `sudo` for the cases that need root.

## 8. First prompts: set up your kind of development

The image has no language toolchain on purpose. Start each project with one prompt like these:

- *"Set this container up for C++20 development with CMake, Ninja and GDB. Record the setup in .sandbox/setup.sh and build a hello-world to check it."*
- *"Set this container up for C# with .NET 8 SDK, record it in .sandbox/setup.sh, and create a console app to check it."*
- *"Set this container up for Python 3.12 with uv, record it in .sandbox/setup.sh, and create a FastAPI hello-world with a test."*
- *"Set this container up for web development with Node.js 22 LTS and pnpm, record it in .sandbox/setup.sh, and create a Vite + TypeScript starter."*

Then describe the project itself. Claude follows the sandbox rules in `~/.claude/CLAUDE.md` (from `.devcontainer/claude/CLAUDE.md`):

- it records every install in `.sandbox/setup.sh`;
- it keeps the setup minimal;
- it explains blocked actions instead of working around them.

`workspace/.sandbox/setup.sh` (`/workspace/.sandbox/setup.sh` in the container) runs on every container start. Tools installed outside `/workspace` and `~/.claude` disappear when the container is recreated, and this script brings them back. Check it into git with the project.

## 9. When Claude says something is blocked

Claude cannot change `docker-compose.yml`, `.env` or `.devcontainer/`: they are outside `workspace/`, so the container doesn't see them. When a limit gets in the way, Claude explains it, and **you** decide on the host:

| Symptom | Likely cause | Fix on the host (edit `docker-compose.yml`, then `docker compose up -d`) |
| --- | --- | --- |
| `Killed`, out-of-memory during a big build | 4 GB memory cap | Raise `mem_limit` and `memswap_limit` in the `dev` service. |
| `fork: Resource temporarily unavailable` | 512-process cap | Raise `pids_limit`. |
| Slow builds | 2-CPU cap | Raise `cpus`. |
| Cannot reach a LAN service (a database, a local registry, a git server on your network) | Firewall | Under `netguard`, add `environment: { NETGUARD_BLOCK_IPV4: "…list without that range…" }`. Narrow ranges are safer. |
| `Operation not permitted` for a system tool (`ping`, `mount`, `perf`, …) | Missing Linux capability | Add that one capability to `cap_add` of `dev`, if you accept the risk. Never use `privileged: true`. |
| Claude wants Docker inside the sandbox | No Docker socket, by design | Do not mount `/var/run/docker.sock`: it gives full control of the host. Prefer building images outside the sandbox. |

After editing `.devcontainer/` (Dockerfile, scripts), rebuild with `docker compose up -d --build`.

## 10. Day-to-day commands

Run these from the sandbox folder (the one with `docker-compose.yml`) on the Docker host.

| Task | Command |
| --- | --- |
| Start | `docker compose up -d` |
| Claude / shell | `docker compose exec dev claude` / `docker compose exec dev bash` |
| Status and logs | `docker compose ps`, `docker compose logs dev` |
| Stop (keep everything) | `docker compose stop` |
| Recreate the containers (reruns `.sandbox/setup.sh`) | `docker compose up -d --force-recreate` |
| Rebuild the image (new Claude Code version, Dockerfile change) | `docker compose build --pull && docker compose up -d` |
| Remove the containers, keep Claude's history | `docker compose down` |
| Remove everything, including Claude's history volume | `docker compose down -v` |
| Disk usage | `docker system df`, `du -sh workspace` |

## 11. Security: what this protects against, and what it does not

**Protected:**

- **Host files outside the project.** Claude only sees `/workspace` (the `workspace/` subfolder) and its own volume.
- **Host takeover through Docker.** There is no Docker socket and no privileged mode, and the default seccomp and AppArmor profiles stay on.
- **Escalation.** Only five capabilities are added back. With rootless Docker, container root is your ordinary user on the host.
- **Runaway processes.** Memory, CPU and process-count caps stop runaway loops and fork bombs.
- **Your local network.** Private address ranges (`10.x`, `172.16-31.x`, `192.168.x`, `100.64.x`, IPv6 `fc00::/7`), link-local and cloud metadata addresses are blocked, which covers the LAN and a Docker host on a private address. Claude cannot change the firewall. A Docker host with a **public** address on its own network interface (a VPS, for example) is not in those ranges: bind its other services to `127.0.0.1` or protect them with the host firewall, or add its address to `NETGUARD_BLOCK_IPV4` (section 9).
- **The sandbox definition.** `docker-compose.yml`, `.env`, `.devcontainer/` and `scripts/` are outside the shared `workspace/` folder, so Claude can't loosen its own limits, plant a `docker-compose.override.yml`, or change the scripts you run on the host. `scripts/verify-sandbox.sh` fails if an unexpected Compose file appears or another host folder is shared.

**Not protected (know these):**

1. **Shared kernel.** A container is not a virtual machine: a Linux kernel vulnerability could allow an escape. Rootless Docker limits the damage to your user account, and Docker Desktop or Codespaces add a VM layer. For VM-level isolation on every project, see Docker Sandboxes below.
2. **Root inside the container.** `sudo` is passwordless by design, so Claude can do anything inside the container.
3. **Open internet.** Claude can download anything, and could send project files or tokens to any internet address.
4. **Tokens are readable.** Everything in `.env` is an environment variable inside the container. Keep tokens small: a GitHub token limited to **one repository**, with an expiry date. Revoke tokens if in doubt.
5. **Files in `workspace/` that run later on the host.** Claude can write your project's git repository (`workspace/.git`), VS Code tasks (`.vscode/tasks.json`, `.vscode/launch.json`), build scripts and package scripts. Some of these run **on your machine** when you use git or VS Code there, and they don't show in `git diff`:
   - git hooks (`.git/hooks/*`), and `.git/config` settings that run commands: `core.fsmonitor` (runs on every `git status`, including the one VS Code runs automatically), `core.hooksPath`, `core.pager`, `core.sshCommand`, `diff.external`, filter drivers.

   Safest: run git **inside the container** (`docker compose exec dev git …`) and open the folder in VS Code through *Reopen in Container*, not directly on the host. If you use git on the host in `workspace/`, check first with `ls .git/hooks` (only `*.sample` files are normal) and `git config --local --list`, and review changes to `.vscode/`.
6. **No disk cap.** Claude can fill the project folder and its volume until the host disk is full. Watch it with `docker system df` and `du -sh`.
7. **Installers run at build time.** The image build downloads and runs Claude Code's installer (`curl | bash`) and pulls packages from Ubuntu and GitHub. You trust those sources.
8. **Your project's code.** Anything Claude writes, you may later run outside the sandbox. Review before you run it on the host or deploy it.

**Stronger alternative: Docker Sandboxes.** Docker's `sbx` tool runs each agent in its own microVM, with network allow/deny policies and secrets that stay on the host. It needs KVM (or a hypervisor on Windows/macOS) and a Docker account, has no VS Code Dev Containers or Codespaces path, and is still young. See the [Docker blog post](https://www.docker.com/blog/docker-sandboxes-run-claude-code-and-other-coding-agents-unsupervised-but-safely/) and Docker's documentation. It is not part of this template.

## 12. Verify your sandbox

From the sandbox folder on the Docker host, with the sandbox running:

```bash
bash scripts/verify-sandbox.sh
# also test that a LAN address is blocked, and that git push works:
VERIFY_LAN_IP=<an-address-on-your-LAN> \
VERIFY_PUSH_REPO=https://github.com/<owner>/<repo> \
bash scripts/verify-sandbox.sh
```

It checks:

- capabilities, limits, privileged mode, Docker socket and security profiles;
- that only `workspace/` is shared with the container, and that no unexpected Compose file (such as `docker-compose.override.yml`) sits in the sandbox folder;
- root mapping;
- the shared folder in both directions;
- `sudo apt-get`;
- the firewall (internet yes; gateway, metadata and your LAN address no; rules cannot be changed);
- the process limit;
- Claude, with a live no-prompt run when a token is set;
- `git push` with a throwaway branch that is deleted afterwards;
- volume persistence. This check recreates the containers; set `VERIFY_SKIP_RECREATE=1` to skip it.

## 13. Troubleshooting

| Problem | Fix |
| --- | --- |
| `dockerd-rootless-setuptool.sh`: "Aborting because rootful Docker is running" | Add `--force`. Both daemons can coexist. |
| Rootless: `newuidmap` not found / `/etc/subuid` errors | Admin steps 1 and the subuid check in [section 3.2](#32-rootless-docker-linux-recommended). |
| Rootless: `operation not permitted` creating namespaces (Ubuntu 24.04) | Admin step 2 (AppArmor profile). |
| Rootless daemon gone after logout | Admin step 3 (`loginctl enable-linger`). |
| `env_file … path` / `required` not understood | Compose is older than 2.24: update Docker. |
| `dev` keeps waiting for `netguard` | `docker compose logs netguard`. The firewall could not be applied (rare; needs the `iptables` kernel modules on the host). |
| `workspace/` missing, or created by Docker and owned by root | Create it before the first start (`mkdir workspace` or `git clone … workspace`). If Docker already created it, restart the container (the ACL repair below), or `sudo chown` it on the host. |
| Permission denied writing in `/workspace` | Restart the container: start-up repairs access (ACLs) when the host folder belongs to another user. On Docker Desktop for Windows/macOS, use `sudo` if needed. |
| `claude`: "Not logged in" | Fill in `CLAUDE_CODE_OAUTH_TOKEN` in `.env` and run `docker compose up -d`, or run `/login` inside Claude. |
| `git push` asks for a password | `GH_TOKEN` is not set or not valid for that repository. Check `.env`, then `docker compose up -d --force-recreate`. |
| A tool Claude installed is gone after a rebuild | It was not recorded in `workspace/.sandbox/setup.sh`. Ask Claude to add it. |
| Scripts fail with `\r` errors (Windows checkout) | The repository's `.gitattributes` forces LF. Re-checkout, or run `git add --renormalize .`. |
