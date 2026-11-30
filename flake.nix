{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-lib.url = "github:nix-community/nixpkgs.lib";
    systems.url = "github:nix-systems/default";
    flake-utils = {
      url = "github:numtide/flake-utils";
      inputs.systems.follows = "systems";
    };
    antigravity-nix = {
      url = "github:jacopone/antigravity-nix";
      inputs.flake-utils.follows = "flake-utils";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.systems.follows = "systems";
    };
    codex-cli = {
      url = "github:sadjow/codex-cli-nix";
      inputs.flake-utils.follows = "flake-utils";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    nixflix = {
      url = "github:kiriwalawren/nixflix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    vscode-server = {
      url = "github:nix-community/nixos-vscode-server";
      inputs.flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs-lib";
    };
    nix-colors = {
      url = "github:misterio77/nix-colors";
      inputs.nixpkgs-lib.follows = "nixpkgs-lib";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Reminder: tend to `always-on.nix` when adding new inputs.
  };

  outputs = {
    self,
    nixpkgs,
    nixpkgs-unstable,
    antigravity-nix,
    claude-code,
    codex-cli,
    nixflix,
    nix-colors,
    vscode-server,
    lanzaboote,
    nixos-hardware,
    ...
  }: let
    system = "x86_64-linux";
    overlay-unstable = final: prev: {
      unstable = import nixpkgs-unstable {
        inherit system;
        config = {
          allowUnfree = true;
        };
        overlays = [
          (self: super: {
            ctranslate2 = super.ctranslate2.override {
              withMkl = true;
              withOneDNN = true;
              withOpenblas = false;
              mkl = super.mkl.override {
                enableStatic = true;
              };
            };
          })
        ];
      };
    };
    machineNames = [
      "iron"
      "mercury"
      "tin"
      "tungsten"
    ];
    hostKeys = {
      mercury = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKSyMQogWih9Tk8cpckwxP6CLzJxZqtg+qdFbXYbF9Sc";
      tin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHYdHpGj0w2iRMKgyDSmJuk7oEJHQHWMOavKMyrB/uQB";
    };
    mkSystem = machineName: {
      name = machineName;
      value = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit hostKeys;
          inherit machineName;
          inherit machines;
          inherit nixos-hardware;
          yubikeys = [
            "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIG1XG551t2Yb8ryQ/lGRJXhfnWwz3B/MmOjMoz7x3G9iAAAABHNzaDo= blue"
            "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAICDUZrPTStLzzGeHC+c81L4u1B47CwOW3N3HRfM/2tzvAAAABHNzaDo= green"
          ];
          inherit nix-colors;
          nixServePort = 5383;
          atGmail = address: "${address}@gmail.com";
        };
        modules = [
          # Moonshine's NixOS module is available in the pinned unstable input. Remove after upgrading to 26.11.
          (nixpkgs-unstable + "/nixos/modules/services/networking/moonshine.nix")
          vscode-server.nixosModules.default
          lanzaboote.nixosModules.lanzaboote
          ./modules/initrd-network-access.nix
          ./modules/surveillance.nix
          ./modules/nfs-exports.nix
          ./modules/palette.nix
          ./modules/wifi-interface.nix
          ./mixins/core.nix
          (./machines/${machineName} + ".nix")
          {
            nix.registry = {
              nixpkgs.flake = nixpkgs;
              nixpkgs-unstable.flake = nixpkgs-unstable;
            };
            nixpkgs.overlays = [
              overlay-unstable
              (final: prev: {
                google-antigravity-cli = antigravity-nix.packages.${system}.google-antigravity-cli;
                claude-code = claude-code.packages.${system}.default;
                codex = codex-cli.packages.${system}.default;
                maintainerr = nixflix.packages.${system}.maintainerr;
              })
            ];
            system.configurationRevision = self.rev or "dirty";
          }
        ];
      };
    };
    machines = builtins.listToAttrs (map mkSystem machineNames);
  in {
    nixosConfigurations = machines;
  };
}
