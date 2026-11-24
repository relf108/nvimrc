{
  description = "Isolated Neovim tools and mutable Python project environments";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      defaultPythonVersion = "3.13";
      supportedPythonVersions = [
        "3.11"
        "3.12"
        "3.13"
        "3.14"
      ];
      pythonSuffix = version: nixpkgs.lib.replaceStrings [ "." ] [ "" ] version;
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forEachSupportedSystem =
        f:
        nixpkgs.lib.genAttrs supportedSystems (
          system:
          f {
            pkgs = import nixpkgs { inherit system; };
          }
        );
    in
    {
      devShells = forEachSupportedSystem (
        { pkgs }:
        let
          editorPython = pkgs.python314.withPackages (ps: [
            ps.pynvim
            ps.debugpy
          ]);
          editorShell = {
            packages = [
              editorPython
              pkgs.ruff
              pkgs.ty
              pkgs.uv
            ];
            NVIM_PYTHON_HOST_PROG = "${editorPython}/bin/python";
          };
          projectShell =
            version:
            let
              python = pkgs.${"python${pythonSuffix version}"};
            in
            pkgs.mkShell (
              editorShell
              // {
                shellHook = ''
                  # Use the calling directory, not the flake's Nix store path.
                  if [ ! -e .venv ]; then
                    uv venv --python ${python.interpreter} .venv || return 1
                  fi
                  if [ ! -f .venv/bin/activate ] || [ ! -x .venv/bin/python ]; then
                    echo "Existing .venv is not usable; move it aside and re-enter the shell." >&2
                    return 1
                  fi
                  if ! .venv/bin/python -c 'import sys; sys.exit(sys.version_info[:2] != (${nixpkgs.lib.replaceStrings [ "." ] [ ", " ] version}))'; then
                    echo "Existing .venv does not use Python ${version}; move it aside and re-enter the shell." >&2
                    return 1
                  fi
                  . .venv/bin/activate
                '';
              }
            );
        in
        {
          default = pkgs.mkShell editorShell;
          project = projectShell defaultPythonVersion;
        }
        // builtins.listToAttrs (
          map (version: {
            name = "project-${pythonSuffix version}";
            value = projectShell version;
          }) supportedPythonVersions
        )
      );
    };
}
