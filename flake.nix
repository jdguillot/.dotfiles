{

  description = "My First Flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Home-manager using the same nixpkgs
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs"; # Follow the same nixpkgs version
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-flatpak.url = "github:gmodena/nix-flatpak";
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    vscode-server.url = "github:nix-community/nixos-vscode-server";

    catppuccin.url = "github:catppuccin/nix";
    proxmox-nixos.url = "github:SaumonNet/proxmox-nixos";
    #    pst-bin.url = "path:./programs/pst";
    #    tasmotizer.url = "path:./programs/tasmotizer";
    deploy-rs.url = "github:serokell/deploy-rs";
    deptui.url = "github:jdguillot/deptui";
    dms = {
      url = "github:AvengeMedia/DankMaterialShell/stable";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Rest of the dank desktop suite. Versioned together with DMS upstream,
    # but only DMS itself publishes a `stable` branch.
    dank-greeter = {
      url = "github:AvengeMedia/dank-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dgop = {
      url = "github:AvengeMedia/dgop";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    danksearch = {
      url = "github:AvengeMedia/danksearch";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dankcalendar = {
      url = "github:AvengeMedia/dcal";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Face authentication daemon + PAM modules. `follows` is safe here only
    # because our nixpkgs is unstable (gaze needs its rustc and onnxruntime
    # >= 1.21); on a stable channel the build breaks partway through.
    gaze = {
      url = "github:GunduLabs/gaze";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Hermes Agent (Nous Research). Deliberately not `follows`-ing nixpkgs:
    # the module builds its package from its own uv2nix/pyproject-nix lock
    # against its own pinned nixpkgs, and repointing it invites build breakage.
    hermes-agent.url = "github:NousResearch/hermes-agent";
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nix-flatpak,
      nixpkgs-stable,
      sops-nix,
      disko,
      catppuccin,
      proxmox-nixos,
      deploy-rs,
      dms,
      dank-greeter,
      danksearch,
      dankcalendar,
      lanzaboote,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      pkgs-stable = import nixpkgs-stable { inherit system; };
      # Packages the workaround register pins to an older nixpkgs revision.
      pinsOverlay = import ./package-pins.nix;

      # Unmodified nixpkgs packages (used to force deploy-rs binary from nixpkgs cache)
      pkgs = nixpkgs.legacyPackages.${system};
      # nixpkgs with deploy-rs overlay, but binary forced from nixpkgs for cache hits
      deployPkgs = import nixpkgs {
        inherit system;
        overlays = [
          deploy-rs.overlays.default
          (_: super: {
            deploy-rs = {
              inherit (pkgs) deploy-rs;
              lib = super.deploy-rs.lib;
            };
          })
        ];
      };

      # One treefmt config for `nix fmt` and checks.formatting. secrets/ is
      # git-crypt ciphertext in a locked checkout; .tack/ is tack-generated.
      treefmt = pkgs.nixfmt-tree.override {
        settings.global.excludes = [
          "secrets/**"
          ".tack/**"
        ];
      };

      # Import centralized host metadata
      hostConfigs = import ./hosts/default.nix;

      # Shared special args
      sharedSpecialArgs = hostMeta: {
        inherit
          inputs
          pkgs-stable
          hostMeta
          # The full host map, so fleet-wide modules (core/known-hosts)
          # can derive per-host facts about every OTHER host too.
          hostConfigs
          ;
        hostSystem = system;
      };

      # Helper function to create NixOS system configuration
      mkNixosSystem =
        hostMeta:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = (sharedSpecialArgs hostMeta) // {
            inherit proxmox-nixos;
          };
          modules = [
            ./hosts/${hostMeta.system.hostname}/configuration.nix
            sops-nix.nixosModules.sops
            disko.nixosModules.disko
            catppuccin.nixosModules.catppuccin
            # Imported for every host: boot.lanzaboote.* is referenced under
            # mkIf, and options must exist even when the condition is false.
            lanzaboote.nixosModules.lanzaboote
            proxmox-nixos.nixosModules.proxmox-ve
            dank-greeter.nixosModules.default
            {
              # Themed per-user via home-manager; explicit opt-out silences
              # the auto-enroll eval warning.
              catppuccin.autoEnable = false;
            }
            {
              # deptui-agent's drift guard passes a manual deploy whose
              # configurationRevision is in the watched history; a dirty
              # checkout has no `rev` and stays held, by design.
              system.configurationRevision = self.rev or null;
            }
            { nixpkgs.overlays = [ pinsOverlay ]; }
          ];
        };

      # Helper function to create home-manager configuration
      mkHomeConfig =
        homeFolder: hostMeta:
        home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${system};
          extraSpecialArgs = sharedSpecialArgs hostMeta;
          modules = [
            ./home/${homeFolder}/home.nix
            nix-flatpak.homeManagerModules.nix-flatpak
            catppuccin.homeModules.catppuccin
            sops-nix.homeManagerModules.sops
            inputs.hermes-agent.homeManagerModules.default
            dms.homeModules.dank-material-shell
            danksearch.homeModules.dsearch
            dankcalendar.homeModules.dank-calendar
            { nixpkgs.overlays = [ pinsOverlay ]; }
          ];
        };

      # Helper function to create a deploy-rs node configuration
      mkDeployNode =
        hostname: hostMeta: withHome:
        let
          username = hostMeta.system.username;
        in
        {
          inherit hostname;
          # The host's own user, never root: the home profile needs a real
          # login session (`sudo -u` from root has no D-Bus, so
          # `systemctl --user` fails).
          sshUser = username;
          # Compose units start inside activation, and a new image pull or
          # build runs there; the 240s default rolled back a 7.5-minute
          # odysseus rebuild. Magic rollback still catches a broken switch.
          activationTimeout = 900;
        }
        // (
          if withHome then
            {
              profilesOrder = [
                "system"
                "home"
              ];
            }
          else
            { }
        )
        // {
          profiles = {
            system = {
              user = "root";
              path = deployPkgs.deploy-rs.lib.activate.nixos self.nixosConfigurations.${hostname};
            };
          }
          // (
            if withHome then
              {
                home = {
                  user = username;
                  path =
                    deployPkgs.deploy-rs.lib.activate.home-manager
                      self.homeConfigurations."${username}@${hostname}";
                };
              }
            else
              { }
          );
        };

    in
    {
      # All three outputs are derived from hosts/default.nix; the `home` and
      # `deploy` metadata fields decide which hosts appear where.
      nixosConfigurations = builtins.mapAttrs (_: mkNixosSystem) hostConfigs;

      homeConfigurations = nixpkgs.lib.mapAttrs' (
        _: meta: nixpkgs.lib.nameValuePair meta.homeConfigName (mkHomeConfig meta.home meta)
      ) (nixpkgs.lib.filterAttrs (_: meta: meta.home != null) hostConfigs);

      deploy.nodes = builtins.mapAttrs (
        name: meta: mkDeployNode name meta (meta.deploy == "system+home")
      ) (nixpkgs.lib.filterAttrs (_: meta: meta.deploy != null) hostConfigs);

      formatter.${system} = treefmt;

      # This is highly advised, and will prevent many possible mistakes
      checks =
        nixpkgs.lib.recursiveUpdate
          (builtins.mapAttrs (system: deployLib: deployLib.deployChecks self.deploy) deploy-rs.lib)
          {
            # --ci fails on any file treefmt would rewrite; it formats in
            # place, hence the writable copy.
            ${system}.formatting = pkgs.runCommand "formatting" { nativeBuildInputs = [ treefmt ]; } ''
              cp -r ${self} src && chmod -R u+w src
              HOME=$TMPDIR treefmt --ci --tree-root src
              touch $out
            '';
          };

      # Built by the update workflow and linked into the fix agent's opencode
      # config; not part of any host's closure.
      packages.${system}.ci-agent-skills = import ./ci/agent-skills.nix { inherit pkgs; };

    };

}
