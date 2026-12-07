{pkgs, ...}: {
  users.users.main = {
    isNormalUser = true;
    description = "main";
    extraGroups = ["wheel"];
    shell = pkgs.nushell;
  };
}
