# uinput access for theclicker (toggled by theclicker-toggle.sh); the mouse
# rule lives in hosts/nixos/peripherals.nix. Background: docs/gaming.md
{
  config,
  pkgs,
  ...
}: {
  hardware.uinput.enable = true;

  # Rule numbered below 73 (systemd applies uaccess at 73-seat-late.rules).
  services.udev.packages = [
    (pkgs.writeTextDir "etc/udev/rules.d/70-uinput-uaccess.rules" ''
      # uinput, for the synthetic clicks theclicker emits
      SUBSYSTEM=="misc", KERNEL=="uinput", TAG+="uaccess"
    '')
  ];

  home-manager.users.${config.primaryUser} = {config, ...}: {
    home.packages = [pkgs.theclicker];
    home.file.".scripts/theclicker-toggle.sh".source = ./scripts/theclicker-toggle.sh;

    # Launcher for theclicker-toggle.sh; the clicker is started from the app
    # launcher, not a keybind.
    xdg.desktopEntries.theclicker-toggle = {
      name = "Toggle Autoclicker";
      comment = "Start or stop theclicker (hold mouse side button to click)";
      exec = "${config.home.homeDirectory}/.scripts/theclicker-toggle.sh";
      icon = "input-mouse";
      terminal = false;
      categories = ["Utility"];
      settings.Keywords = "click;autoclicker;mouse;";
    };
  };
}
