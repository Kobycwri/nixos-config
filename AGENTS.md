# NixOS Project Instructions

## Guidelines
1. **Verify Options First:** Always use the `nixos` MCP tool to search and confirm option names in NixOS or Home Manager before writing module configurations.
2. **Formatting:** After editing any `.nix` file, always run `alejandra <filename>` to format it cleanly.
3. **Verification:** Always run `nixos-rebuild dry-build` to ensure there are no syntax or evaluation errors before reporting a task as complete.
4. **Command Lookup:** If a binary is missing, use `nix-locate bin/<name>` to find the providing Nixpkgs attribute.
5. **Security:** Do not inspect or read files outside this repository directory.
