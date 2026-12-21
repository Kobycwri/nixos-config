# Amethyst Mod Manager: Linux-native mod manager from nixpkgs. Declaring its
# NXM handler here keeps Nexus "Mod Manager Download" links working after a
# switch, instead of depending on the handler files Amethyst writes into home.
# The desktop file name and contents match what Amethyst's nxm_handler.py
# writes, so its startup check leaves the managed copy in place.
{pkgs, ...}: {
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
}
