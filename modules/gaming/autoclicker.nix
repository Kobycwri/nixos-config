# Device access for theclicker (packaged in home/programs/default.nix, toggled
# by ~/.scripts/theclicker-toggle.sh).
{pkgs, ...}: {
  hardware.uinput.enable = true;

  # theclicker both reads this mouse and writes to /dev/uinput, so the user
  # needs uaccess ACLs on those nodes. The rules live in a file numbered below
  # 73 because systemd applies uaccess from 73-seat-late.rules, which is why
  # services.udev.extraRules (99-local.rules) is not usable here.
  services.udev.packages = [
    (pkgs.writeTextDir "etc/udev/rules.d/70-mouse-uaccess.rules" ''
      # This mouse only (vendor 18f8, product 1286)
      SUBSYSTEM=="input", KERNEL=="event*", ATTRS{idVendor}=="18f8", ATTRS{idProduct}=="1286", TAG+="uaccess"

      # uinput, for the synthetic clicks it emits
      SUBSYSTEM=="misc", KERNEL=="uinput", TAG+="uaccess"
    '')
  ];
}
