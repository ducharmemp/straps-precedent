{
  description = "Project convention search with source citations for straps.nvim";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/3ec636362e1816bc2f0888fa0fa2c69f1bc9e504";
  inputs.straps = { url = "github:ducharmemp/straps/0704ecb53698debee302fe6fe0e3710ce46d6432"; flake = false; };
  outputs = { self, nixpkgs, straps }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
    in {
      checks = nixpkgs.lib.genAttrs systems (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in {
          tests = pkgs.runCommand "straps-precedent-tests" { nativeBuildInputs = [ pkgs.neovim pkgs.ripgrep ]; } ''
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
        });
    };
}
