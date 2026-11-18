{
  config,
  lib,
  pkgs,
  hostKeys,
  ...
}: let
  coreDiskIds = [
    "nvme-WD_BLACK_SN770_1TB_23051T800986"
    "nvme-WD_BLACK_SN770_1TB_22307Y440407"
  ];

  toPartitionId = diskId: partition: "${diskId}-part${toString partition}";
  toDevice = id: "/dev/disk/by-id/${id}";

  inherit (builtins) toString map foldl';
in {
  imports = [
    ../mixins/always-on.nix
    ../mixins/amd.nix
    ../mixins/bare-metal.nix
    ../mixins/brother-mfc-7820n.nix
    ../mixins/ecc.nix
    ../mixins/gui.nix
    ../mixins/neurasium.nix
    ../mixins/on-battery.nix
    ../mixins/tailscale.nix
    ../mixins/trusted.nix
    ../mixins/two-factor-auth.nix
    ../mixins/virtualization.nix
    ../mixins/whisper-server.nix
    ../mixins/zfs.nix
  ];

  config = {
    hardware.brightness = {
      upCommand = "${pkgs.python3}/bin/python3 /etc/nixos/elgato-keylight.py --ip 192.168.10.22 --change-brightness-by 5";
      downCommand = "${pkgs.python3}/bin/python3 /etc/nixos/elgato-keylight.py --ip 192.168.10.22 --change-brightness-by -5";
    };

    boot = {
      initrd = {
        availableKernelModules = [
          "ahci"
          "edac_mce_amd" # Not sure if it's needed. Added in attempt to fix rasdaemon.
          "ehci_pci"
          "nvme"
          "sd_mod"
          "usb_storage"
          "usbhid"
          "xhci_pci"
          "nct6775" # Motherboard sensors.
        ];
        network.access = {
          enable = true;
          tailscaleState = "/var/lib/tailscale/tailscaled.state";
        };
      };
      kernel = {
        sysctl = {
          "vm.swappiness" = 1;
        };
        # ROCm pins host memory through HMM, and amdgpu gives up with EAGAIN
        # after 1s of hmm_range_fault returning -EBUSY because the range was
        # invalidated mid-walk. With defrag=madvise, faulting a MADV_HUGEPAGE
        # buffer direct-compacts and migrates the buffer's own pages mid-pin,
        # so large hipHostMalloc calls stalled in 1s retries. "defer" leaves
        # huge page assembly to kcompactd instead (measured 521 MiB pin:
        # ~9s -> ~140ms).
        sysfs.kernel.mm.transparent_hugepage.defrag = "defer";
      };
      kernelParams = ["zfs.zfs_arc_max=17179869184"];
      loader = {
        efi.efiSysMountPoint = "/boot1";
        systemd-boot = {
          enable = true;
        };
      };
      zfs.requestEncryptionCredentials = ["fast/nixos"];
    };

    environment = {
      systemPackages = with pkgs; [
        liquidctl
        texliveFull
        tex-fmt
        # Build packages for `tin` to pickup from cache.
        jellyfin-ffmpeg
        unstable.wyoming-faster-whisper
      ];
      variables = {
        LIBVA_DRIVER_NAME = "radeonsi";
      };
    };

    fileSystems = let
      fss = {
        "/" = {
          device = "fast/nixos/root";
          fsType = "zfs";
        };
        "/etc/nixos" = {
          device = "fast/nixos/etc-nixos";
          fsType = "zfs";
          neededForBoot = true;
        };
        "/var" = {
          device = "fast/nixos/var";
          fsType = "zfs";
        };
        "/var/cache" = {
          device = "fast/nixos/var/cache";
          fsType = "zfs";
        };
        "/var/lib" = {
          device = "fast/nixos/var/lib";
          fsType = "zfs";
        };
        "/var/log" = {
          device = "fast/nixos/var/log";
          fsType = "zfs";
        };
        "/var/tmp" = {
          device = "fast/nixos/var/tmp";
          fsType = "zfs";
        };
      };
      insertBootFilesystem = fss: diskPos: let
        diskId = builtins.elemAt coreDiskIds (diskPos - 1);
        partitionId = toPartitionId diskId 1;
      in
        fss
        // {
          "/boot${builtins.toString diskPos}" = {
            device = toDevice partitionId;
            fsType = "vfat";
          };
        };
    in
      foldl' insertBootFilesystem fss [1 2];

    hardware.graphics.extraPackages = [
      pkgs.rocmPackages.clr.icd
    ];

    networking = {
      firewall = {
        allowedTCPPorts = [52285];
        allowedUDPPorts = [52285];
      };
      hostId = "a7a93500";
      kernelModules = ["mt7921e" "r8169"];
      networkmanager.enable = true;
      wifiInterface = "wlp12s0";
      wireguard.interfaces.mullvad.ips = [
        "10.64.137.141/32"
        "fc00:bbbb:bbbb:bb01::1:898c/128"
      ];
    };
    programs = {
      i3status-rust = {
        batteries = [
          {
            model = "CP1500AVRLCDa";
            icon = "";
          }
        ];
        extraBlocks = [
          {
            block = "amd_gpu";
            device = "card1";
            format = " $icon ^icon_cpu $utilization.eng(width:3) ";
            format_alt = " $icon ^icon_memory_mem $vram_used_percents.eng(width:3) ";
            interval = 1;
            click = [
              {
                button = "left";
                cmd = "${pkgs.alacritty}/bin/alacritty -e ${pkgs.amdgpu_top}/bin/amdgpu_top";
              }
            ];
          }
        ];

        temperature = {
          chip = "k10temp-*";
          idle = 50;
        };
      };
      java.enable = true;
      sway = {
        extraSessionCommands = ''
          export WLR_NO_HARDWARE_CURSORS=1
        '';
      };
    };

    systemd.tmpfiles.rules = [
      "d ${config.services.ollama.models} 0700 ${config.services.ollama.user} ${config.services.ollama.group} -"
    ];

    systemd.services = {
      commander-core-fan-curves = {
        description = "Set Commander CORE front intake fan curves";
        wantedBy = ["multi-user.target"];
        before = ["openrgb.service"];
        # Keep the completed setup across OpenRGB restarts and rebuilds.
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          TimeoutStartSec = "60s";
        };
        preStart = ''
          # Discovery does not change the controller's operating mode. Wait for
          # USB enumeration without repeatedly initializing the pump/lighting.
          for ((attempt = 0; attempt < 30; attempt++)); do
            if [[ -n "$(${pkgs.liquidctl}/bin/liquidctl --vendor 0x1b1c --product 0x0c1c list)" ]]; then
              exit 0
            fi
            sleep 1
          done
          echo "Commander CORE did not appear within 30 seconds" >&2
          exit 1
        '';
        script = ''
          # Sensor 1 is the external probe attached to the RX 9070 XT heatsink fins.
          # Pairs are fin temperature (C), PWM duty (%), not GPU junction temperature.
          # Keep baseline case airflow for the CPU/RAM; reach full intake at 60 C.
          for fan in fan1 fan2; do
            ${pkgs.liquidctl}/bin/liquidctl --vendor 0x1b1c --product 0x0c1c --temperature-sensor 1 \
              set "$fan" speed 35 35 40 40 45 55 50 70 55 85 60 100
          done
        '';
      };
      openrgb = {
        requires = ["commander-core-fan-curves.service"];
        after = ["commander-core-fan-curves.service"];
      };
      whisper-server.environment = {
        # q5_0 holds 866 MiB of VRAM, leaving ~80 MiB beside Ollama at
        # OLLAMA_CONTEXT_LENGTH 49152. With LLAMA_ARG_FIT off, an Ollama
        # model reload fails once other VRAM use grows past that margin.

        # Vulkan enumerates the Raphael iGPU first; expose only the 9070 XT.
        MESA_VK_DEVICE_SELECT = "1002:7550";
        MESA_VK_DEVICE_SELECT_FORCE_DEFAULT_DEVICE = "1";
      };
    };

    services = {
      hardware.openrgb = {
        enable = true;
        # OpenRGB 1.1 adds the RX 9070 XT Steel Legend controller.
        # The patch drives single-color updates through the controller's
        # all-channel mode; its static mode flashes when updated often.
        package = with pkgs.unstable;
          (openrgb.overrideAttrs (old: {
            patches = old.patches ++ [../pkgs/openrgb-asrock-gpu-all-channels-mode.patch];
          })).withPlugins [
            openrgb-plugin-effects
            openrgb-plugin-hardwaresync
            (pkgs.unstable.callPackage ../pkgs/openrgb-plugin-httphook.nix {})
          ];
      };

      ollama = {
        enable = true;
        # The patch forces a local build, so compile kernels for the 9070 XT only.
        package = (pkgs.unstable.ollama-rocm.override {rocmGpuTargets = ["gfx1201"];}).overrideAttrs (old: {
          patches = (old.patches or []) ++ [../pkgs/ollama-discovery-static-cache.patch];
        });
        # A static user keeps ownership of /ollama-models
        # stable, since it lies outside the state directory systemd manages.
        user = "ollama";
        models = "/ollama-models";
        environmentVariables = {
          # Ollama picks dio only for integrated GPUs, leaving discrete ones on
          # mmap. On ZFS, mmap pages are filled by a single thread copying from
          # ZFS buffers into a separate page-cache copy, fault by fault, which
          # is CPU-bound and leaves the model in DRAM. dio reads large chunks
          # straight into the loader's buffers.
          LLAMA_ARG_LOAD_MODE = "dio";
          # The context below is sized to fit, so skip llama-server's ~0.4 s
          # memory-fit probe on every load. If VRAM ever runs short, loading
          # fails instead of silently moving layers to the CPU. With fit off,
          # pin the layer count instead of leaving it to "auto".
          LLAMA_ARG_FIT = "off";
          LLAMA_ARG_N_GPU_LAYERS = "all";
          OLLAMA_KV_CACHE_TYPE = "q8_0";
          # Ollama defaults to a 4096-token context on a 16 GiB card, which
          # long chats exhaust, truncating replies to a few hundred tokens.
          # Qwen3.8-27B UD-Q3_K_XL uses ~13.5 GiB of the 9070 XT at 4096;
          # its KV cache (16 attention layers) costs 64 KiB/token at f16 and
          # ~34 KiB/token at q8_0. llama-server's fitter reserves ~1.9 GiB of
          # VRAM (including the vision projector's worst case) and moves
          # layers to the CPU when the rest doesn't fit: 65536 overshot by
          # ~390 MiB and ran 63/66 layers on the GPU. 49152 is the largest
          # 16K multiple that stays fully on the GPU within that reserve.
          OLLAMA_CONTEXT_LENGTH = "49152";
        };
      };

      nfs.server = {
        enable = true;
        boundExports = {
          home = "/home/bakhtiyar";
        };
      };

      open-webui = {
        enable = true;
        # Fill Open WebUI's empty static/loader.js hook with a script that
        # preloads the model when a draft starts. The frontend is copied, not
        # rebuilt: symlinks won't do, since Starlette refuses to serve files
        # that resolve outside FRONTEND_BUILD_DIR. Open WebUI copies static/
        # from there on start.
        package = let
          inherit (pkgs.open-webui) frontend;
          frontendWithPreload = pkgs.runCommand "${frontend.name}-preload" {} ''
            cp -r --no-preserve=mode ${frontend}/share/open-webui $out
            cp ${../pkgs/open-webui-preload.js} $out/static/loader.js
          '';
        in
          pkgs.open-webui.overridePythonAttrs (old: {
            makeWrapperArgs = old.makeWrapperArgs ++ ["--set FRONTEND_BUILD_DIR ${frontendWithPreload}"];
          });
        host = "0.0.0.0";
        port = 11435;
        environment = {
          # Read every admin setting from the environment instead of the
          # database, so Nix is the only source of truth. Users, chats and
          # workspace items stay in the database. Settings changed in the UI
          # last until the next restart. MFA refuses to run in this mode.
          ENABLE_PERSISTENT_CONFIG = "False";
          ENABLE_SIGNUP = "False";
        };
      };

      tailscale.serve = {
        enable = true;
        # Raw ServeConfig instead of `services`: set-config turns
        # "tcp:443" = "http://..." into plain HTTP on 443
        # (https://github.com/tailscale/tailscale/issues/18381).
        configFile = pkgs.writeText "tailscale-serve.json" (builtins.toJSON {
          Services."svc:ai" = {
            TCP."443".HTTPS = true;
            Web."ai.orkhon-mohs.ts.net:443".Handlers."/".Proxy = "http://localhost:11435";
          };
        });
      };

      journal-brief.settings.exclusions = [
        # The iGPU repeats these handled LTTPR capability fallbacks on display wake.
        # journst shares this exclusion list; keep other AMDGPU errors visible.
        # TODO: fix this when upstream demotes the severity of this message error to info.
        {
          SYSLOG_IDENTIFIER = ["kernel"];
          MESSAGE = [
            "/^amdgpu [0-9a-f:.]+: \\[drm\\] \\*ERROR\\* lttpr_caps phy_repeater_cnt is 0x0, forcing it to 0x80\\.$/"
            "/^amdgpu [0-9a-f:.]+: \\[drm\\] \\*ERROR\\* LTTPR count is nonzero but invalid lane count reported\\. Assuming no LTTPR present\\.$/"
          ];
        }
        # It's some USB hub internal to the ASRock B650E PG Riptide.
        {
          MESSAGE = ["hub 8-0:1.0: config failed, hub doesn't have any ports! (err -19)"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        # This stems from remapping the PrintScreen key on the MX Keys keyboard. The remapping
        # works, so probably it's an issue with timing, i.e. this rule runs before we connect to
        # the keyboard via wireless/usb.
        {
          MESSAGE = ["event4: Failed to call EVIOCSKEYCODE with scan code 0x70049, and key code 99: Invalid argument"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          CODE_FILE = ["src/login/logind-core.c"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          CODE_FILE = ["src/core/job.c"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE_ID = ["fc2e22bc-6ee6-47b6-b907-29ab34a250b1"];
          SYSLOG_IDENTIFIER = ["systemd-coredump"];
        }
        {
          MESSAGE = ["Failed to connect to coredump service: Connection refused"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = ["src/profile.c:ext_io_disconnected() Unable to get io data for Hands-Free Voice gateway: getpeername: Transport endpoint is not connected (107)"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = ["Gdm: Failed to contact accountsservice: Error calling StartServiceByName for org.freedesktop.Accounts: Refusing activation, D-Bus is shutting down."];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = ["DMAR: [Firmware Bug]: No firmware reserved region can cover this RMRR [0x000000003e2e0000-0x000000003e2fffff], contact BIOS vendor for fixes"];
          SYSLOG_IDENTIFIER = ["kernel"];
        }
        {
          MESSAGE = ["x86/cpu: SGX disabled by BIOS."];
          SYSLOG_IDENTIFIER = ["kernel"];
        }
        {
          MESSAGE = ["plymouth-quit.service: Service has no ExecStart=, ExecStop=, or SuccessAction=. Refusing."];
          SYSLOG_IDENTIFIER = ["systemd"];
        }
        {
          MESSAGE = ["event10: Failed to call EVIOCSKEYCODE with scan code 0x7c, and key code 190: Invalid argument"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          CODE_FILE = ["../src/modules/module-x11-bell.c"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = ["gkr-pam: unable to locate daemon control file"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = ["GLib: Source ID 2 was not found when attempting to remove it"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = ["GLib-GObject: g_object_unref: assertion ''G_IS_OBJECT (object)'' failed"];
          _SELINUX_CONTEXT = ["kernel"];
        }
        {
          MESSAGE = [''/msg="Reset initiated: SandboxTerminated" func=go.amzn.com/lambda/rapid.handleReset file="/home/runner/work/lambda-runtime-init/lambda-runtime-init/lambda/rapid/handlers.go:710"/''];
        }
      ];

      udev.extraHwdb = ''
        evdev:input:b0003v046DpC548*
          KEYBOARD_KEY_70049=sysrq
      '';

      xserver = {
        videoDrivers = ["amdgpu"];
        xrandrHeads = [
          {
            output = "DP-1";
            primary = true;
          }
          {output = "DP-3";}
        ];
        dpi = 175;
        displayManager.setupCommands = ''
          ${pkgs.xrandr}/bin/xrandr --setprovideroutputsource "modesetting" NVIDIA-0
          ${pkgs.xrandr}/bin/xrandr --output DP-1 --auto --primary --output DP-3 --auto --right-of DP-1
        '';
      };

      zrepl = {
        settings = {
          jobs = let
            makeGrid = grid: [
              {
                type = "grid";
                inherit grid;
                regex = "^zrepl_.*";
              }
              {
                type = "regex";
                negate = true;
                regex = "^zrepl_.*";
              }
            ];
            snapshotting = {
              type = "periodic";
              interval = "10m";
              prefix = "zrepl_";
              timestamp_format = "iso-8601";
            };
          in [
            {
              name = "backups";
              type = "sink";
              serve = {
                type = "local";
                listener_name = "backups";
              };
              root_fs = "backups";
              recv = {
                properties = {
                  override = {
                    copies = 2;
                  };
                };
                placeholder = {
                  encryption = "off";
                };
              };
            }
            {
              type = "push";
              name = "push";
              connect = {
                type = "ssh+stdinserver";
                host = "bakhtiyar.zfs.rent";
                user = "root";
                port = 22;
                identity_file = "/etc/nixos/secrets/zrepl";
                options = ["IdentitiesOnly=yes"];
              };
              filesystems = {
                "fast/nixos/etc-nixos<" = true;
                "fast/nixos/home<" = true;
                "fast/nixos/home/bakhtiyar/dump<" = false;
              };
              send = {
                bandwidth_limit.max = "500 KiB";
                encrypted = true;
              };
              inherit snapshotting;
              pruning = let
                keptLong = makeGrid "1x1h(keep=all) | 23x1h | 6x1d | 3x1w | 12x4w | 4x365d";
              in {
                keep_sender = [{type = "not_replicated";}] ++ keptLong;
                keep_receiver = keptLong;
              };
            }
            {
              type = "snap";
              name = "snap";
              filesystems = {
                "fast/nixos/var<" = true;
                "fast/nixos/home/bakhtiyar/dump<" = true;
                "fast/ollama-models<" = true;
              };
              inherit snapshotting;
              pruning = {
                keep = makeGrid "1x1h(keep=all)";
              };
            }
          ];
        };
      };

      wyoming = {
        satellite = {
          enable = true;
          name = "iron";
          area = "Orc room";
          user = "bakhtiyar";
          sounds = {
            awake = /etc/nixos/sounds/awake.wav;
          };
          extraArgs = let
            # OpenRGB HttpHook plugin is configured to set the colors when a GET request is made to localhost:6743/COMMAND, where COMMAND is one of: listen, parse, think, speak, nap.
            effectCommand = {
              event,
              effect,
            }: let
              script =
                pkgs.writers.writeFish "execute-openrgb-effect-hook-${effect}"
                {
                  makeWrapperArgs = [
                    "--prefix"
                    "PATH"
                    ":"
                    "${lib.makeBinPath [pkgs.curl pkgs.fish]}"
                  ];
                }
                ''
                  source ${../scripts/effects.fish}
                  assistant_effect ${effect}
                '';
            in ''--${event}-command=${script}'';
          in
            [
              "--debug"
              "--wake-word-name=duh_meenah"
              "--wake-uri=tcp://tin.orkhon-mohs.ts.net:10400"
            ]
            ++ map effectCommand [
              {
                event = "streaming-start";
                effect = "listen";
              }
              {
                event = "stt-stop";
                effect = "parse";
              }
              {
                event = "transcript";
                effect = "think";
              }
              {
                event = "tts-start";
                effect = "speak";
              }
              {
                event = "tts-played";
                effect = "nap";
              }
            ];
        };
      };
    };

    swapDevices = let
      toSwapDevice = diskId: let
        partitionId = toPartitionId diskId 4;
        device = toDevice partitionId;
      in {
        device = "/dev/mapper/decrypted-${partitionId}";
        encrypted = {
          blkDev = device;
          enable = true;
          # Created with `dd count=1 bs=512 if=/dev/urandom of=/etc/nixos/secrets/swap.key`.
          keyFile = "/sysroot/etc/nixos/secrets/swap.key";
          label = "decrypted-${partitionId}";
        };
      };
    in
      map toSwapDevice coreDiskIds;

    # This value determines the NixOS release with which your system is to be
    # compatible, in order to avoid breaking some software such as database
    # servers. You should change this only after NixOS release notes say you
    # should.
    system = {
      stateVersion = "22.11";
      autoUpgrade = {
        allowReboot = lib.mkForce false;
        dates = lib.mkForce "Mon *-*-* 03:40"; # An hour before the default, so that other machines can use this one as a cache.
        flags = [
          "--commit-lock-file"
        ];
      };
    };

    users.users.bakhtiyar.uid = 1000;

    users.users.nix-remote-builder = {
      isNormalUser = true;
      openssh.authorizedKeys.keys = [
        hostKeys.tin
        hostKeys.mercury
      ];
    };
    nix.settings.trusted-users = ["nix-remote-builder"];
  };
}
