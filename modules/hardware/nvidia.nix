# NVIDIA driver, latest branch with the open kernel modules and modesetting.
# `hardware.graphics.enable` is what provides the userspace GL/Vulkan stack and
# 32-bit support for gaming (Hardware/graphics, not the old `opengl` option).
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
