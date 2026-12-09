# NVIDIA driver, latest branch with the open kernel modules and modesetting.
# `hardware.graphics.enable` is what provides the userspace GL/Vulkan stack
# (Hardware/graphics, not the old `opengl` option); its 32-bit half,
# `hardware.graphics.enable32Bit`, is enabled with the rest of the gaming
# packages in modules/gaming/default.nix.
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
