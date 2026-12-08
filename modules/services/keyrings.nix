# GNOME Keyring, unlocked at login through PAM so applications can store
# credentials (Steam, Chromium, network shares). Seahorse is the GUI for
# inspecting and removing entries.
_: {
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.login.enableGnomeKeyring = true;
  programs.seahorse.enable = true;
}
