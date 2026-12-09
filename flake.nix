{
  description = "Reusable GitHub Actions workflows shared by furedea repositories";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    treefmt-config = {
      url = "github:furedea/treefmt-config/v0.1.0";
      # The modules take this repository's pkgs, so treefmt-config's own nixpkgs is never used.
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      treefmt-config,
    }:
    let
      inherit (nixpkgs) lib;
      # x86_64-linux is where the reusable nix-check workflow builds the checks.
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      treefmtFor =
        pkgs:
        pkgs.treefmt.withConfig [
          treefmt-config.modules.base
          treefmt-config.modules.docs
          treefmt-config.modules.shell
        ];
    in
    {
      formatter = forAllSystems treefmtFor;

      checks = forAllSystems (pkgs: {
        formatting = (treefmtFor pkgs).check self;
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            (treefmtFor pkgs)
            pkgs.commitlint
            pkgs.prek
          ];
          shellHook = ''
            prek install --quiet
          '';
        };
      });
    };
}
