# The workaround register: temporary fixes this repo carries while waiting
# on something upstream. docs/WORKAROUNDS.md has the schema and the rules.
#
# Every entry is fenced by a `WORKAROUND(<id>)` / `END WORKAROUND(<id>)`
# comment pair, here and in each file it lists, so the weekly run can retire
# it by deleting those blocks once its `resolved` probe says the fix shipped.
{
  # WORKAROUND(immich-ocr-vram)
  immich-ocr-vram = {
    title = "Immich OCR off: the CUDA ML container's VRAM grows without bound";
    added = "2026-09-12";
    hosts = [
      "thkpd-pve1"
      "ryzn-server"
    ];
    problem = ''
      Immich's OCR detection model (PP-OCRv5) makes ONNX Runtime's CUDA
      arena grow with every distinct input shape and never shrink; the
      detector scales the short edge to maxResolution and leaves the long
      edge unbounded, so shapes keep varying. On ryzn-server the ML
      container reached 13 GiB of VRAM for ~2 GiB of models. When Ollama
      then loads the 27B, the card is over-committed and every ML request
      fails with a CUDA allocation error, so thkpd-pve1 falls back to its
      local OpenVINO container and its own CPU. Upstream has an open PR
      adding arena shrinkage, but says a larger ML rework will replace it.
    '';
    workaround = ''
      thkpd-pve1 sets `cyberfighter.features.immich.machineLearning.ocr =
      false`, which renders `machineLearning.ocr.enabled: false` into
      Immich's system settings: no OCR jobs are queued to either ML
      container. Text search over already-processed assets keeps working.
    '';
    files = [ "hosts/thkpd-pve1/configuration.nix" ];
    upstream = {
      issue = "https://github.com/immich-app/immich/issues/23462";
      followup = "https://github.com/immich-app/immich/issues/32375";
    };
    # 23462 closed on v3.3.0's ML rework, but v3.3.x still fills the card
    # with the PP-OCRv6 models; 32375 is the open report for that, so it is
    # the probe. A close says nothing about the pinned tag carrying the fix.
    resolved = {
      kind = "issue";
      url = "https://github.com/immich-app/immich/issues/32375";
    };
    retire = "manual";
    removal = ''
      Delete the fenced `ocr = false;` line on thkpd-pve1 (the option
      defaults to true), bump `immich.version` to a release that carries the
      fix, deploy, then run the OCR job for "Missing" assets from the admin
      Jobs page and watch `nvidia-smi` on ryzn-server stay flat.
    '';
  };
  # END WORKAROUND(immich-ocr-vram)

  # WORKAROUND(opencode-v2-no-lsp)
  opencode-v2-no-lsp = {
    title = "opencode held on 1.x (1.19.0): OpenCode 2 does not run language servers";
    added = "2026-10-28";
    hosts = [
      "razer-nixos"
      "ryzn-server"
      "work-nix-wsl"
    ];
    problem = ''
      nixpkgs moved opencode to 2.x on 2026-10-19. OpenCode 2 reads the
      `lsp` block of opencode.json but starts no servers until upstream
      ports the LSP and formatter services, so the server table
      home/modules/features/tools/lsp feeds it would go dead. 2.x is also
      still churning: 2.2.0 shipped breaking changes in a minor, and nixpkgs
      needed two startup fixes after the 2.0.32 bump.
    '';
    workaround = ''
      The `pin` below takes `opencode` from nixos-unstable 09063bd1 (1.19.0,
      the last channel release on 1.x; 1.19.1-1.19.3 only reached master);
      package-pins.nix turns it into an overlay on every host and home.
      Upstream still ships 1.x, and from 1.19.2 its update check never
      offers 2.x.
    '';
    files = [ ];
    pin = {
      attr = "opencode";
      rev = "09063bd1f2b36fd9fd793c36dfade7bd40a93dfc";
      narHash = "sha256-Mh0PUaIv4nFY+8wAGonaEh8iBzwsmdNlwjVHmFg1Biw=";
      version = "1.19.0";
    };
    upstream = {
      issue = "https://github.com/anomalyco/opencode/issues/38528";
    };
    resolved = {
      kind = "issue";
      url = "https://github.com/anomalyco/opencode/issues/38528";
    };
    # Closing the issue says LSP landed in some 2.x, not that the migration
    # is done: the move needs hand work this entry cannot do.
    retire = "manual";
    removal = ''
      Check the release that closed the issue is what nixpkgs ships
      (`nix eval --raw nixpkgs#opencode.version`), then in one commit:
      delete this entry; in home/modules/features/tools/opencode, replace
      `tui` with `cli = { theme.name = cfg.theme; }` (check the shape
      against https://opencode.ai/v2/docs/cli/config) and set
      `validateFiles.cli = true`; decide on `mutableSettings`, since
      OpenCode 2 rewrites cli.json from the TUI. Then verify an LSP
      diagnostic shows up, run `opencode run -m <any model> "Reply with
      exactly: PONG"` in an empty directory, and re-check the CI fix agent
      on ryzn-server with .github/opencode/opencode.json.
    '';
  };
  # END WORKAROUND(opencode-v2-no-lsp)

  # WORKAROUND(nouveau-gp108-oops)
  nouveau-gp108-oops = {
    title = "nouveau blacklisted on razer-nixos: it oopses probing the MX150 on 6.18.64";
    added = "2026-12-04";
    hosts = [ "razer-nixos" ];
    problem = ''
      From kernel 6.18.64 (6.18.62 was fine), nouveau reads 0 MiB of VRAM
      on the GP108 (GeForce MX150), logs PRIVRING MMIO faults, then oopses
      in gp102_acr_wpr_patch -> ioread32 while modprobe loads it at boot.
      The half-probed driver leaves the machine unable to shut down, so it
      has to be powered off by hand. Suspected cause: 6.18.64's backport of
      "drm/nouveau/devinit/gf100-: try to avoid double-running vbios
      scripts" (upstream 2139cb633d48), which can conclude the VBIOS already
      posted the card and skip the devinit that sets up VRAM. 6.18.65 has
      no nouveau changes. No upstream report found yet.
    '';
    workaround = ''
      hosts/razer-nixos/configuration.nix blacklists nouveau and adds a
      udev rule setting power/control=auto on the NVIDIA PCI function, so
      the PCI core can still runtime-suspend the driverless dGPU.
    '';
    files = [ "hosts/razer-nixos/configuration.nix" ];
    upstream = { };
    # A newer kernel is only a cue to re-test: no fix is known to target this.
    resolved = {
      kind = "package";
      attr = "linux";
      minVersion = "6.18.66";
    };
    retire = "manual";
    removal = ''
      On razer-nixos running the newer kernel, `sudo modprobe nouveau` and
      check `journalctl -k -b` shows a real VRAM size ("fb: 4096 MiB") and
      no oops. If clean, delete the fenced block in the host config and
      this entry, rebuild, reboot, and confirm a normal shutdown. If it
      still oopses, raise minVersion to the next release instead.
    '';
  };
  # END WORKAROUND(nouveau-gp108-oops)

  # WORKAROUND(odysseus-internal-port)
  odysseus-internal-port = {
    title = "Odysseus loopback tools call port 7011; the container listens on 7000";
    added = "2026-12-09";
    hosts = [ "ryzn-server" ];
    problem = ''
      trigger_research and other loopback tools fail with "All connection
      attempts failed".
    '';
    workaround = ''
      The odysseus module sets ODYSSEUS_INTERNAL_BASE to port 7000.
    '';
    files = [ "modules/features/ai/odysseus/default.nix" ];
    upstream.issue = "https://github.com/odysseus-dev/odysseus/issues/6720";
    resolved = {
      kind = "issue";
      url = "https://github.com/odysseus-dev/odysseus/issues/6720";
    };
    retire = "manual";
    removal = ''
      Delete the fenced block once the pinned odysseus defaults to 7000.
    '';
  };
  # END WORKAROUND(odysseus-internal-port)

  # WORKAROUND(pin-mcp-nixos)
  pin-mcp-nixos = {
    title = "mcp-nixos 3.0.2 pinned from nixpkgs 23bf328: its python3.14-fastmcp dependency fails…";
    added = "2026-12-31";
    hosts = [
      "razer-nixos"
      "ryzn-server"
      "work-nix-wsl"
    ];
    problem = ''
      its python3.14-fastmcp dependency fails test_oauth_proxy_storage::test_storage_data_structure in its check phase

      Builds at nixpkgs 23bf328 (main); fails at 0a961f2 (this bump).
    '';
    workaround = ''
      The `pin` below takes `mcp-nixos` from nixpkgs 23bf328, the revision main
      built last, so every host keeps the 3.0.2 it already runs while the
      rest of nixpkgs moves; package-pins.nix turns it into an overlay.
      Added by pin-package.sh from the weekly bump's fix stage.
    '';
    files = [ ];
    upstream = {
      issue = "https://github.com/NixOS/nixpkgs/issues/607352";
    };
    pin = {
      attr = "mcp-nixos";
      rev = "23bf3288d87fd6d46b0f2ef6e7050b770839f5d6";
      narHash = "sha256-NxW4dvb9hbBje56jymYsBWiG0ychvcbDJknuLDnO7zE=";
      version = "3.0.2";
    };
    resolved = {
      kind = "builds";
      attr = "mcp-nixos";
      input = "nixpkgs";
    };
    retire = "auto";
    removal = ''
      Retired by the weekly run once
      `mcp-nixos` builds again at the revision nixpkgs is locked to.
      Deleting this entry is the whole removal; nothing else is fenced.
    '';
  };
  # END WORKAROUND(pin-mcp-nixos)

  # WORKAROUND(pin-stu)
  pin-stu = {
    title = "stu 0.7.6 pinned from nixpkgs 23bf328: its vendored wl-clipboard-rs 0.9.0 no longer compiles under the new rustc type…";
    added = "2026-12-31";
    hosts = [
      "razer-nixos"
      "ryzn-server"
      "work-nix-wsl"
    ];
    problem = ''
      its vendored wl-clipboard-rs 0.9.0 no longer compiles under the new rustc type inference (E0277, collect into Result<!, _>)

      Builds at nixpkgs 23bf328 (main); fails at 0a961f2 (this bump).
    '';
    workaround = ''
      The `pin` below takes `stu` from nixpkgs 23bf328, the revision main
      built last, so every host keeps the 0.7.6 it already runs while the
      rest of nixpkgs moves; package-pins.nix turns it into an overlay.
      Added by pin-package.sh from the weekly bump's fix stage.
    '';
    files = [ ];
    upstream = { };
    pin = {
      attr = "stu";
      rev = "23bf3288d87fd6d46b0f2ef6e7050b770839f5d6";
      narHash = "sha256-NxW4dvb9hbBje56jymYsBWiG0ychvcbDJknuLDnO7zE=";
      version = "0.7.6";
    };
    resolved = {
      kind = "builds";
      attr = "stu";
      input = "nixpkgs";
    };
    retire = "auto";
    removal = ''
      Retired by the weekly run once
      `stu` builds again at the revision nixpkgs is locked to.
      Deleting this entry is the whole removal; nothing else is fenced.
    '';
  };
  # END WORKAROUND(pin-stu)
}
