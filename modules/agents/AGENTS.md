# Available CLI Tools

This file documents the CLI tools available in this environment to help coding agents make better recommendations.

## Secrets & Security (non-negotiable)

- Never read, print, echo, or otherwise surface secrets: API keys, tokens, passwords, private keys, `~/.aws`, `~/.ssh`, `~/.config` credential files, `.env`, or `.envrc`.
- Never run `env`, `printenv`, `export`, `set`, `gh auth token`, `aws configure`, or any command that dumps environment variables or cached credentials.
- If a task needs a secret, stop and ask the user to provide it. Never extract it from disk, shell history, or the environment.
- Never put secrets in code, commits, commit messages, or pasted output. Use placeholders like `<API_KEY>` instead.
- Never send secrets in web requests (webfetch/websearch/curl/gh/etc.).
- Never surface a secret's value into the conversation, transcript, tool-call arguments, or your reasoning. When you need to confirm a credential exists, report only presence, type, and length (e.g. `set, len ${#K}, prefix ${K:0:4}`) — never the raw value or a long substring. Prefer commands that output no secret material; if a read/`cat` would return a full key, don't run it or pipe it through a redactor first.

## File Operations
- `rg` (ripgrep) - Fast recursive grep replacement for searching file contents
- `fd` - Fast find replacement for searching files and directories
- `bat` - Cat replacement with syntax highlighting and paging
- `lsd` - Modern ls replacement with icons and colors
- `duf` - Modern df replacement for disk usage
- `dust` - Modern du replacement for directory sizes

## Text Processing
- `jq` - JSON processor for parsing and manipulating JSON data
- `doggo` - DNS lookup utility
- `fzf` - Fuzzy finder for interactive filtering

## System Monitoring
- `bottom` (btop) - Cross-platform system monitor
- `btop` - Resource monitor with better interface

## Development Tools
- `git` - Version control
- `git-lfs` - Git Large File Storage (enabled via programs.git.lfs)
- `gh` - GitHub CLI for interacting with GitHub from the command line
- `herdr` - Agent multiplexer that lives in your terminal (configured via programs.herdr)
- `agy` - Google Antigravity terminal agent CLI (`antigravity-cli` from llm-agents, configured via programs.antigravity-cli; the Antigravity desktop app is a homebrew cask)
- `codex` - OpenAI Codex coding agent CLI (configured via programs.codex)
- `opencode` - OpenCode coding agent CLI (configured via programs.opencode)
- `pi` - Pi minimal terminal coding agent from Earendil (pi.dev; `pi` from llm-agents, configured via programs.pi-coding-agent)
- `ori` - OpenRouter's agent environment CLI (launches Claude Code, Codex, and other harnesses through OpenRouter, e.g. `ori claude --model <openrouter-model-id>`)
- `plannotator` - Browser-based plan/document review for coding agents (hooks Claude Code plan mode via its plugin; `plannotator annotate <file>`, `plannotator inbox`)
- `plannotator-tui` - Terminal Markdown annotation for coding agents (powers the herdr-annotate plugin)
- `lazygit` - Terminal UI for git commands
- `delta` - Zed's Delta CLI (multiplayer agent threads on DeltaDB; app via the `zed-delta` cask). Not the git-delta diff pager, which is not installed
- `node` - Node.js JavaScript runtime (version 18+)
- `npm` - Node.js package manager
- `python3` - Python 3 interpreter (Macs; use `uv` for packages and project environments)
- `kubectl` - Kubernetes command line tool
- `helm` - Kubernetes package manager
- `opentofu` - Infrastructure as code tool
- `cf-terraforming` - CloudFlare terraform generator

## Cloud Tools
- `azure-cli` (az) - Azure command line interface
- `awscli2` (aws) - AWS command line interface v2
- `hcloud` - Hetzner Cloud CLI
- `flyctl` - Fly.io deployment tool

## Package Managers
- `uv` - Fast Python package installer and resolver
- `cargo` - Rust package manager

## Shell Enhancement
- `zoxide` - Smart cd command with frecency
- `atuin` - Shell history replacement with sync
- `starship` - Cross-shell prompt
- `tmux` - Terminal multiplexer
- `direnv` - Environment variable management per directory

## Database Tools
- `duckdb` - Analytical SQL database

## Nix Tools
- `cachix` - Binary cache client (personal cache: shzhng.cachix.org)
- `nil` - Nix language server
- `nixfmt` - Nix code formatter
- `nixd` - Nix language server

## System Information
- `fastfetch` - System information display

## Aliases
- `cat` -> `bat --paging=never`
- `g` -> `git` (plus many git aliases like `ga`, `gc`, `gst`, etc.)
- `rebuild` -> darwin-rebuild build+switch, pushing built paths to cachix (builds the nix-config checkout or worktree you run it from, else the main checkout)

## herdr
- When `$HERDR_TAB_ID` is set, this session is running inside a herdr pane
- At the start of a task, rename the tab to a short 2-4 word label for the task: `herdr tab rename "$HERDR_TAB_ID" "<label>"`; update it if the task changes significantly

## MCP Servers
- MCP servers are managed declaratively in nix-config (`modules/agents/default.nix`, `mcp-servers.programs` / `programs.mcp.servers`) and shared by Claude Code, Codex, OpenCode, Antigravity (CLI and App via `~/.gemini/config/mcp_config.json`), and Pi (via `~/.pi/agent/mcp.json`)
- Codex consumes the registry via the `/etc/codex/config.toml` system layer (`modules/darwin/default.nix`) rather than `programs.codex.enableMcpIntegration`, so that `~/.codex/config.toml` stays a real writable file for Codex's trust decisions. Do not re-enable `enableMcpIntegration` on the `codex` HM module without also keeping the user config.toml writable.
- Currently configured:
  - `chrome-devtools` - Chrome DevTools MCP with `--autoConnect` against the running personal Chrome instance; requires remote debugging enabled once at `chrome://inspect/#remote-debugging`
  - `context7` - library docs
  - `nixos` - nixpkgs/NixOS/home-manager/nix-darwin packages and options
  - `terraform` - Terraform/OpenTofu registry docs
  - `github` - GitHub API
- The github server's wrapper runs `gh auth token` itself at spawn (managed config, requires `gh auth login` once); this does not exempt agents from the rule above against running it
- Do not add MCP servers imperatively (`claude mcp add`, `agy mcp add`, `pi mcp add`, editing harness config files); edit nix-config instead

## Per-repo Agent Docs
- Repo-level agent instructions go in `AGENTS.md`; `CLAUDE.md` is a regular file containing only `@AGENTS.md` (Claude Code import), never a symlink or a copy

## Git Worktrees
- Feature/PR work goes in worktrees at `<repo>/.worktrees/<branch>` (agent-agnostic convention; `.worktrees/` is globally gitignored)
- Branch = directory: to work on a worktree's branch, open its directory — a branch checked out in a worktree cannot be checked out elsewhere
- In direnv-enabled repos, give a new worktree an `.envrc` containing `source_up` so it inherits the repo root's environment
- Remove worktrees once their branch merges (`git worktree remove <path>`)

## Notes
- All tools are installed via Nix and available in PATH
- Many tools have enhanced configurations
- Shell completions are automatically configured for zsh and fish
- Prefer these modern alternatives over traditional tools when available
