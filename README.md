# Claude-docker-isolation

A Docker container template to run **Claude Code with no permission prompts** (`--dangerously-skip-permissions`) inside a sandbox. The container is the safety boundary, so Claude can install, build and run anything it needs without asking.

One copy of this folder is one project and one sandbox. Start it, connect from a terminal or VS Code, and tell Claude what kind of development you want (C++, C#, Python, web, ...). Claude sets the container up for it in a few steps.

## What you get

| Feature | How |
| --- | --- |
| Claude Code, prompts off | Preinstalled. Container settings use `defaultMode: bypassPermissions`, and `claude --dangerously-skip-permissions` also works. |
| Language-neutral image | Ubuntu 24.04 with git, `gh`, build tools and `sudo`. Claude installs the toolchain you ask for and records it in `.sandbox/setup.sh`, so it is reinstalled after a rebuild. |
| Shared project folder | Only the `workspace/` subfolder is mounted at `/workspace`, so Claude can't edit the sandbox definition, `.env` or the scripts that run on the host. Edit the project from the host or from the container. |
| Privileges | `--cap-drop=ALL`, then only `CHOWN DAC_OVERRIDE FOWNER SETUID SETGID` are added back (enough for `sudo apt-get`). Not privileged, no Docker socket, default seccomp/AppArmor. |
| Resource caps | 4 GB memory (no extra swap), 2 CPUs, 512 processes. A runaway loop or a fork bomb cannot freeze the host. |
| Network | Internet open. Private ranges (the LAN, and the Docker host's private addresses), link-local and cloud metadata addresses are blocked by a firewall that Claude cannot change. |
| Root mapping | With **rootless Docker** (recommended on Linux servers), root inside the container is your ordinary user on the host. |
| Persistence | Claude's login, history and memory are kept in a per-project Docker volume. |
| Git | `git push` to GitHub with a fine-grained token limited to the project's repository. |
| Ways in | CLI (local or over SSH), VS Code Dev Containers (local or Remote-SSH), GitHub Codespaces. |

## Quick start

```bash
# 1. New sandbox from the template (on the Docker host)
git clone --depth 1 https://github.com/IntoCpp/Claude-docker-isolation my-project
cd my-project && rm -rf .git
git clone https://github.com/<you>/<project> workspace   # your project; or: mkdir workspace

# 2. Credentials
cp .env.example .env        # then fill in CLAUDE_CODE_OAUTH_TOKEN (from `claude setup-token`), GH_TOKEN, ...

# 3. Start and talk to Claude
docker compose up -d --build
docker compose exec dev claude
```

Then ask, for example: *"Set this container up for C++20 development with CMake and Ninja, and record it in .sandbox/setup.sh."*

Read **[docs/HOW-TO-USE.md](docs/HOW-TO-USE.md)** before the first use: it lists the one-time host setup (rootless Docker), credentials, VS Code and Codespaces, and what the sandbox does **not** protect against.

## Files

| Path | Purpose |
| --- | --- |
| `workspace/` | Your project (created by you, git-ignored here). The only folder shared with the container, at `/workspace`. |
| `docker-compose.yml` | The sandbox: `dev` (where you and Claude work) and `netguard` (firewall). Not visible inside the container. |
| `.devcontainer/Dockerfile` | The image. |
| `.devcontainer/devcontainer.json` | VS Code Dev Containers and GitHub Codespaces. |
| `.devcontainer/entrypoint.sh` | Start-up: Claude defaults, shared-folder access, git login, `.sandbox/setup.sh`. |
| `.devcontainer/netguard.sh` | Firewall rules (internet yes, local networks no). |
| `.devcontainer/claude/` | Claude settings (`bypassPermissions`) and sandbox instructions, copied into Claude's config volume on first start. |
| `.devcontainer/setup-template.sh` | Copied to `workspace/.sandbox/setup.sh` on first start: the project's toolchain, maintained by Claude, re-run on every start. |
| `.env.example` | Template for `.env` (tokens, git identity). `.env` is never committed. |
| `scripts/verify-sandbox.sh` | Checks a running sandbox: limits, capabilities, firewall, root mapping, shared folder, volume. |
| `docs/HOW-TO-USE.md` | Full guide. |

## Status

Tested on Ubuntu 24.04 with rootless Docker 29 (all checks of `scripts/verify-sandbox.sh` pass, including with the `workspace/` layout). Not yet tested: VS Code Dev Containers, GitHub Codespaces, Docker Desktop, and a live Claude session (the test host had no Claude token). See the guide.

## License

MIT. See [LICENSE](LICENSE).
