# Amethyst Mod Manager plus the managed NXM handler for Nexus downloads.
# Background: docs/gaming.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    home.packages = [pkgs.amethyst-mod-manager];

    xdg.dataFile."applications/amethystmodmanager-nxm.desktop" = {
      force = true;
      text = ''
        [Desktop Entry]
        Type=Application
        Name=Amethyst Mod Manager (NXM Handler)
        Comment=Handle nxm:// download links from Nexus Mods
        Exec=amethyst-mod-manager --nxm %u
        Terminal=false
        NoDisplay=true
        MimeType=x-scheme-handler/nxm;
        Categories=Game;
      '';
    };

    xdg.mimeApps = {
      enable = true;
      defaultApplications."x-scheme-handler/nxm" = "amethystmodmanager-nxm.desktop";
      associations.added."x-scheme-handler/nxm" = ["amethystmodmanager-nxm.desktop"];
    };
  };
}
