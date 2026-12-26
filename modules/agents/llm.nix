# Local inference: llama.cpp CUDA build and the `llm` launcher.
# Background: docs/agents.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {
    pkgs,
    localBuild,
    ...
  }: {
    home.packages = [
      # Local build: mold + 32 KiB tcache (no mimalloc: it crashes nvcc's cicc).
      (localBuild pkgs pkgs.llama-cpp-cuda)
      # On PATH as `llm`; the script is also linked into ~/.scripts.
      (pkgs.writeShellScriptBin "llm" ''
        exec "${./scripts/llm.sh}" "$@"
      '')
    ];

    home.file.".scripts/llm.sh".source = ./scripts/llm.sh;
  };
}
