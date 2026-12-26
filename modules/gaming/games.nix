# Non-Steam game launchers: Prism, Heroic, faugus-launcher, Quadra, both
# Nightcap clients and osu!lazer; imports the shared Proton/game runtime base.
# Background: docs/gaming.md
{
  config,
  pkgs,
  inputs,
  localBuild,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;
in {
  imports = [./base.nix];

  environment.systemPackages = with pkgs; [
    prismlauncher
    heroic
    faugus-launcher
    # No Wine here: Proton is the only way Windows games run.
    (localBuild pkgs inputs.quadra.packages.${system}.quadra)
    # Both Nightcap editions: the Mac client and the Android one (`mocktail`).
    inputs.nightcap.packages.${system}.default
    (localBuild pkgs inputs.nightcap-android.packages.${system}.default)
    # Release AppImage: it has score submission and multiplayer.
    osu-lazer-bin
  ];

  home-manager.users.${config.primaryUser} = _: {
    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        # Declare the Mac Nightcap handler; the Android entry stays in the menu.
        "x-scheme-handler/roblox" = "io.github.CoderDayton.nightcap-mac.desktop";
        "x-scheme-handler/roblox-player" = "io.github.CoderDayton.nightcap-mac.desktop";
      };
    };
  };
}
