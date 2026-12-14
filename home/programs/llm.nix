# Local inference: llama.cpp's CUDA build plus the `llm` launcher
# (home/scripts/llm.sh), which picks a GGUF from ~/Models by preset name.
#
# `llama-cpp-cuda` is nixpkgs' own CUDA override of `llama-cpp`, so this needs
# no global `nixpkgs.config.cudaSupport`: that flag rebuilds every package that
# reads it, while this builds only the one. cache.nixos.org does not serve CUDA
# builds, so a nixpkgs bump recompiles it here — it is the llama.cpp tree, not
# CUDA itself, that compiles.
#
# The weights are deliberately not in the store (5-6 GB each, and they change
# without this config changing), so the launcher only looks them up.
{pkgs, ...}: {
  home.packages = [
    pkgs.llama-cpp-cuda
    # On PATH as `llm`, because a model is started from a terminal rather than
    # a keybind; home/scripts/default.nix also links the same script into
    # ~/.scripts.
    (pkgs.writeShellScriptBin "llm" ''
      exec "${../scripts/llm.sh}" "$@"
    '')
  ];
}
