# Timezone, locale and console keymap. X11 is not used, so the keymap here only
# affects the TTY; Hyprland sets the layout in home/programs/extra/hyprland.lua.
_: {
  time.timeZone = "Europe/London";

  i18n = {
    defaultLocale = "en_GB.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = "en_GB.UTF-8";
      LC_IDENTIFICATION = "en_GB.UTF-8";
      LC_MEASUREMENT = "en_GB.UTF-8";
      LC_MONETARY = "en_GB.UTF-8";
      LC_NAME = "en_GB.UTF-8";
      LC_NUMERIC = "en_GB.UTF-8";
      LC_PAPER = "en_GB.UTF-8";
      LC_TELEPHONE = "en_GB.UTF-8";
      LC_TIME = "en_GB.UTF-8";
    };
  };

  # X11 is not enabled, so the console is the only place this system needs a
  # keymap; Hyprland sets its own layout in home/programs/extra/hyprland.lua.
  console.keyMap = "uk";
}
