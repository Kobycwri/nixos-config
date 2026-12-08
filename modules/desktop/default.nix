# Desktop stack: audio (pipewire), theming (stylix) and the Hyprland session.
# This group only enables the system side of Hyprland (compositor, portals,
# XWayland); the actual config, keybinds and window rules are the user's, in
# home/programs/extra/hyprland.lua.
{...}: {
  imports = [
    ./audio.nix
    ./themes.nix
    ./hyprland.nix
  ];
}
