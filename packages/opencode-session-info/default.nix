{
  lib,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation {
  pname = "opencode-session-info";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./package.json
      ./tui.tsx
    ];
  };

  installPhase = ''
    runHook preInstall
    install -Dm644 package.json -t "$out"
    install -Dm644 tui.tsx -t "$out"
    runHook postInstall
  '';

  meta = {
    description = "OpenCode TUI plugin: cumulative session token totals and message counts in the sidebar";
    platforms = lib.platforms.all;
  };
}