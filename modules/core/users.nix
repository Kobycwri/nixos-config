# The one interactive account. Home-manager attaches to it from
# hosts/nixos/home-manager.nix; anything user-specific belongs under home/.
{pkgs, ...}: {
  users.users.main = {
    isNormalUser = true;
    description = "main";
    extraGroups = ["wheel"];
    shell = pkgs.nushell;
  };
}
