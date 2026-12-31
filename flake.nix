{
  description = "Project convention search with source citations for straps.nvim";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/3ec636362e1816bc2f0888fa0fa2c69f1bc9e504";
  inputs.neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay/28cce910aab26a7b01f25205c1407b577f724acc";
  inputs.straps = { url = "github:ducharmemp/straps/0704ecb53698debee302fe6fe0e3710ce46d6432"; flake = false; };
  outputs = { self, nixpkgs, straps, ... }@inputs:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      nightlyPackages = system: inputs.neovim-nightly-overlay.inputs.nixpkgs.legacyPackages.${system}.extend (_: _: {
        neovim-unwrapped = inputs.neovim-nightly-overlay.packages.${system}.default;
      });
    in {
      checks = nixpkgs.lib.genAttrs systems (system:
        let
          mkTests = pkgs: pkgs.runCommand "straps-precedent-tests" { nativeBuildInputs = [ pkgs.neovim pkgs.ripgrep ]; } ''
            cp -r ${self} source
            chmod -R u+w source
            cd source
            export HOME="$TMPDIR/home" STRAPS_ROOT=${straps}
            mkdir -p "$HOME"
            nvim --clean --headless -c 'helptags doc' -c q
            nvim --clean --headless -l tests/run.lua </dev/null 2>&1 | tee output
            grep -q 'ASSERTIONS=[1-9]' output
            touch "$out"
          '';
        in {
          tests = mkTests nixpkgs.legacyPackages.${system};
        } // nixpkgs.lib.optionalAttrs (inputs.neovim-nightly-overlay.packages ? ${system}) {
          tests-nightly = mkTests (nightlyPackages system);
        });
    };
}
