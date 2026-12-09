# SPDX-License-Identifier: MIT OR Apache-2.0
{
  description = "nixhomes — user homes as data: which home datasets a host carries, what is delivered into each, and the drives every consumer gets";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      forAllSystems = lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      # A pure library over a consumer's facts (no module, no package): `lib.homes.layout facts host`.
      lib.homes = import ./lib/homes.nix { };

      checks = forAllSystems (system: {
        homes-eval = import ./checks/homes-eval.nix { pkgs = nixpkgs.legacyPackages.${system}; };
      });

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}
