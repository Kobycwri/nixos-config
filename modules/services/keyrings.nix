# GNOME Keyring, unlocked at login through PAM so applications can store
# credentials (Steam, Chromium, network shares). Seahorse (the keyring GUI) is
# deliberately not installed.
_: {
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.login.enableGnomeKeyring = true;
}
