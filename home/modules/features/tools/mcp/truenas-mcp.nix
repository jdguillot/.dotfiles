# TrueNAS's own MCP server (truenas/truenas-mcp), built from the release tag.
# The pin is frozen: a bump also needs vendorHash refreshed, so
# `tack update truenas-mcp` (it stays frozen), then fix the hash.
{ pkgs }:

let
  pins = import ../../../../../.tack;
  src = pins.truenas-mcp;
  # Retiring the workaround leaves `pkgs.buildGoModule;`.
  buildGoModule =
    pkgs.buildGoModule
  ;
in
buildGoModule (finalAttrs: {
  pname = "truenas-mcp";
  inherit (pins._meta.truenas-mcp) version;
  inherit src;

  vendorHash = "sha256-RCcyGLepRB1YMTb6hvAyskYTzHrKlwqjRdnRLfdydls=";

  subPackages = [ "cmd/truenas-mcp" ];
  env.CGO_ENABLED = 0;
  ldflags = [
    "-s"
    "-w"
    "-X main.Version=${finalAttrs.version}"
  ];

  meta = {
    description = "TrueNAS MCP server";
    homepage = "https://github.com/truenas/truenas-mcp";
    license = pkgs.lib.licenses.gpl3Only;
    mainProgram = "truenas-mcp";
  };
})
