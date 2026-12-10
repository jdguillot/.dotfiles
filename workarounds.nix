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

  # WORKAROUND(immich-ml-openvino-v3-4-2)
  immich-ml-openvino-v3-4-2 = {
    title = "Immich held at v3.4.1: v3.4.2 has no -openvino ML image";
    added = "2026-11-24";
    hosts = [ "thkpd-pve1" ];
    problem = ''
      Upstream's v3.4.2 Docker build failed for the openvino ML variant, so
      `immich-machine-learning:v3.4.2-openvino` was never published. The ML
      tag is derived from the server's, so thkpd-pve1 cannot start Immich
      at v3.4.2 and its deploy rolls back.
    '';
    workaround = ''
      modules/features/immich/compose.yaml keeps the server at v3.4.1 with a
      fenced `# bump: skip` hint, so the weekly bump leaves it there.
    '';
    files = [ "modules/features/immich/compose.yaml" ];
    upstream = { };
    resolved = {
      kind = "release";
      repo = "immich-app/immich";
      minVersion = "3.4.3";
    };
    retire = "auto";
    removal = ''
      Delete the fenced `# bump: skip` above the immich-server image; the
      next bump moves the server on. Check that release's `-openvino` ML
      tag exists before deploying thkpd-pve1.
    '';
  };
  # END WORKAROUND(immich-ml-openvino-v3-4-2)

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

  # WORKAROUND(ollama-qwen4-forward-pin)
  ollama-qwen4-forward-pin = {
    title = "ollama-cuda taken from a newer nixpkgs (0.40.21); the locked nixpkgs ships 0.40.18";
    added = "2026-12-09";
    hosts = [ "ryzn-server" ];
    problem = ''
      team-coder's Qwen4 model needs Ollama 0.40.21; the lock has 0.40.18.
    '';
    workaround = ''
      Forward pin of `ollama-cuda` to nixpkgs-unstable 9215894a (0.40.21,
      in cache.nixos-cuda.org).
    '';
    files = [ ];
    pin = {
      attr = "ollama-cuda";
      rev = "9215894a320ddc5c43b6bae70a5aee66b7fe061a";
      narHash = "sha256-rBwpUr767wnbGsb/7X+EfDzkbY//HPduw1gSK2M5jGI=";
      version = "0.40.21";
    };
    upstream = { };
    resolved = {
      kind = "package";
      attr = "ollama-cuda";
      minVersion = "0.40.21";
      input = "nixpkgs";
    };
    retire = "auto";
    removal = ''
      Delete this entry.
    '';
  };
  # END WORKAROUND(ollama-qwen4-forward-pin)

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
}
