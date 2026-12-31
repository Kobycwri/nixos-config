# yapfast: local patched build that notifies for other conversations even while
# yapfast is focused, and focuses its window from a Waybar tray click on
# Hyprland (Waybar sends no activation token). Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {
    pkgs,
    inputs,
    localBuild,
    ...
  }: let
    yapfast = localBuild pkgs (inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      patches =
        (old.patches or [])
        ++ [
          ./yapfast-notifications.patch
          ./yapfast-hyprland-focus.patch
        ];
    }));
  in {
    # yapfast compiles here; localBuild gives it mold and the build tcache.
    home.packages = [yapfast];
  };
}
