_: {
  services.xserver.videoDrivers = ["nvidia"];

  hardware = {
    nvidia = {
      nvidiaSettings = true;
      modesetting.enable = true;
      powerManagement = {
        enable = false;
        finegrained = false;
      };
      open = true;
      branch = "latest";
    };

    graphics.enable = true;
  };
}
