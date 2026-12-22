{
  config,
  lib,
  pkgs,
  hostMeta,
  ...
}:

let
  cfg = config.cyberfighter.system;
  locale = "en_US.UTF-8";
in
{
  # hostname/username/stateVersion default from the host's entry in
  # hosts/default.nix (same pattern as modules/core/traits); hosts only
  # set what deviates from their metadata.
  options.cyberfighter.system = {
    username = lib.mkOption {
      type = lib.types.str;
      default = hostMeta.system.username;
      defaultText = lib.literalExpression "hostMeta.system.username";
      description = "Primary username for the system";
    };

    hostname = lib.mkOption {
      type = lib.types.str;
      default = hostMeta.system.hostname;
      defaultText = lib.literalExpression "hostMeta.system.hostname";
      description = "System hostname";
    };

    stateVersion = lib.mkOption {
      type = lib.types.str;
      default = hostMeta.system.stateVersion;
      defaultText = lib.literalExpression "hostMeta.system.stateVersion";
      description = "NixOS state version";
    };

    bootloader = {
      type = lib.mkOption {
        type = lib.types.enum [
          "systemd-boot"
          "lanzaboote"
          "limine"
          "none"
        ];
        default = "none";
        description = ''
          Which bootloader to install. This is a single choice rather than a
          flag per loader because each of them defines
          `system.build.installBootLoader`, so enabling two is a conflict
          rather than a combination.

          - `systemd-boot`: the plain EFI stub loader.
          - `lanzaboote`: signed unified kernel images. Secure Boot is the
            entire point of it, so `secureBoot` is implied.
          - `limine`: themeable menu, chainloads other OSes across disks, and
            uses far less ESP space than unified kernel images. Boots fine
            unsigned; set `secureBoot` to sign it.
          - `none`: nothing is installed. Correct for WSL and containers,
            where NixOS does not own the boot process.
        '';
      };

      secureBoot = lib.mkOption {
        type = lib.types.bool;
        default = cfg.bootloader.type == "lanzaboote";
        defaultText = lib.literalExpression ''config.cyberfighter.system.bootloader.type == "lanzaboote"'';
        description = ''
          Sign the boot chain with the sbctl PKI in /var/lib/sbctl, so the
          firmware will load it with Secure Boot enabled.

          Run `sbctl create-keys` on the host before the first switch, and
          `sbctl enroll-keys --microsoft` before turning Secure Boot on --
          the Microsoft keys are what keep Windows bootable and let signed
          option ROMs (e.g. an NVIDIA GPU) initialise.
        '';
      };

      configurationLimit = lib.mkOption {
        type = lib.types.ints.positive;
        default = 10;
        description = ''
          Generations kept on the ESP. A new generation's kernel and initrd
          are written before older ones are pruned, so the ESP must fit
          `configurationLimit + 1` of them; a small ESP wants 1.
        '';
      };

      luksDevice = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "LUKS device UUID for encrypted root";
      };
    };
  };

  config = {
    networking.hostName = cfg.hostname;
    time.timeZone = lib.mkDefault "America/Los_Angeles";
    system.stateVersion = cfg.stateVersion;

    # journald's default cap is 10% of the filesystem, up to 4G; 500M is
    # weeks of logs on these hosts and was 1.2G on a disk at 88%.
    services.journald.settings.Journal.SystemMaxUse = lib.mkDefault "500M";

    # WORKAROUND(nixos-binsh-bin-tmp)
    # Upstream's snippet with its fix applied: a /bin holding more than sh,
    # or a /.bin.tmp left by an earlier failed run, no longer fails it.
    system.activationScripts.binsh = lib.mkForce (
      lib.stringAfter [ "stdio" ] (
        lib.optionalString config.environment.createBinSh ''
          mkdir -p -m 0755 /usr/bin
          ln -sfn "${config.environment.binsh}" /usr/bin/.sh.tmp
          mv /usr/bin/.sh.tmp /usr/bin/sh

          rm -rf /.bin.tmp
          ln -sfn usr/bin /.bin.tmp
          if [ -d /bin ] && [ ! -L /bin ]; then
            mv --exchange --no-target-directory /.bin.tmp /bin
            rm -rf /.bin.tmp
          else
            mv --no-target-directory /.bin.tmp /bin
          fi
        ''
      )
    );
    # END WORKAROUND(nixos-binsh-bin-tmp)

    i18n.defaultLocale = locale;
    i18n.extraLocaleSettings = {
      LC_ADDRESS = locale;
      LC_IDENTIFICATION = locale;
      LC_MEASUREMENT = locale;
      LC_MONETARY = locale;
      LC_NAME = locale;
      LC_NUMERIC = locale;
      LC_PAPER = locale;
      LC_TELEPHONE = locale;
      LC_TIME = locale;
    };

    boot = lib.mkMerge [
      # Shared by every real bootloader; skipped for "none" so WSL never
      # tries to write EFI variables it has no access to.
      (lib.mkIf (cfg.bootloader.type != "none") {
        loader.efi.canTouchEfiVariables = lib.mkDefault true;
      })

      (lib.mkIf (cfg.bootloader.type == "systemd-boot") {
        loader.systemd-boot = {
          enable = true;
          configurationLimit = cfg.bootloader.configurationLimit;
        };
      })

      # Options live at boot.lanzaboote.*, NOT boot.loader.lanzaboote.*.
      (lib.mkIf (cfg.bootloader.type == "lanzaboote") {
        lanzaboote = {
          enable = true;
          # sbctl >= 0.14 keeps its PKI here; older guides still say
          # /etc/secureboot.
          pkiBundle = "/var/lib/sbctl";
          # Every generation is a full unified kernel image on the ESP.
          configurationLimit = cfg.bootloader.configurationLimit;
        };
        # The editor is an `init=/bin/sh` root shell the moment Secure Boot
        # is ever turned off; sd-stub only ignores the cmdline while it is on.
        loader.systemd-boot.editor = false;
      })

      (lib.mkIf (cfg.bootloader.type == "limine") {
        loader.limine = {
          enable = true;
          efiSupport = true;
          # Cheap here: limine stores plain files, not per-generation images.
          maxGenerations = cfg.bootloader.configurationLimit;
          # `init=/bin/sh` at the menu, exploitable even with Secure Boot on
          # (no sd-stub equivalent); the module refuses secureBoot with it.
          enableEditor = false;
          # Signs the limine binary, hashes limine.conf into it, and turns on
          # fatal checksum validation for the kernel and initrd it loads.
          secureBoot.enable = cfg.bootloader.secureBoot;
        };
      })

      (lib.mkIf (cfg.bootloader.luksDevice != null) {
        initrd.luks.devices."luks-${cfg.bootloader.luksDevice}".device =
          "/dev/disk/by-uuid/${cfg.bootloader.luksDevice}";
      })
    ];

    environment.systemPackages = lib.mkIf (
      cfg.bootloader.type == "lanzaboote" || cfg.bootloader.type == "limine"
    ) [ pkgs.sbctl ];

    users.defaultUserShell = pkgs.zsh;
    programs.zsh.enable = true;

    users.users.${cfg.username} = {
      isNormalUser = true;
      description = lib.mkDefault cfg.username;
      useDefaultShell = true;
    };

    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];

    nixpkgs.config.allowUnfree = true;

    assertions = [
      {
        assertion =
          cfg.bootloader.secureBoot
          -> (builtins.elem cfg.bootloader.type [
            "lanzaboote"
            "limine"
          ]);
        message = "cyberfighter.system.bootloader.secureBoot requires bootloader.type to be \"lanzaboote\" or \"limine\"; systemd-boot cannot sign its own boot chain.";
      }
      {
        assertion = (cfg.bootloader.type == "lanzaboote") -> cfg.bootloader.secureBoot;
        message = "cyberfighter.system.bootloader.type = \"lanzaboote\" always signs the boot chain; secureBoot cannot be disabled for it.";
      }
    ];
  };
}
