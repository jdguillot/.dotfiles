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
            entire point of it.
          - `limine`: themeable menu, chainloads other OSes across disks, and
            uses far less ESP space than unified kernel images. Unsigned.
          - `none`: nothing is installed. Correct for WSL and containers,
            where NixOS does not own the boot process.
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
          # `init=/bin/sh` at the menu, with no sd-stub equivalent to ignore it.
          enableEditor = false;
        };
      })

      (lib.mkIf (cfg.bootloader.luksDevice != null) {
        initrd.luks.devices."luks-${cfg.bootloader.luksDevice}".device =
          "/dev/disk/by-uuid/${cfg.bootloader.luksDevice}";
      })
    ];

    environment.systemPackages = lib.mkIf (cfg.bootloader.type == "lanzaboote") [ pkgs.sbctl ];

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
  };
}
