# Everyday CLI tools and terminal programs for the user. Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    home.packages = with pkgs; [
      fastfetch
      nvtop
      dust
      # Yazi's `/` name search and `?` content search call fd and rg.
      fd
      ripgrep
      # Archives; 7zz backs Yazi's archive preview and extraction.
      ouch-rar
      # adb/fastboot for the user only.
      android-tools
    ];

    programs = {
      bat.enable = true;
      lazygit.enable = true;
      btop = {
        enable = true;
        # btop comes from the system as btop-cuda; this only writes its config.
        package = null;
      };
    };
  };
}
