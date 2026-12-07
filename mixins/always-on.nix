{
  machineName,
  machines,
  nixServePort,
  pkgs,
  ...
}: {
  config = {
    services = {
      nix-serve = {
        enable = true;
        # The original nix-serve needs the Perl bindings that Nix dropped in 2.35.
        package = pkgs.nix-serve-ng;
        port = nixServePort;
        secretKeyFile = "/etc/nixos/secrets/${machineName}.nix-serve.secret-key";
      };
    };

    systemd.services.nixos-upgrade.serviceConfig.CPUWeight = 75;

    system.autoUpgrade = {
      enable = true;
      dates = "Mon *-*-* 04:40";
      flags = [
        "--update-input"
        "antigravity-nix"
        "--update-input"
        "claude-code"
        "--update-input"
        "codex-cli"
        "--update-input"
        "flake-utils"
        "--update-input"
        "lanzaboote"
        "--update-input"
        "nix-colors"
        "--update-input"
        "nixos-hardware"
        "--update-input"
        "nixpkgs"
        "--update-input"
        "nixpkgs-lib"
        "--update-input"
        "nixpkgs-unstable"
        "--update-input"
        "systems"
        "--update-input"
        "vscode-server"
        "--option"
        "extra-binary-caches"
        ''"${(builtins.concatStringsSep " " (builtins.attrValues (builtins.mapAttrs (mn: _cfg: "http://${mn}:${builtins.toString nixServePort}") machines)))}"''
      ];

      flake = "/etc/nixos";
      allowReboot = true;
      rebootWindow = {
        lower = "04:00";
        upper = "06:00";
      };
    };
  };
}
