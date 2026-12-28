{
  config,
  pkgs,
  lib,
  ...
}:

let
  agentContext = builtins.readFile ./AGENTS.md;
  jsonFormat = pkgs.formats.json { };

  # plannotator's agent integrations ship in its source tree, pinned to the
  # same release as the llm-agents binary so hooks and CLI never drift.
  plannotatorSkills =
    dir:
    lib.genAttrs [
      "plannotator-annotate"
      "plannotator-inbox"
      "plannotator-last"
      "plannotator-review"
    ] (name: "${pkgs.plannotator.src}/apps/skills/${dir}/${name}");

  agentSkills = {
    herdr = pkgs.runCommand "herdr-skill" { } ''
      ${pkgs.lib.getExe pkgs.herdr} --skill > $out
    '';
    nix-config-sync = ./skills/nix-config-sync;
  };

  piSkillFiles = {
    ".pi/agent/skills/herdr/SKILL.md".source = agentSkills.herdr;
    ".pi/agent/skills/nix-config-sync" = {
      source = agentSkills.nix-config-sync;
      recursive = true;
    };
  }
  // lib.mapAttrs' (
    name: source:
    lib.nameValuePair ".pi/agent/skills/${name}" {
      inherit source;
      recursive = true;
    }
  ) (plannotatorSkills "core");

  piMcpServers = lib.mapAttrs (
    name: server:
    lib.hm.mcp.transformMcpServer {
      inherit server;
      extraTransforms = [
        lib.hm.mcp.addType
        (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; })
      ];
      exclude = [ "serverUrl" ];
    }
  ) config.programs.mcp.servers;

  # Claude Code status line, styled after the starship prompt (bold cyan
  # directory, bold purple git branch) plus the model and context usage.
  # Reads Claude Code's status JSON on stdin.
  claudeStatusLine = pkgs.writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = [
      pkgs.jq
      pkgs.git
    ];
    text = ''
      input=$(cat)
      dir=$(jq -r '.workspace.current_dir // .cwd // empty' <<<"$input")
      model=$(jq -r '.model.display_name // empty' <<<"$input")
      ctx=$(jq -r '.context_window.used_percentage // empty | floor? // empty' <<<"$input")

      out=$(printf '\033[1;36m%s\033[0m' "''${dir/#$HOME/\~}")
      if branch=$(git -C "$dir" --no-optional-locks branch --show-current 2>/dev/null) && [ -n "$branch" ]; then
        out+=$(printf ' on \033[1;35m\uf418 %s\033[0m' "$branch")
      fi
      [ -n "$model" ] && out+=$(printf ' \033[2m· %s\033[0m' "$model")
      [ -n "$ctx" ] && out+=$(printf ' \033[2m· ctx %s%%\033[0m' "$ctx")
      printf '%s' "$out"
    '';
  };
in
{
  programs = {
    # Shared MCP server registry (~/.config/mcp/mcp.json). Servers are defined
    # once in `mcp-servers.programs` below; claude-code, opencode, and
    # antigravity-cli consume it via enableMcpIntegration, codex via the
    # /etc/codex/config.toml system layer (see the codex block below and
    # modules/darwin/default.nix), and pi via ~/.pi/agent/mcp.json in home.file.
    mcp = {
      enable = true;
      # chrome-devtools-mcp's --autoConnect and --executable-path flags are
      # mutually exclusive; replace mcp-servers-nix's default --executable-path
      # args so every harness attaches to the running personal Chrome instance
      # (Chrome 144+, enabled once at chrome://inspect/#remote-debugging)
      # instead of spawning a fresh isolated profile.
      servers.chrome-devtools.args = lib.mkForce [ "--autoConnect" ];
    };

    # Antigravity CLI (`agy`) and desktop app share ~/.gemini/AGENTS.md and
    # ~/.gemini/config/mcp_config.json. Leave `settings` unset so Home Manager
    # does not touch ~/.gemini/antigravity-cli/settings.json (which agy writes
    # at runtime for trustedWorkspaces and UI preferences).
    antigravity-cli = {
      enable = true;
      enableMcpIntegration = true;
      context.AGENTS = agentContext;
      skills = agentSkills // plannotatorSkills "core";
    };

    claude-code = {
      enable = true;
      enableMcpIntegration = true;
      context = agentContext;
      skills = agentSkills // plannotatorSkills "claude";
      # plan-mode review: hooks ExitPlanMode/EnterPlanMode and calls the
      # plannotator binary from home.packages
      plugins.plannotator = "${pkgs.plannotator.src}/apps/hook";
    };
    # Codex config is layered: /etc/codex/config.toml (system) -> managed
    # -> $CODEX_HOME/config.toml (user) -> profile/project layers. The user
    # config.toml is the ONLY file Codex writes at runtime (project trust
    # levels, "don't show again" notices, personal overrides), so it must stay
    # a real writable file — if home-manager symlinks it into the read-only
    # Nix store, every trust decision fails with "failed to persist
    # config.toml".
    #
    # So this module deliberately does NOT manage config.toml (no `settings`,
    # no `enableMcpIntegration`). The pieces home-manager writes below are
    # only ever READ by Codex, never written: AGENTS.md context, skills, and
    # the openrouter.config.toml profile. MCP servers and the stable defaults
    # live in the read-only /etc/codex/config.toml system layer instead (see
    # modules/darwin/default.nix), which Codex never writes; anything set in
    # the writable user config.toml merges on top of it, so personal settings
    # always win.
    codex = {
      enable = true;
      context = agentContext;
      # plannotator's plan-review Stop hook lives in /etc/codex/config.toml
      # (modules/darwin/default.nix)
      skills = agentSkills // plannotatorSkills "core";

      profiles.openrouter = {
        model = "openrouter/auto";
        model_provider = "openrouter";

        model_providers.openrouter = {
          name = "OpenRouter";
          base_url = "https://openrouter.ai/api/v1";
          env_key = "OPENROUTER_API_KEY";
          wire_api = "responses";
          requires_openai_auth = false;
        };
      };
    };
    opencode = {
      enable = true;
      enableMcpIntegration = true;
      context = agentContext;
      skills = agentSkills;

      # Security hardening. Permission rules are matched with the LAST
      # matching rule winning, and the merged ruleset is built as
      # [ built-in defaults, agent overrides, user config ], so everything
      # here overrides the defaults. `lib.hm.dag.entryAfter` places the
      # example/template "allow" rules after the broad `.env*` denies that
      # would otherwise catch them (last match wins -> allow).
      #
      # Layers (in order of protection):
      #   read               - deny secret files INSIDE the project
      #   external_directory - ask (not deny) for secret dirs OUTSIDE the project
      #                        (~/.ssh, etc.) so legit reads are approvable
      #   bash               - deny env dumps + in-project secret file reads (no catch-all)
      #   webfetch/websearch  - "ask" (was "allow"), so the user sees every request
      #   share               - disabled, sessions never leave the machine
      settings = {
        share = "disabled";

        # default model for opencode agents (build/plan), via OpenRouter.
        # One-time setup: `opencode auth login` -> OpenRouter.
        model = "openrouter/openrouter/auto";

        # plannotator's opencode plugin (plan review via the plannotator
        # binary); the installer can't add it since opencode.json is managed
        plugin = [ "@plannotator/opencode@latest" ];

        permission = {
          read = {
            "**/.env*" = "deny";
            "**/.envrc*" = "deny";
            "**/.netrc" = "deny";
            "**/.git-credentials" = "deny";
            "**/.npmrc" = "deny";
            "**/id_rsa*" = "deny";
            "**/id_ed25519*" = "deny";
            "**/*.pem" = "deny";
            "**/*.key" = "deny";
            "**/*.p12" = "deny";
            "**/*.pfx" = "deny";
            # example/template env files carry no secrets, so un-deny them
            "**/.env.example" = lib.hm.dag.entryAfter [ "**/.env*" ] "allow";
            "**/.env.template" = lib.hm.dag.entryAfter [ "**/.env*" ] "allow";
            "**/.envrc.example" = lib.hm.dag.entryAfter [ "**/.env*" "**/.envrc*" ] "allow";
            "**/.envrc.template" = lib.hm.dag.entryAfter [ "**/.env*" "**/.envrc*" ] "allow";
          };

          # `~` is expanded to $HOME by opencode for these patterns. Access is
          # "ask" (not flat "deny") so legitimate reads — e.g. peeking at an
          # ssh config or a repo's opencode settings — can be approved
          # once/always, while anything unexpected still prompts. The default
          # `external_directory` behavior is already "ask" for everything else,
          # so these rules just make the intent explicit.
          external_directory = {
            "~/.ssh/**" = "ask";
            "~/.aws/**" = "ask";
            "~/.azure/**" = "ask";
            "~/.config/**" = "ask";
            "~/.gnupg/**" = "ask";
            "~/.kube/**" = "ask";
            "~/.docker/**" = "ask";
            "~/.npmrc" = "ask";
            "~/.netrc" = "ask";
            "~/.git-credentials" = "ask";
            "~/.envrc*" = "ask";
            "~/.local/share/opencode/**" = "ask";
            "~/Library/Keychains/**" = "ask";
            "~/Library/Group Containers/**" = "ask";
          };

          bash = {
            "env*" = "deny";
            "printenv*" = "deny";
            "export*" = "deny";
            "set" = "deny";
            "direnv*" = "deny";
            "gh auth token*" = "deny";
            "git credential*" = "deny";
            "aws configure*" = "deny";
            "gcloud auth print-access-token*" = "deny";
            "security find-generic-password*" = "deny";
            # in-project secret files; `~/.aws`, `~/.ssh`, etc. are gated by
            # external_directory "ask" instead (no rule here, so no double prompt)
            "cat .env*" = "deny";
            "cat */.env*" = "deny";
            "bat .env*" = "deny";
            "bat */.env*" = "deny";
            # `*env.example` etc. also match nested paths like `config/.env.example`
            "cat *env.example" = lib.hm.dag.entryAfter [ "cat .env*" "cat */.env*" ] "allow";
            "cat *env.template" = lib.hm.dag.entryAfter [ "cat .env*" "cat */.env*" ] "allow";
            "cat *envrc.example" = lib.hm.dag.entryAfter [ "cat .env*" "cat */.env*" ] "allow";
            "cat *envrc.template" = lib.hm.dag.entryAfter [ "cat .env*" "cat */.env*" ] "allow";
            "bat *env.example" = lib.hm.dag.entryAfter [ "bat .env*" "bat */.env*" ] "allow";
            "bat *env.template" = lib.hm.dag.entryAfter [ "bat .env*" "bat */.env*" ] "allow";
            "bat *envrc.example" = lib.hm.dag.entryAfter [ "bat .env*" "bat */.env*" ] "allow";
            "bat *envrc.template" = lib.hm.dag.entryAfter [ "bat .env*" "bat */.env*" ] "allow";
          };

          webfetch = "ask";
          websearch = "ask";

          # MCP tool calls are permission-checked as "<server>_<tool>" against
          # a base catch-all allow rule, so without explicit entries they
          # bypass every gate above — a prompt-injected chrome-devtools or
          # playwright navigation or github write would run silently while the
          # equivalent webfetch/bash command prompts. Gate the servers with
          # side effects; context7/nixos/terraform-registry are read-only docs
          # lookups and stay on the default allow (terraform_* is gated anyway
          # since its toolset gains HCP write tools if `terraform login` is
          # ever run).
          "chrome-devtools_*" = "ask";
          "github_*" = "ask";
          "playwright_*" = "ask";
          "terraform_*" = "ask";
        };
      };
    };

    # Pi (`pi` from llm-agents). Keep settings.json writable via mutableSettings
    # so interactive /settings and model choices persist while Home Manager
    # keeps the plannotator extension declared. Skills and ~/.pi/agent/mcp.json
    # are wired in home.file below (no native HM options yet).
    pi-coding-agent = {
      enable = true;
      package = pkgs.pi;
      mutableSettings = true;
      context = agentContext;
      settings.packages = [ "npm:@plannotator/pi-extension" ];
    };
  };

  # MCP servers, via mcp-servers-nix's curated modules. These land in
  # programs.mcp.servers; one-off servers can be added there directly
  # (nixpkgs package via `command`, hosted via `url`, npm-only via
  # `command = "npx"` as a last resort).
  mcp-servers.programs = {
    # live Chrome DevTools debugging & authenticated browsing against the
    # running Chrome instance (args overridden to --autoConnect above)
    chrome-devtools = {
      enable = true;
      # avoid evaluating Linux-only pkgs.google-chrome on Darwin
      executable = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
    };
    # up-to-date library documentation
    context7 = {
      enable = true;
      # nixpkgs' build is binary-cached; mcp-servers-nix's overlay build is a
      # full pnpm build that recompiles on every nixpkgs bump
      package = pkgs.context7-mcp;
    };
    # NixOS/nixpkgs packages plus NixOS, home-manager, and nix-darwin options
    # from live data (mcp-nixos)
    nixos.enable = true;
    # browser automation / screenshots
    playwright = {
      enable = true;
      # nixpkgs' build is binary-cached; mcp-servers-nix's overlay build is not
      package = pkgs.playwright-mcp;
      # reuse the homebrew-cask Chrome (auto-updating) instead of pulling a
      # second, nixpkgs-pinned ~400MB Chrome into the store; Linux keeps the
      # module's chromium default
      executable = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
    };
    # Terraform/OpenTofu registry and provider docs
    terraform.enable = true;
    github = {
      enable = true;
      # Token is pulled from gh's keychain at server spawn (via a generated
      # wrapper script) — no secret at rest. Requires `gh auth login` once.
      passwordCommand.GITHUB_PERSONAL_ACCESS_TOKEN = [
        "gh"
        "auth"
        "token"
      ];
    };
  };

  home = {
    packages = [
      pkgs.ori
      pkgs.plannotator
      pkgs.plannotator-tui
    ];
    file =
      piSkillFiles
      // {
        # Antigravity CLI writes skills to ~/.gemini/antigravity-cli/skills/,
        # which Antigravity App doesn't scan by default. Register it via the
        # global skills manifest so the desktop app shares the same skills
        # (Antigravity deduplicates by resolved path, so CLI won't double-load).
        ".gemini/config/skills.json".source = jsonFormat.generate "antigravity-skills.json" {
          entries = [
            { path = "~/.gemini/antigravity-cli/skills"; }
          ];
        };
      }
      // lib.optionalAttrs (config.programs.mcp.enable && config.programs.mcp.servers != { }) {
        # Home Manager's pi-coding-agent module has no enableMcpIntegration yet,
        # so mirror the shared programs.mcp.servers registry into Pi's global
        # ~/.pi/agent/mcp.json.
        ".pi/agent/mcp.json".source = jsonFormat.generate "pi-mcp.json" {
          "$schema" = "https://pi.dev/schemas/mcp.schema.json";
          mcpServers = piMcpServers;
        };
      };
    activation = {
      herdrIntegrations = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        for kind in antigravity-cli claude codex opencode pi; do
          run ${lib.getExe pkgs.herdr} integration install "''$kind" || true
        done
      '';
      # ~/.claude/settings.json stays a real writable file (Claude Code and the
      # herdr hooks above write to it at runtime), so programs.claude-code.settings
      # is deliberately unused; merge the statusLine key in instead.
      claudeStatusLine = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        settings="$HOME/.claude/settings.json"
        if [ ! -L "$settings" ]; then
          run mkdir -p "$HOME/.claude"
          [ -s "$settings" ] || run sh -c 'echo "{}" > "$1"' _ "$settings"
          tmp=$(mktemp)
          if ${lib.getExe pkgs.jq} --arg cmd ${lib.getExe claudeStatusLine} \
            '.statusLine = { type: "command", command: $cmd, padding: 0 }' \
            "$settings" > "$tmp"; then
            # cp (not mv) rewrites in place, keeping the file's owner/mode
            run cp "$tmp" "$settings"
          fi
          rm -f "$tmp"
        fi
      '';
      # One-time migration: home-manager used to manage ~/.codex/config.toml as
      # a symlink into the read-only Nix store, which broke Codex's trust writes
      # ("failed to persist config.toml"). The user config.toml is now
      # intentionally unmanaged (see the codex block above), so drop the stale
      # link HM left behind; Codex recreates config.toml as a regular writable
      # file on its next write. Idempotent: only fires while the store symlink
      # exists, so a future REAL user config.toml is never touched.
      removeStaleCodexConfigLink = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ -L "$HOME/.codex/config.toml" ] && [[ "$(readlink "$HOME/.codex/config.toml")" == /nix/store/* ]]; then
          rm -f "$HOME/.codex/config.toml"
        fi
      '';
    };
  };

}
