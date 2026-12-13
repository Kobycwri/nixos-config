# uinput access for theclicker (packaged in home/programs/default.nix, toggled
# by ~/.scripts/theclicker-toggle.sh). The mouse-specific uaccess rule lives in
# hosts/nixos/peripherals.nix, because its vendor/product IDs belong to one
# machine.
{pkgs, ...}: {
  hardware.uinput.enable = true;

  # The rule lives in a file numbered below 73 because systemd applies uaccess
  # from 73-seat-late.rules, which is why services.udev.extraRules
  # (99-local.rules) is not usable here.
  services.udev.packages = [
    (pkgs.writeTextDir "etc/udev/rules.d/70-uinput-uaccess.rules" ''
      # uinput, for the synthetic clicks theclicker emits
      SUBSYSTEM=="misc", KERNEL=="uinput", TAG+="uaccess"
    '')
  ];
}
