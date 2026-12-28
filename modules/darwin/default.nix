{
  config,
  lib,
  pkgs,
  ...
}:
{
  # Provision my user account.
  users.users.shuo = {
    home = "/Users/shuo";
    description = "Shuo Zheng";
    shell = pkgs.fish;
  };

  # "https://github.com/nix-darwin/nix-darwin/issues/902"
  launchd.user.agents.raycast = {
    serviceConfig.ProgramArguments = [ "/Applications/Nix Apps/Raycast.app/Contents/MacOS/Raycast" ];
    serviceConfig.RunAtLoad = true;
  };

  # Create /etc/zshrc that loads the nix-darwin environment.
  programs = {
    zsh = {
      enable = true; # default shell on catalina
      shellInit = ''
        if [[ -o interactive ]]; then
          eval "$(/opt/homebrew/bin/brew shellenv)"
        fi
      '';
    };
    fish = {
      enable = true;
      loginShellInit = ''
        if status is-interactive
          /opt/homebrew/bin/brew shellenv | source
        end
      '';
    };

    # 1password is installed via homebrew cask
    # The nix-darwin modules (programs._1password*) would conflict with homebrew installation
  };

  # List packages installed in system profile. To search by name, run:
  # $ nix-env -qaP | grep wget
  environment = {
    # Codex loads config in layers: this system file (/etc/codex/config.toml),
    # then the managed layer, then the per-user ~/.codex/config.toml, then
    # profile/project layers. Everything below lives in the SYSTEM layer on
    # purpose:
    #   - MCP servers and stable defaults never need to change at runtime, and
    #     Codex NEVER writes this file, so read-only Nix store content is fine.
    #   - The user's ~/.codex/config.toml therefore stays a real, writable file
    #     that Codex persists trust decisions into. (When home-manager managed
    #     it as a store symlink, every trust write failed with "failed to
    #     persist config.toml".) At load time the user layer merges ON TOP of
    #     this layer, so personal settings in config.toml always win over the
    #     defaults here.
    # The MCP server set comes from the same home-manager registry
    # (mcp-servers.programs, see modules/agents/default.nix) so there is still
    # a single source of truth; the HM programs.codex module deliberately does
    # not consume it via enableMcpIntegration (see its block in
    # modules/agents/default.nix).
    etc."codex/config.toml".source = (pkgs.formats.toml { }).generate "codex-system-config.toml" (
      {
        approval_policy = "on-request";
        approvals_reviewer = "auto_review";
        # plannotator plan review, as its installer would write into
        # ~/.codex (hooks.json + features.hooks)
        features.hooks = true;
        hooks.Stop = [
          {
            hooks = [
              {
                type = "command";
                command = lib.getExe pkgs.plannotator;
                timeout = 345600;
              }
            ];
          }
        ];
      }
      // lib.optionalAttrs (config.home-manager.users.shuo.programs.mcp.servers != { }) {
        mcp_servers = lib.mapAttrs (
          _: srv:
          lib.filterAttrs (_: v: v != null && v != [ ] && v != { }) {
            command = srv.command or null;
            args = srv.args or null;
            url = srv.url or null;
            env = srv.env or null;
            # home-manager calls it `headers`, Codex schema calls it http_headers
            http_headers = srv.headers or null;
          }
        ) config.home-manager.users.shuo.programs.mcp.servers;
      }
    );

    systemPackages = with pkgs; [
      vim
      bat
      fd
      fzf
      lsd
      git

      # Mac-specific apps
      raycast

      # Delta CLI ships inside the zed-delta cask's app bundle; exec it by its
      # real path (the app locates itself from the executable) and keep it on
      # PATH, where the Delta Claude Code plugin looks first
      (writeShellScriptBin "delta" ''
        exec /Applications/Delta.app/Contents/MacOS/delta "$@"
      '')

      docker_29
      # colima
    ];

    # Set shells that will be available to users.
    shells = with pkgs; [
      zsh
      fish
    ];
  };

  homebrew = {
    enable = true;
    # Uninstall brews and cleanup casks files if we remove packages here
    onActivation = {
      cleanup = "zap";
      upgrade = true;
      autoUpdate = true;
    };

    brews = [ ];

    # Shared casks only - machine-specific casks live in hosts/<hostname>/
    casks = [
      "1password"
      # `op`; desktop-app integration unlocks it with Touch ID
      "1password-cli"
      "antigravity"
      # includes Codex (the standalone Codex app was merged into it)
      "chatgpt"
      # Claude desktop app (includes Cowork)
      "claude"
      "cloudflare-warp"
      # Zed's Delta: multiplayer agent threads (DeltaDB); CLI wrapper below
      "zed-delta"
      "figma"
      # TODO Broken, investigate later
      # "figma-agent"
      "ghostty"
      "google-chrome"
      "google-drive"
      "hiddenbar"
      "karabiner-elements"
      "livebook"
      "microsoft-office"
      "pi-roam"
      "slack"
      "tailscale-app"
      "zoom"
    ];

    masApps = {
      "1Password for Safari" = 1569813296;
    };
  };

  # Auto upgrade nix package and the daemon service.
  services = {
    # Tailscale installed via homebrew cask
    tailscale.enable = false;

    skhd = {
      enable = false;
      skhdConfig = builtins.readFile ../../config/skhd/skhdrc;
    };
    yabai = {
      enable = false;
      config = {
        layout = "bsp";
        top_padding = 10;
        bottom_padding = 10;
        left_padding = 10;
        right_padding = 10;
        window_gap = 10;
      };
    };
  };

  networking = {
    knownNetworkServices = [
      "Wi-Fi"
      "Thunderbolt Bridge"
      "iPhone USB"
      "Tailscale"
    ];
  };

  # Set Git commit hash for darwin-version.
  # system.configurationRevision = self.rev or self.dirtyRev or null;

  system = {
    # Used for backwards compatibility, please read the changelog before changing.
    # $ darwin-rebuild changelog
    stateVersion = 4;

    # Following line should allow us to avoid a logout/login cycle when rebuilding
    # activationScripts.postUserActivation.text = ''
    #   /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    # '';

    primaryUser = "shuo";

    keyboard = {
      enableKeyMapping = true;
      remapCapsLockToControl = true;
    };

    defaults = {
      dock = {
        autohide = true;
        autohide-delay = 0.0;
        autohide-time-modifier = 0.2;
        orientation = "bottom";
      };

      loginwindow = {
        GuestEnabled = false;
        # If I'm logged in, require password to shutdown/poweroff/restart
        ShutDownDisabledWhileLoggedIn = true;
        PowerOffDisabledWhileLoggedIn = true;
        RestartDisabledWhileLoggedIn = true;
      };

      NSGlobalDomain = {
        _HIHideMenuBar = false;
        AppleShowScrollBars = "Always";
        AppleShowAllExtensions = true;
        # Reverse scroll direction
        "com.apple.swipescrolldirection" = false;
      };

      controlcenter = {
        BatteryShowPercentage = true;
      };

      menuExtraClock = {
        ShowSeconds = true;
      };

      CustomUserPreferences = {
        # Use this to set arbitrary custom preferences not yet supported by nix-darwin
        # See https://github.com/LnL7/nix-darwin/blob/master/modules/system/defaults/CustomPreferences.nix
        # and https://medium.com/@zmre/nix-darwin-quick-tip-activate-your-preferences-f69942a93236
        "com.apple.symbolichotkeys.AppleSymbolicHotKeys" = {
          "64" = {
            enabled = true;
            value = {
              parameters = [
                32
                49
                524288
              ];
              type = "standard";
            };
          };
        };
      };
    };
  };

  nix = {
    # Let determinate handle nix management. See https://determinate.systems/posts/nix-darwin-updates/
    enable = false;

    # nix.package = pkgs.nix;

    # Necessary for using flakes on this system.
    settings = {
      trusted-users = [
        "root"
        "shuo"
      ];
    };
    #gc = {
    #  automatic = true;
    #  options = "--delete-older-than 7d";
    #};
  };

  # The platform the configuration will be used on.
  nixpkgs.hostPlatform = "aarch64-darwin";

  # Allow installing proprietary apps such as 1Password and Chrome
  nixpkgs.config.allowUnfree = true;

  # Enable Touch ID for sudo, instead of entering password.
  security.pam.services.sudo_local.touchIdAuth = true;
  # Reattach to the user session so Touch ID works under tmux/herdr.
  security.pam.services.sudo_local.reattach = true;
}
