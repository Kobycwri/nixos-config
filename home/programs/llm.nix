# Local inference: llama.cpp's CUDA build plus the `llm` launcher
# (home/scripts/llm.sh), which picks a GGUF from ~/Models by preset name.
#
# `llama-cpp-cuda` is nixpkgs' own CUDA override of `llama-cpp`, so this needs
# no global `nixpkgs.config.cudaSupport`: that flag rebuilds every package that
# reads it, while this builds only the one. Nothing CUDA is served by
# cache.nixos.org (the CUDA EULA is unfree), so this compiles on this machine
# after every nixpkgs bump — which is why hosts/nixos/default.nix narrows CUDA to
# the GPU's single compute capability instead of nixpkgs' ten.
#
# The weights are deliberately not in the store (5-6 GB each, and they change
# without this config changing), so the launcher only looks them up.
{pkgs, ...}: let
  # The Nix daemon does not inherit session variables; opt this local source
  # build in to mold and a 32 KiB tcache during the build. It does not preload
  # mimalloc: that crashes nvcc's cicc.
  localBuild = drv:
    drv.overrideAttrs (old: {
      env =
        (old.env or {})
        // {
          NIX_CFLAGS_LINK = "-fuse-ld=mold";
          GLIBC_TUNABLES = "glibc.malloc.tcache_max=32768";
        };
      nativeBuildInputs = (old.nativeBuildInputs or []) ++ [pkgs.mold];
    });
in {
  home.packages = [
    (localBuild pkgs.llama-cpp-cuda)
    # On PATH as `llm`, because a model is started from a terminal rather than
    # a keybind; home/scripts/default.nix also links the same script into
    # ~/.scripts.
    (pkgs.writeShellScriptBin "llm" ''
      exec "${../scripts/llm.sh}" "$@"
    '')
  ];
}
