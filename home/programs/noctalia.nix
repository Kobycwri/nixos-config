# Noctalia: the bar, launcher, control centre and notifications. Home Manager
# ships the module and the package comes from this flake's nixpkgs, so no extra
# input is needed. Hyprland starts it and drives it over IPC from
# extra/hyprland.lua.
{
  programs.noctalia = {
    enable = true;
  };
}
