# Editor and toolchain: Zed with every language server, formatter and debugger
# it needs supplied by Nix instead of downloaded at runtime. `extraPackages`
# only reaches Zed's own PATH, so anything also used in a terminal is repeated
# in `home.packages` at the bottom.
{
  pkgs,
  lib,
  ...
}: {
  programs.zed-editor = {
    enable = true;
    # Put `zeditor --wait` in EDITOR and VISUAL, so CLI tools such as git open
    # files in Zed and wait until the editor closes them.
    defaultEditor = true;
    # Only written into settings.json as auto_install_extensions: Zed fetches
    # these from its marketplace on first launch, so they are not part of
    # flake.lock and need network on a fresh account.
    extensions = ["nix" "luau" "lua"];

    # Exposed on Zed's own PATH so its built-in tooling and LSPs find them
    # without nix-ld (which only serves binaries run outside the sandbox).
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
      # Force Zed to use Nix's Node instead of downloading an FHS binary
      node = {
        path = lib.getExe pkgs.nodejs;
        npm_path = lib.getExe' pkgs.nodejs "npm";
      };

      languages = {
        Nix = {
          language_servers = ["nixd" "!nil"];
          # The same formatter `alejandra --check` in scripts/check.sh
          # enforces, so saving in Zed cannot break the formatting check.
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

        # The same global for the Luau server, so extra/hyprland.lua does not
        # show every hl.* call as one when Zed resolves the file as Luau.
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

  # `extraPackages` only puts tools inside Zed's own wrapper.
  # Put anything you also want to run in your normal terminal here:
  home.packages = with pkgs; [
    go
    python3
    ruff
  ];
}
