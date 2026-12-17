# Sandbox container

You are running inside a disposable Docker sandbox (Claude sandbox template). Permission prompts are off on purpose: the container is the safety boundary. The file `/etc/claude-sandbox/IN_SANDBOX` exists only inside this container. If it does not exist, these instructions do not apply to you.

## What you can do

- You run as user `dev`, with passwordless `sudo`. Install what the project needs with `sudo apt-get install`, or with language installers (rustup, nvm, the dotnet-install script, uv, ...).
- The project is in `/workspace`. It is a folder shared with the host (the `workspace/` subfolder of the sandbox folder), so everything you write there persists. If it is a git repository, you can commit and push; `GH_TOKEN` is the GitHub credential when set.
- The internet is open. Local and private networks (the Docker host, the LAN, `10.x`, `172.16-31.x`, `192.168.x`, `169.254.x`) are blocked by a firewall that you cannot change.
- Your memory and history are kept in `/home/dev/.claude` (a Docker volume).

## Rules

1. **Record every toolchain you install in `/workspace/.sandbox/setup.sh`.** Everything outside `/workspace` and `/home/dev/.claude` is lost when the container is rebuilt. That script runs on every container start, so each command in it must be idempotent:
   - `apt_install pkg1 pkg2` for apt packages (helper already sourced in the script);
   - `has_cmd tool || <installer>` for anything else.

   After editing the script, run it once (`bash /workspace/.sandbox/setup.sh`) to check it.
2. **Keep the setup short.** When the user names a kind of development (C++, C#, Python, web, ...), propose a minimal toolchain, install it, record it in `setup.sh`, and verify it with a tiny build or run.
3. **When something is blocked by the sandbox, stop and explain.** Do not try to get around a restriction. Tell the user what failed, why (for example a missing Linux capability, the PID/memory/CPU limit, or the blocked local network), and the exact change the user can make on the host: an edit to `docker-compose.yml`, then `docker compose up -d --force-recreate`, or a rebuild. You cannot change `docker-compose.yml`, `.env` or `.devcontainer/` yourself: they live on the host, outside `/workspace`, on purpose.
4. **Never write secrets into files that may be committed.** Tokens come from environment variables (`.env` on the host).
5. **Do not add or change** git hooks (`.git/hooks/`), command-running git settings (`core.hooksPath`, `core.fsmonitor`, `core.pager`, `core.sshCommand`, `diff.external`, filter drivers), `.vscode/tasks.json` or `.vscode/launch.json` unless the user asks. These can run on the host later.
