{
  config,
  pkgs,
  lib,
  ...
}:

let
  cfg = config.cyberfighter.features.graphics;
in
{
  options.cyberfighter.features.graphics = {
    enable = lib.mkEnableOption "Hardware graphics acceleration";

    nvidia = {
      enable = lib.mkEnableOption "Nvidia drivers";

      open = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Use NVIDIA's open kernel modules. They support Turing (RTX 20 /
          GTX 16) and newer only; Pascal and older need false, and a driver
          branch that still supports them (`legacy_580`).
        '';
      };

      prime = {
        enable = lib.mkEnableOption "Nvidia Prime configuration";
        mode = lib.mkOption {
          type = lib.types.enum [
            "sync"
            "offload"
          ];
          default = "sync";
          description = ''
            sync: the dGPU renders everything and is always on.
            offload: the iGPU drives the display and apps opt in with
            `nvidia-offload`. Only Turing and newer can power the idle dGPU
            fully off (RTD3); older cards idle at low clocks instead.
          '';
        };
        intelBusId = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Intel GPU bus ID for Prime";
        };
        nvidiaBusId = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Nvidia GPU bus ID for Prime";
        };
      };

      powerManagement = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable Nvidia power management";
      };

      driverBranch = lib.mkOption {
        type = lib.types.str;
        default = "stable";
        example = "latest";
        description = "Attribute of `boot.kernelPackages.nvidiaPackages` to use as the driver.";
      };

      containerToolkit = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Expose the GPU to Docker containers.

          Two settings are needed, not one: the toolkit generates CDI device
          specs at boot, and the docker daemon has to have the `cdi` feature
          turned on before it will honour them. Enabling only the first leaves
          containers starting fine but seeing no GPU.

          Containers then request the device with the CDI syntax
          (`driver: cdi`, `device_ids: [nvidia.com/gpu=all]`), which replaces
          the deprecated `driver: nvidia` / `count: all` form.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        hardware.graphics.enable = true;

        environment.systemPackages = with pkgs; [
          vulkan-tools
          vulkan-loader
          virtualgl
          mesa
          nvtopPackages.nvidia
        ];
      }

      (lib.mkIf cfg.nvidia.enable {
        services.xserver.videoDrivers = [ "nvidia" ];

        environment.sessionVariables = {
          CUDA_PATH = "${pkgs.cudatoolkit}";
          EXTRA_LDFLAGS = "-L/lib -L${config.hardware.nvidia.package}/lib";
          EXTRA_CCFLAGS = "-I/usr/include";
          LD_LIBRARY_PATH = [
            "/usr/lib/wsl/lib"
            "${config.hardware.nvidia.package}/lib"
            "${pkgs.ncurses5}/lib"
          ];
          MESA_D3D12_DEFAULT_ADAPTER_NAME = "NVIDIA";
        };

        hardware.nvidia = {
          modesetting.enable = true;
          powerManagement.enable = cfg.nvidia.powerManagement;
          powerManagement.finegrained = false;
          inherit (cfg.nvidia) open;
          nvidiaSettings = true;
          package = config.boot.kernelPackages.nvidiaPackages.${cfg.nvidia.driverBranch};
        };
      })

      (lib.mkIf (cfg.nvidia.enable && cfg.nvidia.containerToolkit) {
        hardware.nvidia-container-toolkit.enable = true;
        virtualisation.docker.daemon.settings.features.cdi = true;
      })

      (lib.mkIf (cfg.nvidia.enable && cfg.nvidia.prime.enable) {
        hardware.nvidia.prime = {
          sync.enable = cfg.nvidia.prime.mode == "sync";
          offload = {
            enable = cfg.nvidia.prime.mode == "offload";
            enableOffloadCmd = cfg.nvidia.prime.mode == "offload";
          };
          inherit (cfg.nvidia.prime) intelBusId;
          inherit (cfg.nvidia.prime) nvidiaBusId;
        };
      })
    ]
  );
}
