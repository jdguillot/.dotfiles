{
  inputs,
  ...
}:
{
  imports = [
    ../../modules
    inputs.nix-index-database.nixosModules.nix-index
    ./hardware-configuration.nix
  ];

  cyberfighter = {
    system = {
      bootloader = {
        type = "systemd-boot";
        luksDevice = "490adcca-e0d1-4876-a6c4-72a61b0652e7";
      };

      extraGroups = [
        "docker"
        "dialout"
        "uucp"
      ];
    };

    nix = {
      enableDevenv = true;

      # Offload heavy builds to ryzn-server (30G RAM) over Tailscale SSH --
      # tailnet ACLs are the auth, no key material; cyberfighter is already
      # in trusted-users there. Falls back to local when unreachable.
      remoteBuilders = [
        {
          hostName = "ryzn-server";
          sshUser = "cyberfighter";
          systems = [ "x86_64-linux" ];
          # Separate from the local max-jobs below. Not higher: its 6 cores
          # also carry the four CI runners.
          maxJobs = 4;
          speedFactor = 2;
          supportedFeatures = [
            "big-parallel"
            "kvm"
            "nixos-test"
          ];
        }
      ];
    };

    packages = {
      includeVirt = true;
      extraPackages = [
      ];
    };

    features = {
      desktop = {
        environment = "niri";
        displayManager = "greetd";
      };

      graphics = {
        # MX150 (Pascal): closed modules on the last branch that supports it.
        # Offload keeps niri on the iGPU; run apps with `nvidia-offload`.
        nvidia = {
          enable = false;
          open = false;
          driverBranch = "legacy_580";
          prime = {
            enable = true;
            mode = "offload";
            intelBusId = "PCI:0:2:0";
            nvidiaBusId = "PCI:2:0:0";
          };
        };
      };

      fonts.enable = true;
      bluetooth.enable = true;

      # Opens 1714-1764 for the daemon that the cyberfighter home runs.
      kdeconnect.enable = true;
      helixnotes.enable = true;

      onepassword.enable = true;

      gaming.enable = true;

      # RGB-only for now: gazed's IR capture stalls on this camera (stream
      # opens, v4l2 DQBUF never returns; only reproducible inside gazed) --
      # reported upstream. rgb pinned to the v4l2 node because the PipeWire
      # "primary" path needs a user session the greeter won't have.
      # IR when re-enabling: services.gaze.settings.cameras gets
      # ir = "usb:13d3:56d5" and emitter_enabled = true.
      gaze = {
        enable = true;
        rgbCamera = "/dev/video0";
      };

      flatpak = {
        browsers = true;
        extraPackages = [
          "org.tigervnc.vncviewer"
          "org.rncbc.qsynth"
        ];
      };

      cachix.enable = true;

      docker.enable = true;
      tailscale = {
        enable = true;
        secrets.authKey = "tailscale-authkey";
      };

      vpn.pia.enable = true;
    };

    filesystems.truenas = {
      enable = true;
      mounts = {
        home = {
          share = "userdata/Jonny";
          mountPoint = "/mnt/truenas-home";
        };
        scanner = {
          share = "Shared/scanner";
          mountPoint = "/mnt/truenas-scanner";
        };
        temp = {
          share = "Shared/Temp";
          mountPoint = "/mnt/truenas-temp";
        };
      };
    };
  };

  # 8 cores / 15G RAM: parallel Rust derivations at `auto` page the
  # desktop out (idle sched only protects CPU/IO, not memory). MemoryHigh
  # makes the kernel reclaim from the build cgroup before the session.
  nix.settings.max-jobs = 2;
  systemd.services.nix-daemon.serviceConfig.MemoryHigh = "10G";

  # Compressed-RAM swap; outranks the disk partition (prio 5 vs -2), which
  # stays as overflow. Paging survives builds without going through the SSD.
  zramSwap.enable = true;

  # ryzn-server's host key (remote-builder pin) now comes from
  # hosts/default.nix `hostKey` via modules/core/known-hosts — the same
  # key this file used to pin by hand.

  programs.fish.enable = true;
  services.gaze.gui.enable = true;
  services.printing.enable = true;
  programs.firejail.enable = true;

  # WORKAROUND(nouveau-gp108-oops)
  boot.blacklistedKernelModules = [ "nouveau" ];
  # Driverless, the PCI core keeps the dGPU in D0 unless runtime PM is allowed.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x030200", ATTR{power/control}="auto"
  '';
  # END WORKAROUND(nouveau-gp108-oops)

  boot = {
    initrd = {
      systemd.tpm2.enable = true;
      luks.devices."luks-be0e35d9-246c-4ac4-a166-f5fedaf87f29".crypttabExtraOpts = [
        "tpm2-device=auto"
        "tpm2-pcrs=7"
      ];
      luks.devices."luks-490adcca-e0d1-4876-a6c4-72a61b0652e7".crypttabExtraOpts = [
        "tpm2-device=auto"
        "tpm2-pcrs=7"
      ];
    };
  };
}
