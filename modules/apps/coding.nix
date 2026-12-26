# Zed with Nix-supplied language servers and tools. Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {
    pkgs,
    lib,
    ...
  }: {
    programs.zed-editor = {
      enable = true;
      # `zeditor --wait` as EDITOR/VISUAL, so git waits for Zed to close.
      defaultEditor = true;
      # Fetched from Zed's marketplace on first launch (not in flake.lock).
      extensions = ["nix" "luau" "lua"];

      # On Zed's own PATH so its built-in tooling and LSPs find them.
      extraPackages = with pkgs; [
        # Needed by Zed itself (settings.json / built-in tooling)
        nodejs
        vscode-langservers-extracted

        # Go
        go
        gopls
        delve

        # Python
        basedpyright
        ruff

        # Luau
        luau-lsp
        stylua

        # Lua
        lua-language-server
        lua

        # Nix
        nixd
        alejandra
      ];

      userSettings = {
        # Use Nix's Node instead of downloading an FHS binary.
        node = {
          path = lib.getExe pkgs.nodejs;
          npm_path = lib.getExe' pkgs.nodejs "npm";
        };

        languages = {
          Nix = {
            language_servers = ["nixd" "!nil"];
            # Same formatter as the formatting check.
            formatter.external = {
              command = "alejandra";
              arguments = ["--quiet" "-"];
            };
          };
          Luau = {
            format_on_save = "on";
            formatter.external = {
              command = "stylua";
              arguments = ["-"];
            };
          };
          Lua = {
            format_on_save = "on";
            formatter.external = {
              command = "stylua";
              arguments = ["-"];
            };
          };
        };

        lsp = {
          lua-language-server = {
            settings = {
              Lua = {
                diagnostics = {
                  globals = ["hl"];
                };
              };
            };
          };

          # Same `hl` global so hyprland.lua resolves as Luau without errors.
          luau-lsp = {
            settings = {
              "luau-lsp" = {
                diagnostics = {
                  globals = ["hl"];
                };
              };
            };
          };
        };
      };
    };

    # Also on the terminal PATH, not only inside Zed's wrapper.
    home.packages = with pkgs; [
      go
      python3
      ruff
    ];
  };
}
