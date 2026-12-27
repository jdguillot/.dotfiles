# Template for a minimal server
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  proxmoxKeys = [
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDP3lFwujAAvXHMk+tj4BkILJTRbAM9guMsg/83SLnaOXg1vLiVnVQvjcyL8UzCekLh6GS6s9YDOhDRymgrlOJrqFBGVDvlsQuMtXaGT0LUkpuv+X18NrSxkW3Dm8JpXr5bQvp/z0MeySNwGIiTvR3ewbU6EbeFe/2xu4wDeq+AvKV76SEDCRpyZwvFVm5YJebaFUXsBT7y1a5cA5VLSHoQKmZDjdCjc+13d175gYwpg0P8+9nlyFjKmmaqBBPz9G16qJk3zEw0un+85NXar96bv0FI+r/wosiSzrV2DpRSqmWzGGVut8VecjubK0cFwh51u+T9g4NyhmSGl4JStE7h root@proxmox"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDMKts6SqpPy0yt7QXHo9UizFhu6rYPmqQPgyIApk/S1DNtZtEwQhardEuMLOTqNcjDWOzOMsLc0Shq1htEs/V4+oyiEjLJPuZSr466W3AzY/xag+XxRBIr1QWi2BKBihOMHvtyqZgFLx6G53y8qv753oxxX1x8fn5sWngUTvWUg2rVMrPKrUmFXBE1n8gsgAkkyQXBKHGd8zre9MZ6zqLm9cTRvuNlXSbtvV8fzX3EGbjxkqqax0/RHCWYtcBs4aW1ifwCV8zd2/XSWZiLBF5N1GkckMAcowjMXX0pOztnlWb5h0+9l05f5qF0tE7Da5WhVfFCKgvHglmgokma99t9 root@r610-vm2"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDSAocByVGjRoLbUGAwxO2kx8LJ4rbd+FhSOexo7YD5Scs0iqyiQBBn+vGASQGv49WJzM0C0wN4rPpOsiY/3dQ9J0xm/TM9L40cbkf1wjp+WAx2PFUjVjjhY/5dBxGDzvNSwt/Zuo7+pnSRVGY04lxPxDCdAvG68yr8Qk5agpgQrgF5/meKtmSnMFPJDAS9TGU7eFbCSCShmvHAzEBM+jqRMQYSMRRnuLMj/ECvLx6Ww20DCit6blGizGNowNQvwgN/9I8j6kd1luq48YRcIzMg4i4yR1XJgLy3GMFPbzc0VevQwz2skqlwhjKvR74+5m8DpOdkwwvgRF1C5RiinoAH root@proxmox-test"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDNITxu8d5c/W7I8TGsopu4i6wN9uH8XUs7X1yxNsx9y9LGks7HmISYXOlZPlGVyjiXNYKJhWEDJ9IOOVtWt62Z7kvv4M34NXAlkQfS+u378M+sMmJipKe6dAFyIM/g/eLiNQgHkJ8mimhNWAZDocHOL97m0F0nSJg1oJ3OAowlxEG3IYlal0aH9fdCKd1tVZG3pdNz2udY/Tpt8Ml2EQin77bD4pinLhf3AuxvnYVOZM6S7Owyk3zmKhC/mjhnEiq/CZDMRF7ustONKrSoDVCvXDfYG49bpB7Qr9y78StcGhSzdi5VVGxCVTV6EvEAfultQenTu/92WbgQn6y2UBR+mtk0+rkTJzvVx7qyHQc5r8kJs0ueLyDsdxgRnEmZO6zlwe8nfcPvCphzJCWH+AmryxYNML0rsgVP5x5ombFjKL7IeofqNNfQQSGOOFrFcPWhmvskBQfrOllxLdAi5oUh1dv6uw6YhBUFPIrzqNjrcy2So+/2yZJML+4x0Vxx8dEGcV4i/IZFC/IjMp4pkwoTGc8GBABP7SopsyDLAY3bJo/AkLWxkpuWxTIG4xctim3LnfnIS6qHygRfqEMyXS6yhDIPVIv80QBvaQOxlVfzNjsFTWGc0WM7GR4n3CyficQHoTAOGdwGmEgmCHoz3kpFrRrI8hUF7A9/sigWU0jInQ== jdguillot@Jonny-Razer"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDWJtS+kpSgwelV8EV3GPWQEcAYVhwfs0O444fRHiSQt9P5ySJ3vS6zt8KYN9Yv2uRiFEi8t9hODJVN2e3xVs4E7EF4ZPNPV9AwWJhuJ2ILiHxyr13qKssx5WxtQ+DkCtSPAib9ptPFWR/58dWA9Ms3GkXI1YT1phQSTIjuNjHMDuaTnb1SQqB3XTl2Wk0K5H1RNvqaAAfMCF5GZ/VeviMOhJZ1/4HJk32r1G10HQWUmyf+Y+Bq9Agmnpx3I/hIPTfjrfiYc3pLgwRBEyWUIcZNlOvFxAzwK+WDnvps5+vcmuvUEt9MKYoxK3yNj8awJw/7IP4ESqOtxQaTPjUYs0DJ root@zb832-pve1"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDJpRe/Vuum+djhMDiBhAYNNazPWWGUZwRD4fJ73LYMR9EvjW/5fq0yjK4b3Lz7DC7ADA8uCmSaB4RG6aqt9S2OwsghXQ5ERpZ2MFH0I3yqGwnpPu3wAW3OukhcJRCxouuOTmAiYQOKBO5QLkCa1UzLzEStv8QwtK6dIChGohH178oJL9xUXxJ7qJIH7qpKiE3BpvrYKPFU04IIX2c4V0wqKn+yg3WOGjzc7hgCYhWaXVoXJA5i/CRhbVLezhm+9O9uMYKRzrZqaS5DLz+V2ho8RzDY2frTxV4qmNNkRP7ElyYyNkJJqXxEd4p68yFfpX5Q6BrOy5N3X5oA606iyod7 root@zb432-pve1"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDnT8/DmVEqymRlAQzv3/OM97cJ8EmMlCMyyPK5iPz5c5Fp7efu0Cdnk85/b358dTC7WPVoKrRFQZrDXJuWBzzQGDuefmwYf6mZAlsSQGzX3TC8lee1Ub3KZI25hyAanpFUPyuBVCHLXBh3f0LIauveqdnxtciHxIw2xG12fTlhVzyZgbm91Op14QSbZVACNxTB9KjU9mwHKDhU7TfQHGQdPGE+SwEPxAp4IhRC1xKaxVm9f96lcURNZxOwlVjRMJlhtFF9PuVbpQSnzEKbxUpDcw6Ie2GfCgpumi8B3XZ6eJ+WaTyfH6ckvVN8xwSTd499B2vZ82fiGWA53lr5JtfJ root@zb832-pve2"
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCNGGSlC2OVN/5gbLkFt0ZIMAMzghamVGV3XWMrv9gQPmwnX6+7DaVa1uVPbLdbDD34HoNFtMOzOXHgp4ywuYI7RBKw6e9pzcFNyun3zUMPBG1/eRU0C1nod2b0W4quyxW+uwXv2kJ8pY02qQq6tJMBkhR++hi/okFq/8jYcSyNO2OStbBA93ssueFAGZfqjBnPjgBAo48sCgV19Tae3zvVc2OLRCi2qsnY7hIHcvvKFaLcORrHuBdk8wZZSt4erzSs2PrwyZGCuHYbHhH4qLQ9V1rIaHB+qQza46+qrSPNiKPUb8jc7RTcM0gmDpG881lVOLgb4LJa7VCWnRaBos25tV7kww1SXx4DrldvF+4j77nDbAxa9FL73TlANy1hETdMqqL7HIbnIRY7fwpueEuRYr1Y2DmMH8EA2YDfKptEBEQUMCiG64SkTuHipiPZSKZ0psvWvevxsORATph27zY/U30ae9mkO5NlBTtfLZ5jF0F/36AdlstuDjQQLqiJ85EDefS/emDwOG64OdbIlPheg9cAp52PkY8SKUnrR8Eusgw4/PEDK+EGkRRR0Uo0IKEPO5Ex3vKwYxte7AYvM9ExHNmUlKc2JlNoCiQtwxyhypkbcxFBn49S/ddCXzhhXMsjjOtNE5UEtgfqtNjYoGjWR+0OuCWPQ6TfG0vHUFquuQ== root@thkpd-pve1"
  ];
in
{
  imports = [
    ../../modules
    inputs.nix-index-database.nixosModules.nix-index
    ./disk-config.nix
    ./hardware-configuration.nix
  ];

  cyberfighter = {
    system = {
      bootloader = {
        type = "systemd-boot";
        # 127M ESP; a kernel+initrd pair is ~60M, so only the incoming
        # generation plus one fits while a switch writes the new files.
        configurationLimit = 1;
      };

      extraGroups = [ "docker" ];
    };

    features = {

      proxmox = {
        enable = true;
        ipAddress = "192.168.101.39";
      };

      ssh.enable = true;

      docker.enable = true;
      tailscale = {
        enable = true;
        secrets.authKey = "tailscale-authkey";
        # OPNsense advertises this host's own LAN and VLAN 40; accepting them
        # would route NFS and VM traffic through the tailnet.
        acceptRoutes = false;
        # Static resolv.conf: the Pi-hole container owns :53 here.
        acceptDns = false;
        # Required to host svc:immich; control drops svc adverts from
        # untagged nodes.
        extraUpFlags = [ "--advertise-tags=tag:server" ];
      };

      # Shared traefik module, replacing the hand-run copy under
      # /home/cyberfighter/docker/traefik (same credentials via SOPS, same
      # `web` network and resolver, so existing labels keep resolving).
      traefik = {
        enable = true;
        # DNS-01 token and dashboard htpasswd come from the default secret
        # names, shared with ryzn-server.

        # auth = none: nix substituter requests carry attic's own bearer
        # tokens; basic auth would clobber the Authorization header.
        routes = {
          attic = {
            host = "attic.cyberfighter.space";
            port = config.cyberfighter.features.attic.port;
            auth = "none";
            backend = "host";
            # Substitution is a burst of narinfo requests; limited, it 429s.
            rateLimit = false;
          };
          # UniFi OS Server VM (proxmox 102). Browser entry only; devices
          # inform straight to the VM's own name.
          unifi = {
            host = "unifi.cyberfighter.space";
            backend = "url";
            url = "https://unifi-os.cyberfighter.space:11443";
            auth = "none";
          };
          # Z-Wave JS UI inside the Home Assistant VM (proxmox 106), which
          # holds the ZWA-2 by USB passthrough. Needs the core_zwave_js
          # app's 8091/tcp published on the VM. Basic auth: the UI has no
          # login of its own.
          zwave = {
            host = "zwave.cyberfighter.space";
            backend = "url";
            url = "http://homeassistant.cyberfighter.space:8091";
            auth = "basic";
          };
        };
      };

      # Nix binary cache server; chunks live on the TrueNAS NFS export
      # mounted below. Needs the `attic-env` sops secret (JWT) and DNS for
      # attic.cyberfighter.space -> 192.168.101.39.
      attic = {
        enable = true;
        apiEndpoint = "https://attic.cyberfighter.space/";
        # 8085 is zigbee2mqtt's published frontend.
        port = 8095;
        storage = "local";
        localPath = "/mnt/attic-storage";
        # LRU per cache; anything still being pulled stays.
        retentionPeriod = "6 months";
      };

      # Photo library. Originals land in each person's own TrueNAS home
      # (mounted below, one export per user so the NAS maps the writes to
      # that user's uid); DB dumps and upload staging go to the apps-owned
      # export. ML runs on ryzn-server's GPU first, the local Iris Xe
      # (OpenVINO) container is the fallback. Needs the `immich-env` sops
      # secret and DNS for immich.cyberfighter.space -> 192.168.101.39.
      immich = {
        enable = true;
        publicHost = "immich.cyberfighter.space";
        # Invited tailnet members reach it at immich.<tailnet>.ts.net.
        tailnetService.enable = true;
        dataDir = "/mnt/immich/data";
        libraries = {
          jonny = "/mnt/immich/library/jonny";
          porscha = "/mnt/immich/library/porscha";
          bella = "/mnt/immich/library/bella";
          norma = "/mnt/immich/library/norma";
        };
        transcoding = "quicksync";
        # renderD128 is the Iris Xe; renderD129 is the Quadro on nouveau,
        # which iHD rejects and Immich would pick on its own.
        transcodingDevice = "renderD128";
        # Server, API and the job workers (exiftool x5, ffmpeg) do not fit
        # in 2g while a library import runs; the cgroup OOM-killer looped it.
        # 4g was still short once the library passed ~15k assets: the working
        # set is ~6g, so the cgroup swapped ~2.4g out and then OOM-killed.
        memory.server = "8g";
        # Eight cores shared with three VMs: throttle the import-time queues.
        # smartSearch is the exception -- it only POSTs thumbnails to the GPU
        # host, so it is bound by round-trip latency, not by this host's CPU.
        # metadataExtraction is exiftool (~12% of a core, ~100M each) plus DB
        # writes; 2 left CPU ~50% idle while a 110k-job backlog drained.
        jobConcurrency = {
          metadataExtraction = 4;
          thumbnailGeneration = 2;
          smartSearch = 6;
        };
        machineLearning = {
          urls = [ "http://192.168.101.94:3003" ];
          local.device = "openvino";
          # WORKAROUND(immich-ocr-vram)
          ocr = false;
          # END WORKAROUND(immich-ocr-vram)
        };
      };

      # NVR on the camera VLAN. Needs the `frigate-env` sops secret.
      frigate = {
        enable = true;
        configFile = ./frigate.yml;
        # Recordings and clips are separate NAS exports mounted under it.
        mediaDir = "/mnt/frigate";
        # The Iris Xe; renderD numbers can swap with the Quadro present.
        renderDevice = "/dev/dri/by-path/pci-0000:00:02.0-render";
        publicHost = "frigate.cyberfighter.space";
        # Coral USB as the detector; config.yml's commented `ov` block is
        # the OpenVINO fallback.
        coral.enable = true;
        network = {
          parent = "vmbr0.30";
          subnet = "192.168.30.0/26";
          gateway = "192.168.30.1";
          address = "192.168.30.33";
          # Fixed, so the router's DHCP reservation for the address holds.
          macAddress = "02:35:7c:cc:13:f7";
        };
      };

      # Local PetKit cloud for the Eversweet Ultra on the IoT VLAN. Needs the
      # `localkit-env` sops secret and DNS for localkit.cyberfighter.space ->
      # 192.168.101.39; the fountain's PetKit-host overrides point at address.
      localkit = {
        enable = true;
        publicHost = "localkit.cyberfighter.space";
        network = {
          parent = "vmbr0.40";
          subnet = "192.168.40.0/24";
          gateway = "192.168.40.1";
          address = "192.168.40.66";
          # Fixed, so the router's DHCP reservation for the address holds.
          macAddress = "02:4c:4b:28:00:42";
        };
      };

      upsnap = {
        enable = true;
        publicHost = "upsnap.cyberfighter.space";
        scanRange = "192.168.101.0/24";
        # This host's Pi-hole, then the secondary.
        dns = [
          "192.168.101.39"
          "192.168.101.35"
        ];
      };

      homarr = {
        enable = true;
        publicHost = "homarr.cyberfighter.space";
        secrets.sopsFile = ../../secrets/homarr.yaml;
      };

      forgejo = {
        enable = true;
        publicHost = "git.cyberfighter.space";
      };

      zigbee2mqtt = {
        enable = true;
        publicHost = "zigbee.cyberfighter.space";
        adapter = "/dev/serial/by-id/usb-Nabu_Casa_ZBT-2_DCB4D90CBB34-if00";
      };

      # LAN DNS; the host itself resolves through the router (static
      # resolv.conf), so it keeps working while this is down.
      pihole = {
        enable = true;
        publicHost = "pihole1.cyberfighter.space";
        extraHosts = [ "pihole1-iot.cyberfighter.space" ];
      };

      pinchflat = {
        enable = true;
        publicHost = "pinchflat.cyberfighter.space";
        downloadsDir = "/mnt/media/downloads";
      };

      mealie = {
        enable = true;
        publicHost = "mealie.cyberfighter.space";
        # Invited tailnet members reach it at mealie.<tailnet>.ts.net.
        tailnetService.enable = true;
      };

      sops.deployUserAgeKey = true;
    };
  };

  systemd.tmpfiles.rules = [
    "L+ /bin/true - - - - ${pkgs.coreutils}/bin/true"
    # The Frigate exports map every client user to their owner: root only.
    "d /mnt/frigate 0700 root root -"
  ];

  # TrueNAS NFS exports. By IP: a hostname mount races the resolvconf
  # restart during activation. Mount on first access, not during the
  # switch; a dead NAS then fails the service, not the activation.
  fileSystems =
    let
      nas = export: {
        device = "192.168.101.41:${export}";
        fsType = "nfs";
        options = [
          # The NAS serves NFSv3 only (NFSv4 off in TrueNAS's NFS service).
          "nfsvers=3"
          "hard"
          "noatime"
          "_netdev"
          "x-systemd.automount"
          "nofail"
        ];
      };
    in
    {
      # Attic chunk store (dataset owned apps:apps 568).
      "/mnt/attic-storage" = nas "/mnt/Main/Data/object-storage/attic";

      # Immich. Each export is restricted to this host on the NAS and
      # `mapall`ed: data -> apps (568), each library -> its owner (Jonny
      # 3011, Porscha 3012, group HomeUsers 3005), so the container's
      # root writes arrive as that user. sec=sys sends the client uid; the
      # NAS-side mapall is what makes the ownership, not anything here.
      "/mnt/immich/data" = nas "/mnt/Main/Data/object-storage/immich";
      "/mnt/immich/library/jonny" = nas "/mnt/Main/Data/userData/Jonny/Photos";
      "/mnt/immich/library/porscha" = nas "/mnt/Main/Data/userData/Porscha/Photos";
      "/mnt/immich/library/bella" = nas "/mnt/Main/Data/userData/Bella/Photos";
      "/mnt/immich/library/norma" = nas "/mnt/Main/Data/userData/Norma/Photos";

      # Frigate media only; its database stays on local disk.
      "/mnt/frigate/recordings" = nas "/mnt/Main/Data/cameras/recordings";
      "/mnt/frigate/clips" = nas "/mnt/Main/Data/cameras/clips";

      "/mnt/media/downloads" = nas "/mnt/Main/Data/Shared/Media/Downloads";
    };

  # The module requires only mediaDir itself; the exports sit below it.
  systemd.services.frigate.unitConfig.RequiresMountsFor = [
    "/mnt/frigate/recordings"
    "/mnt/frigate/clips"
  ];

  # Swap is an NVMe btrfs file here, not zram: paging out an idle pve daemon
  # costs a disk round-trip and stalls the web UI on next use. Prefer
  # reclaiming page cache, which refills cheaply from the same NVMe.
  boot.kernel.sysctl."vm.swappiness" = 10;

  services.proxmox-ve.bridges = [
    "vmbr0"
  ];
  # The Pi-hole container publishes 0.0.0.0:53, which cannot coexist with
  # resolved's stub listener. networking.useNetworkd below would otherwise
  # pull resolved in by default, so this has to be an explicit opt-out.
  cyberfighter.features.networking.resolved = false;

  networking.useNetworkd = true;

  systemd = {
    # Cross-arch container builds (Forgejo Actions builds pickarr for amd64
    # and arm64). NixOS does not mount binfmt_misc by default, and QEMU
    # handlers registered from a throwaway container vanish with it, so the
    # filesystem has to exist on the host and the registration be a unit.
    mounts = [
      {
        what = "binfmt_misc";
        where = "/proc/sys/fs/binfmt_misc";
        type = "binfmt_misc";
        wantedBy = [ "basic.target" ];
      }
    ];

    services.qemu-binfmt = {
      description = "Register QEMU binfmt handlers for cross-arch containers";
      after = [ "docker.service" ];
      wants = [ "docker.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart =
          "${pkgs.docker}/bin/docker run --privileged --rm tonistiigi/binfmt --install arm64";
      };
    };

    network = {

      networks."10-lan" = {
        matchConfig.Name = [ "enp0s20f0u1" ];
        networkConfig = {
          Bridge = "vmbr0";
        };
        bridgeVLANs = [
          { VLAN = "2-4094"; }
          {
            PVID = 1;
            EgressUntagged = 1;
          }
        ];
      };

      netdevs."vmbr0" = {
        netdevConfig = {
          Name = "vmbr0";
          Kind = "bridge";
        };
        extraConfig = ''
          [Bridge]
          VLANFiltering=yes
          DefaultPVID=1
        '';
      };

      netdevs."vmbr0.40" = {
        netdevConfig = {
          Name = "vmbr0.40";
          Kind = "vlan";
        };
        vlanConfig.Id = 40;
      };

      netdevs."vmbr0.30" = {
        netdevConfig = {
          Name = "vmbr0.30";
          Kind = "vlan";
        };
        vlanConfig.Id = 30;
      };

      networks."10-lan-bridge" = {
        matchConfig.Name = "vmbr0";
        networkConfig = {
          DHCP = "no";
          Address = [ "192.168.101.39/24" ];
          Gateway = "192.168.101.1";
          DNS = [
            "192.168.101.1"
            "1.1.1.1"
          ];
          VLAN = [
            "vmbr0.40"
            "vmbr0.30"
          ];
        };
        linkConfig.RequiredForOnline = "routable";
        bridgeVLANs = [
          { VLAN = "2-4094"; }
          {
            PVID = 1;
            EgressUntagged = 1;
          }
        ];
      };

      networks."20-vmbr0-40" = {
        matchConfig.Name = "vmbr0.40";
        networkConfig = {
          Address = [ "192.168.40.39/24" ];
        };
        linkConfig.RequiredForOnline = "no";
      };

      # Link only, for Frigate's macvlan; the host takes no address here.
      networks."20-vmbr0-30" = {
        matchConfig.Name = "vmbr0.30";
        networkConfig = {
          LinkLocalAddressing = "no";
          IPv6AcceptRA = false;
          ConfigureWithoutCarrier = true;
        };
        linkConfig.RequiredForOnline = "no";
      };
    };
  };

  # iptables backend. nixos-fw is rebuilt on every start; FORWARD and
  # DOCKER-USER are not, so those rules are checked before inserting.
  networking.firewall =
    let
      nas = "192.168.101.41";
      # VLAN 40: no new connections to the host or its containers, and no
      # routing between it and the LAN.
      forwardRules = [
        "-i vmbr0.40 -o vmbr0 -j DROP"
        "-i vmbr0 -o vmbr0.40 -j DROP"
      ];
      # Only the host mounts the NAS; containers may not speak NFS to it.
      # Interface-scoped: bridged VM traffic also crosses FORWARD here.
      dockerUserRules = [
        "-i vmbr0.40 -m conntrack --ctstate NEW -j DROP"
      ]
      ++
        lib.concatMap
          (i: [
            "-i ${i} -d ${nas} -p tcp -m multiport --dports 111,2049 -j DROP"
            "-i ${i} -d ${nas} -p udp -m multiport --dports 111,2049 -j DROP"
          ])
          [
            "docker0"
            "br-+"
          ];
      ensure =
        cmd: chain: r:
        "${cmd} -C ${chain} ${r} 2>/dev/null || ${cmd} -I ${chain} ${r}";
      remove =
        cmd: chain: r:
        "${cmd} -D ${chain} ${r} 2>/dev/null || true";
    in
    {
      extraCommands = ''
        ip46tables -I nixos-fw 1 -i vmbr0.40 -m conntrack --ctstate NEW -j nixos-fw-refuse
        ${lib.concatMapStringsSep "\n" (
          r: "${ensure "iptables" "FORWARD" r}\n${ensure "ip6tables" "FORWARD" r}"
        ) forwardRules}
        # Docker creates DOCKER-USER later in boot and keeps existing rules.
        iptables -N DOCKER-USER 2>/dev/null || true
        ${lib.concatMapStringsSep "\n" (ensure "iptables" "DOCKER-USER") dockerUserRules}
      '';
      extraStopCommands = ''
        ${lib.concatMapStringsSep "\n" (
          r: "${remove "iptables" "FORWARD" r}\n${remove "ip6tables" "FORWARD" r}"
        ) forwardRules}
        ${lib.concatMapStringsSep "\n" (remove "iptables" "DOCKER-USER") dockerUserRules}
      '';
    };

  # After the fleet's own root key, which the ssh module lists.
  users.users.root.openssh.authorizedKeys.keys = lib.mkAfter proxmoxKeys;

  services.openssh.settings = {
    PasswordAuthentication = false;
    PermitRootLogin = "yes";
    AcceptEnv = lib.mkForce [
      "LANG"
      "LC_*"
    ];
    ClientAliveInterval = 60;
    ClientAliveCountMax = 10;
  };

}
