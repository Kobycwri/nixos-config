# NVIDIA driver: latest branch, open kernel modules, modesetting.
# Background: docs/host.md
_: {
  services.xserver.videoDrivers = ["nvidia"];

  hardware = {
    nvidia = {
      modesetting.enable = true;
      open = true;
      branch = "latest";
    };

    graphics.enable = true;
  };
}
