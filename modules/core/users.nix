# The one interactive account. Home-manager attaches to it from
# hosts/nixos/home-manager.nix; anything user-specific belongs under home/.
{pkgs, ...}: {
  # Declared rather than left to the default: passwords are managed with
  # passwd at runtime, not from hashedPassword in this repo, so a rebuild must
  # not reset them.
  users.mutableUsers = true;

  users.users.main = {
    isNormalUser = true;
    description = "main";
    extraGroups = ["wheel"];
    shell = pkgs.nushell;
  };
}
