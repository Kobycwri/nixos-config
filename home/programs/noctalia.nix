# Noctalia: the bar, launcher, control centre and notifications. Installed from
# the `noctalia` flake input rather than nixpkgs to track upstream. Hyprland
# starts it and drives it over IPC from extra/hyprland.lua.
{inputs, ...}: {
  imports = [
    inputs.noctalia.homeModules.default
  ];

  programs.noctalia = {
    enable = true;
  };
}
