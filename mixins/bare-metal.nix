{
  config,
  lib,
  nix-colors,
  pkgs,
  ...
}: {
  config = {
    boot = {
      initrd.systemd = {
        emergencyAccess = config.users.users.root.hashedPassword;
        network.enable = true;
      };
      loader.systemd-boot.memtest86.enable = true;
    };

    console = {
      packages = with pkgs; [
        powerline-fonts
      ];
      font = "${pkgs.powerline-fonts}/share/consolefonts/ter-powerline-v16n.psf.gz";
      colors = with config.palette; [
        background
        red
        green
        yellow
        blue
        magenta
        cyan
        foreground
        black
        "ff0000"
        "00ff00"
        "ffff00"
        "0000ff"
        "ff00ff"
        "00ffff"
        white
      ];
    };

    environment.systemPackages = with pkgs; [
      iw
      keylight-cli
      lm_sensors
      powertop
      sbctl
      smartmontools
      stress
    ];

    fonts = {
      fontconfig.enable = true;
      packages = with pkgs; [
        fira
        font-awesome_6
      ];
    };

    hardware = {
      enableRedistributableFirmware = true;
      logitech.wireless.enable = true;
    };

    services = {
      bootvine.enable = true;
      fwupd.enable = true;

      kmscon = {
        enable = true;
        config =
          {
            font-name = "Fira Mono for Powerline, Font Awesome 6 Free";
            font-size = 32;
            hwaccel = true;
            palette = "custom";
          }
          // lib.mapAttrs' (name: hex:
            lib.nameValuePair "palette-${name}" (nix-colors.lib.conversions.hexToRGBString ", " hex))
          config.palette;
      };

      logind.settings.Login = {
        HandlePowerKey =
          if builtins.elem "nohibernate" config.boot.kernelParams
          then "suspend"
          else "suspend-then-hibernate";
        HandlePowerKeyLongPress = "poweroff";
      };

      smartd = {
        enable = true;
        extraOptions = [
          "-A /var/log/smartd/"
          "--interval=3600"
        ];
      };
    };
  };
}
