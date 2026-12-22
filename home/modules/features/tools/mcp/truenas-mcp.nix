# TrueNAS's official MCP server (truenas/mcp), built from the release tag.
# The pin is frozen: a bump also needs the offline-cache hash refreshed and
# the missing-hashes file regenerated from the new yarn.lock with
# `yarn-berry-fetcher missing-hashes yarn.lock`.
{ pkgs }:

let
  pins = import ../../../../../.tack;
  src = pins.truenas-mcp;
  yarn-berry = pkgs.yarn-berry_4;
  nodejs = pkgs.nodejs_22;
  # Upstream's yarn writes an older lockfile version than nixpkgs' yarn, which
  # then re-resolves every entry online. The entries are unchanged by that
  # migration, so only the header moves, for the fetcher and the build alike.
  lockfileHeader = ''
    sed -i '/^__metadata:/,/^$/ s/^  version: .*/  version: ${yarn-berry.lockfileVersion}/' yarn.lock
  '';
in
pkgs.stdenv.mkDerivation (finalAttrs: {
  pname = "truenas-mcp";
  inherit (pins._meta.truenas-mcp) version;
  inherit src;

  missingHashes = ./truenas-mcp-missing-hashes.json;
  offlineCache = yarn-berry.fetchYarnBerryDeps {
    inherit (finalAttrs) src missingHashes;
    postPatch = lockfileHeader;
    hash = "sha256-qYzw6QQeiN6RAipaPissZQdjVc+2OZ6kwp3Ue16RE0o=";
  };

  nativeBuildInputs = [
    nodejs
    yarn-berry
    yarn-berry.yarnBerryConfigHook
    pkgs.makeWrapper
  ];

  # Install scripts only serve the test tooling (node-pty's native build).
  env.YARN_ENABLE_SCRIPTS = "0";

  # The server reports the version from its package.json, which the
  # release job stamps; the tagged source still says 0.0.0.
  postPatch = lockfileHeader + ''
    for f in packages/base/package.json packages/server/package.json; do
      ${pkgs.lib.getExe pkgs.jq} '.version = "${finalAttrs.version}"' $f > $f.tmp
      mv $f.tmp $f
    done
  '';

  buildPhase = ''
    runHook preBuild
    yarn build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    yarn workspaces focus --production @truenas/mcp
    mkdir -p $out/lib/truenas-mcp/packages $out/bin
    cp -r node_modules package.json $out/lib/truenas-mcp/
    for p in base server; do
      mkdir -p $out/lib/truenas-mcp/packages/$p
      cp -r packages/$p/dist packages/$p/package.json $out/lib/truenas-mcp/packages/$p/
    done
    makeWrapper ${nodejs}/bin/node $out/bin/truenas-mcp \
      --add-flags $out/lib/truenas-mcp/packages/server/dist/cli.js
    runHook postInstall
  '';

  meta = {
    description = "Official TrueNAS MCP server";
    homepage = "https://github.com/truenas/mcp";
    license = pkgs.lib.licenses.agpl3Only;
    mainProgram = "truenas-mcp";
  };
})
