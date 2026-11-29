# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  atGmail,
  config,
  hostKeys,
  lib,
  machineName,
  pkgs,
  ...
}: let
  sessionEnvironment = import ../lib/session-environment.nix;
  robotGoogleAccount = "n10614m";
  personalGoogleAccount = "bakhtiyarneyman";
  myEmail = atGmail personalGoogleAccount;
  robotEmail = atGmail robotGoogleAccount;
  hostEmailFrom = "${machineName} (${robotEmail})";
in {
  imports = [
    ./shpool.nix
    ../modules/auto-unlock.nix
    ../modules/journal-brief.nix
  ];

  config = {
    boot = {
      tmp.useTmpfs = true;
      kernel.sysctl."kernel.sysrq" = 1;
      # Use the systemd-boot EFI boot loader.
      loader = {
        efi.canTouchEfiVariables = true;
      };
      # Zswap needs backing swap; use zram on hosts without configured swap.
      zswap.enable = config.swapDevices != [];
    };
    zramSwap.enable = config.swapDevices == [];

    # i18n = {
    #   inputMethod = {
    #     enabled = "ibus";
    #     ibus.engines = with pkgs.ibus-engines; [ m17n ];
    #   };
    # };

    users = {
      mutableUsers = false;
      defaultUserShell = pkgs.fish;
      users.bakhtiyar = {
        description = "Bakhtiyar Neyman";
        homeMode = "701";
        isNormalUser = true;
        extraGroups = [
          "networkmanager"
          "wheel" # Enable ‘sudo’ for the user.
          "wireshark"
        ];
      };
    };
    environment = {
      systemPackages = with pkgs; [
        # System
        ntfs3g
        google-drive-ocamlfuse
        parted
        smem
        # Utilities
        wget
        lnav
        mkpasswd
        file
        unzip
        eza # Better ls.
        procs # Better ps.
        bat # Better cat.
        bottom # Better top.
        htop # Better top.
        fd # Better find.
        dust # Better du.
        sd # Better sed.
        xcp # Better cp.
        nethogs
        dig
        nmap
        socat
        lsof
        iperf3
        shell-genie
        github-cli
        ngrok
        jq
        perf
        openssl
        # Development
        google-antigravity-cli
        codex
        claude-permission-hook
        claude-code
        shfmt
        devenv
        # Nix
        # nixd
        nixos-shell
        nil
        alejandra
        # Shell packages
        fish
        peco
        # Hardware
        dmidecode
        fio # Disk benchmarking.
        mesa-demos # OpenGL information.
        inxi # System information.
        pciutils # lspci
        psmisc
        usbutils # lsusb
        # Privacy
        cryfs
      ];

      etc = {
        "aliases" = {
          text = ''
            root: ${myEmail}
          '';
          mode = "0644";
        };
        "avahi/services/unused".text = "";
      };
      sessionVariables = {
        CARGO_HOME = "/var/cache/cargo";
        npm_config_cache = "/var/cache/npm";
        STACK_ROOT = "/var/cache/stack";
      };
    };

    networking = {
      hostName = machineName;
      firewall = {
        enable = true;
        logRefusedConnections = true;
        checkReversePath = "loose";
      };
    };

    services = {
      automatic-timezoned.enable = true;

      avahi = {
        enable = true;
        # Important to resolve .local domains of printers, otherwise you get an error
        # like  "Impossible to connect to XXX.local: Name or service not known"
        nssmdns4 = false;
        openFirewall = true;
      };

      chrony.enable = true;

      gvfs.enable = true;

      iperf3.enable = true;

      journal-brief = {
        enable = true;
        settings = {
          priority = "err";
          email = {
            from = hostEmailFrom;
            to = atGmail "${personalGoogleAccount}+journal-brief";
            command = ''(cat <(echo "Subject: Journal brief") -) | ${pkgs.msmtp}/bin/msmtp -t'';
          };
          exclusions = [
            {
              MESSAGE = ["/Bluetooth: hci0: .*/"];
              SYSLOG_IDENTIFIER = ["kernel"];
            }
            # Corrected ECC/MCE reports are useful for long-term trend monitoring, but
            # should not page through journst or journal-brief. The generic context
            # lines are suppressed too; uncorrectable events should still have explicit
            # "uncorrected"/UE lines that remain visible.
            {
              MESSAGE = [
                "/^mce: \\[Hardware Error\\]: Machine check events logged$/"
                "/^\\[Hardware Error\\]: Corrected error, no action required\\.$/"
                "/^\\[Hardware Error\\]: CPU:[0-9]+ \\([0-9A-Fa-f]+:[0-9A-Fa-f]+:[0-9A-Fa-f]+\\) MC[0-9]+_STATUS\\[[^]]*\\bCE\\b[^]]*\\bCECC\\b[^]]*\\]: 0x[0-9A-Fa-f]+$/"
                "/^\\[Hardware Error\\]: Error Addr: 0x[0-9A-Fa-f]+$/"
                "/^\\[Hardware Error\\]: IPID: 0x[0-9A-Fa-f]+, Syndrome: 0x[0-9A-Fa-f]+$/"
                "/^\\[Hardware Error\\]: Unified Memory Controller Ext\\. Error Code: 0$/"
                "/^\\[Hardware Error\\]: cache level: [^,]+, tx: [^,]+, mem-tx: [^,]+$/"
                "/^EDAC MC[0-9]+: [0-9]+ CE on .*$/"
              ];
              SYSLOG_IDENTIFIER = ["kernel"];
            }
            {
              MESSAGE = ["/memory corrected error report/"];
              SYSLOG_IDENTIFIER = ["rasdaemon"];
            }
            {
              SYSLOG_IDENTIFIER = ["bluetoothd"];
            }
            {
              SYSLOG_IDENTIFIER = ["pipewire"];
              MESSAGE = [
                "/pw.node: (bluez_output.*) .* -> error (Received error event)/"
              ];
            }
            {
              SYSLOG_IDENTIFIER = ["pipewire"];
              MESSAGE = [
                "pipewire-pulse[12823]: mod.protocol-pulse: server 0x55b5e001ba20: failed to create client: Connection refused"
              ];
            }
            {
              SYSLOG_IDENTIFIER = ["dbus-broker-launch"];
              MESSAGE = [
                "/Ignoring duplicate name/"
              ];
            }
            {
              SYSLOG_IDENTIFIER = ["zrepl"];
              MESSAGE = [
                "/context canceled/"
              ];
            }
            {
              # gunicorn can't create its control socket in the read-only $HOME; harmless.
              _SYSTEMD_UNIT = ["immich-machine-learning.service"];
              MESSAGE = ["/.*Control server error: .*'/var/empty/\\.gunicorn'/"];
            }
            # The immich inclusion below brings in every line of these units;
            # keep only the below-err lines that report an error.
            {
              _SYSTEMD_UNIT = ["immich-server.service"];
              PRIORITY = ["4" "5" "6" "7"];
              MESSAGE = ["/(?!.*Unable to run job handler \\()/"];
            }
            {
              _SYSTEMD_UNIT = ["immich-machine-learning.service"];
              PRIORITY = ["4" "5" "6" "7"];
              MESSAGE = ["/(?!.*\\[ERROR\\] )/"];
            }
          ];
          inclusions = [
            # These applications print ERROR in the message but journald records
            # their stdout/stderr at info.
            {
              _SYSTEMD_UNIT = ["immich-server.service" "immich-machine-learning.service"];
            }
          ];
        };
      };

      journald.extraConfig = ''
        SystemMaxUse=512M
      '';

      nfs.server.importers = ["iron" "mercury"];

      openssh = {
        enable = true;
        settings = {
          AllowAgentForwarding = true;
          AcceptEnv = sessionEnvironment.ssh;
          StreamLocalBindUnlink = true;
        };
      };

      vscode-server.enable = true;
    };

    system = {
      # settings from avahi-daemon.nix where mdns is replaced with mdns4
      nssModules = pkgs.lib.optional (!config.services.avahi.nssmdns4) pkgs.nssmdns;
      nssDatabases.hosts = with pkgs.lib;
        optionals (!config.services.avahi.nssmdns4) (mkMerge [
          (mkBefore ["mdns4_minimal [NOTFOUND=return]"]) # before resolve
          (mkAfter ["mdns4"]) # after dns
        ]);
    };

    environment.etc = {
      "claude-code/CLAUDE.md".source = ../agents/AGENTS.md;

      "codex/config.toml".source = ../codex/config.toml;
    };

    systemd.tmpfiles.rules = [
      "L+ /home/bakhtiyar/.claude/commands - bakhtiyar users - /etc/nixos/claude/commands"
      "L+ /home/bakhtiyar/.claude/settings.json - bakhtiyar users - /etc/nixos/claude/settings.json"
      "e /tmp/claude-[0-9]* - - - cC:3d"
    ];

    systemd.services = {
      # Workaround for nm-online issues.
      # See: https://github.com/NixOS/nixpkgs/issues/180175
      NetworkManager-wait-online = {
        serviceConfig = {
          ExecStart = ["" "${pkgs.networkmanager}/bin/nm-online -q"];
        };
      };
    };

    programs = {
      atuin = {
        enable = true;
        daemon.enable = true;
        flags = ["--disable-up-arrow"];
        settings = {
          auto_sync = true;
          sync_frequency = "5m";
          sync_address = "https://api.atuin.sh";
        };
      };
      direnv.enable = true;

      fish = {
        enable = true;
        interactiveShellInit = with pkgs; let
          sourcePluginLoader = p: "source ${callPackage (../. + "/pkgs/fish/${p}.nix") {}}/loadPlugin.fish";
        in
          ''
            set -g color_status_nonzero_bg brred
            set -g color_status_nonzero_str white
            set -g glyph_status_nonzero 💀
          ''
          + lib.strings.concatMapStringsSep "\n" sourcePluginLoader [
            "peco"
            "themeAgnoster"
            "done"
            "humantime"
            "z"
            "getOpts"
          ]
          + ''

            source ${../scripts/init.fish}
          '';
      };

      git = {
        enable = true;
        config = {
          user = {
            email = myEmail;
            name = "Bakhtiyar Neyman";
          };
          alias = {
            plog = "log --graph --abbrev-commit --decorate --format=format:'%C(bold blue)%h%C(reset) - %C(bold green)(%ar)%C(reset) %C(white)%s%C(reset) %C(dim white)- %an%C(reset)%C(bold yellow)%d%C(reset)' --all";
          };
          credential = {
            "https://github.com/".username = "bakhtiyarneyman";
            "https://github.com/neurasium".username = "neurasium";
          };
          http.version = "HTTP/2";
          safe.directory = "/etc/nixos";
        };
        lfs.enable = true;
        package = pkgs.gitFull;
      };

      msmtp = {
        enable = true;
        setSendmail = true;
        defaults = {
          aliases = "/etc/aliases";
          port = 465;
          tls_trust_file = "/etc/ssl/certs/ca-certificates.crt";
          tls = "on";
          auth = "login";
          tls_starttls = "off";
        };
        accounts = {
          default = {
            host = "smtp.gmail.com";
            user = robotGoogleAccount;
            passwordeval = "${pkgs.coreutils-full}/bin/cat /etc/nixos/secrets/smtp.passphrase";
            from = hostEmailFrom;
          };
        };
      };

      nix-ld.enable = true;

      neovim = {
        enable = true;
        defaultEditor = true;
        viAlias = true;
      };

      ssh = {
        knownHosts = {
          iron = {
            hostNames = ["iron-tailscale"];
            publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOeAfprNGrQ2RfrDT81UxfTD/GfnOwz8gPzGppNiTw40";
          };
          iron-initrd = {
            hostNames = ["iron-initrd"];
            publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJZsOTJo1rw8XwP0ErdkXlRnGY5A6C7NtO93IXht2lNT";
          };
          mercury = {
            hostNames = ["mercury-tailscale"];
            publicKey = hostKeys.mercury;
          };
          tin.publicKey = hostKeys.tin;
          tungsten = {
            hostNames = ["bakhtiyar.zfs.rent"];
            publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFWtgyWNQ//nFGPEwdsUizf08UOL+EtFnergd2HgAkqy";
          };
        };
        extraConfig = ''
          Host *
            SendEnv ${lib.concatStringsSep " " sessionEnvironment.ssh}
        '';
      };

      whois.enable = true;

      wireshark.enable = true;
    };

    security = {
      doas.enable = true;
      polkit = {
        enable = true;
        adminIdentities = ["unix-user:bakhtiyar"];
        extraConfig = ''
          polkit.addRule(function(action, subject) {
            if (
              action.id == "org.freedesktop.fwupd.refresh-remote" &&
              subject.user == "fwupd-refresh"
            ) {
              return polkit.Result.YES;
            }
          });
        '';
      };
    };

    location.provider = "geoclue2";

    nix = {
      package = pkgs.unstable.nix;
      settings = {
        extra-substituters = [
          "https://ghcide-nix.cachix.org"
          "https://haskell-language-server.cachix.org"
          "https://hercules-ci.cachix.org"
        ];
        extra-trusted-public-keys = [
          "iron:OaC7pyOu4UcI9Fgp4Go1d5Qo2dChSjr0bTuCJqfgirc="
          "tin:1xuVbjflY1Z/kH6uEaeNivgLHYvORLli3r//baX6N78="
          "ghcide-nix.cachix.org-1:ibAY5FD+XWLzbLr8fxK6n8fL9zZe7jS+gYeyxyWYK5c="
          "haskell-language-server.cachix.org-1:juFfHrwkOxqIOZShtC4YC1uT1bBcq2RSvC7OMKx0Nz8="
          "hercules-ci.cachix.org-1:ZZeDl9Va+xe9j+KqdzoBZMFJHVQ42Uu/c/1/KMC5Lw0="
        ];
        trusted-users = ["root" "bakhtiyar"];
      };
      gc = {
        automatic = true;
        options = "--delete-older-than 14d";
      };
      extraOptions = ''
        experimental-features = nix-command flakes
      '';
    };

    nixpkgs = {
      config = {
        allowUnfree = true;
      };
      overlays = [
        (self: super: {
          chatgpt-desktop = self.callPackage ../pkgs/chatgpt-desktop.nix {};
          claude-permission-hook = self.callPackage ../pkgs/claude-permission-hook.nix {};
          devenv = self.unstable.devenv;
          discord = super.unstable.discord;
          github-cli = super.unstable.pkgs.github-cli;
          home-assistant = super.unstable.home-assistant;
          immich = super.unstable.immich;
          journal-brief = self.python3Packages.callPackage ../pkgs/journal-brief.nix {};
          # libfprint 1.94.100 adds support for the Microarray 3274:8012 reader.
          # Build with stable dependencies so fprintd and its PAM module do not
          # pull in a newer glibc from unstable.
          libfprint = self.callPackage "${self.unstable.path}/pkgs/by-name/li/libfprint/package.nix" {};
          # Use the core-probe branch until Commander Core probe selection is upstream.
          liquidctl = super.liquidctl.overridePythonAttrs (old: let
            version = "${old.version}+coreprobe";
          in {
            inherit version;
            src = self.fetchFromGitHub {
              owner = "bakhtiyarneyman";
              repo = "liquidctl";
              rev = "core-probe";
              hash = "sha256-j7Ye3prq7CoZ4klYJsOt3wLOBcRyLlGn3wechB7OTEA=";
            };
            env.SETUPTOOLS_SCM_PRETEND_VERSION = version;
          });
          ntopng = self.callPackage ../pkgs/ntopng.nix {};
          telegram-desktop = super.unstable.telegram-desktop;
          wyoming-faster-whisper = super.unstable.wyoming-faster-whisper;
          wyoming-openwakeword = self.unstable.wyoming-openwakeword;
          wyoming-piper = self.unstable.wyoming-piper;
        })
      ];
    };

    fonts = {
      fontDir.enable = true;
      packages = with pkgs; [
        powerline-fonts
      ];
    };
  };
}
