# Creative desktop apps for the user. Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    home.packages = with pkgs; [
      gimp
      krita
    ];
  };
}
