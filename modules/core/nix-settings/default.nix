{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.cyberfighter.nix;
in
{
  options.cyberfighter.nix = {
    enableDevenv = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable devenv cachix substituter";
    };

    trustedUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "root"
        config.cyberfighter.system.username
      ];
      defaultText = lib.literalExpression ''[ "root" config.cyberfighter.system.username ]'';
      description = "List of trusted Nix users";
    };

    remoteBuilders = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [ ];
      example = lib.literalExpression ''
        [ { hostName = "ryzn-server"; sshUser = "cyberfighter"; maxJobs = 2; } ]
      '';
      description = ''
        `nix.buildMachines` entries. Builders are preferred, never required:
        an unreachable builder logs a warning and the derivation builds
        locally (as long as `maxJobs` here stays above 0), at the cost of an
        SSH timeout per attempt. `--builders ""` on any nix command forces
        local for that invocation. The daemon connects as root, so the
        builder's host key must be pinned via `programs.ssh.knownHosts` and
        root's SSH to it must be non-interactive (e.g. Tailscale SSH; with
        `services.tailscale` on, each builder is reached through
        `tailscale nc`, so a bare name always lands on its tailnet address). The
        `sshUser` must be in `trusted-users` on the builder or locally-built
        (unsigned) inputs are refused.
      '';
    };

    extraOptions = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Extra options to append to nix.conf";
    };
  };

  config = lib.mkMerge [
    {
      sops.secrets."github-pat" = { };
      sops.templates."access-tokens" = {
        content = ''
          access-tokens = github.com=${config.sops.placeholder."github-pat"}
        '';
        mode = "0440";
        group = "wheel";
      };

      nix.settings = {
        # BOOTSTRAP: a newly added substituter does not help the rebuild that
        # adds it (the build runs on the previous generation's nix.conf).
        # Switch twice, or pass --option extra-substituters /
        # extra-trusted-public-keys by hand once (trusted-users only).
        substituters = [
          # Self-hosted attic on thkpd-pve1; LAN-only name. priority=30 ranks
          # it above cache.nixos.org (40) and the cachix caches (41).
          "https://attic.cyberfighter.space/main?priority=30"
          "https://devenv.cachix.org"
          "https://jdguillot.cachix.org"
          "https://nix-community.cachix.org"
          "https://cache.saumon.network/proxmox-nixos"
          # Hydra never builds unfree CUDA variants; without this cache
          # every CUDA package is a local compile.
          "https://cache.nixos-cuda.org"
        ];
        trusted-public-keys = [
          "main:eceWm12imPY7WLkZ7KiHutCAQ8iU3gPfITUoHzcsib0="
          "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
          "jdguillot.cachix.org-1:2blGoWA4jRj/xDiez3FqPE5S/RBNtD8uJUCz7weHNcs="
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          "proxmox-nixos:D9RYSWpQQC/msZUWphOY2I5RLH5Dd6yQcaHIuug7dWM="
          "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
        ];
        trusted-users = cfg.trustedUsers;
        # Off: keeping the outputs of every live .drv defeats GC on a host
        # that rebuilds often (razer-nixos reached 99% of its disk).
        keep-outputs = false;
        keep-derivations = true;

        download-buffer-size = 524288000;
      };

      nix.buildMachines = cfg.remoteBuilders;
      nix.distributedBuilds = cfg.remoteBuilders != [ ];
      # Builders fetch dependencies from the substituters themselves instead
      # of receiving them over the SSH pipe from this machine.
      nix.settings.builders-use-substitutes = lib.mkIf (cfg.remoteBuilders != [ ]) true;

      # A bare builder name races LAN DNS against MagicDNS, and only the
      # tailnet address answers with Tailscale SSH; tailscaled resolves it.
      programs.ssh.extraConfig = lib.mkIf config.services.tailscale.enable (
        lib.concatMapStrings (b: ''
          Host ${b.hostName}
            ProxyCommand ${config.services.tailscale.package}/bin/tailscale nc %h %p
        '') cfg.remoteBuilders
      );

      nix.daemonCPUSchedPolicy = "idle";
      nix.daemonIOSchedClass = "idle";

      nix.extraOptions = ''
        !include ${config.sops.templates."access-tokens".path}
      ''
      + cfg.extraOptions;

    }
    (lib.mkIf cfg.enableDevenv {
      environment.systemPackages = with pkgs; [
        devenv
      ];
    })
    {
      nix = {
        settings.auto-optimise-store = true;
        gc = {
          automatic = true;
          dates = "weekly";
          # 14d still leaves a fortnight of rollbacks; 30d pinned too much.
          options = "--delete-older-than 14d";
        };
        optimise.automatic = true;
      };
    }
  ];
}
