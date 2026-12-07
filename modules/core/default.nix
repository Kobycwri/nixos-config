{ pkgs, ... }:

{
  imports = [
    ./networking.nix
    ./secrets.nix
  ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.settings.auto-optimise-store = true;
  nixpkgs.config.allowUnfree = true;
  programs.nix-ld.enable = true;
  hardware.enableRedistributableFirmware = true;

  users.users."main" = {
    isNormalUser = true;
    description = "main";
    extraGroups = [ "wheel" ];
    shell = pkgs.nushell;
  };

  boot = {
    loader.systemd-boot.enable = true;
    loader.systemd-boot.configurationLimit = 10;
    loader.efi.canTouchEfiVariables = true;
    kernelPackages = pkgs.linuxPackages_cachyos;
    kernel.sysctl = {
      "kernel.sysrq" = 0;
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr3";
      "net.ipv4.tcp_mtu_probing" = 1;
    };
  };

  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";

  i18n.extraLocaleSettings = {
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

  services.xserver.xkb = {
    layout = "gb";
    variant = "";
  };

  console.keyMap = "uk";

  # Nushell test
  programs.nushell.enable = true;

  # Use the ever more smaller dash
  environment.binsh = "${pkgs.dash}/bin/dash";

  programs.starship = {
      enable = true;
      # You can customize settings directly in Nix if you want:
      settings = {
        add_newline = false; # Don't print an empty line before the prompt
        nix_shell = {
          symbol = "❄️ ";
          format = "via [$symbol\\($name\\)]($style) ";
        };
      };
    };

  environment.systemPackages = with pkgs; [
    wget
    git
    htop
    btop-cuda
    fastfetch
    nvtop
    android-tools
    unzip
    _7zz
    libarchive
    dust
    compsize
    dash
    bash
  ];
}
