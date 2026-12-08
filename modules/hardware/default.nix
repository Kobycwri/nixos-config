# Hardware support that hosts/<host>/hardware.nix does not cover. Currently
# just the GPU driver; add a file per chipset here and import it below.
{...}: {
  imports = [
    ./nvidia.nix
  ];
}
