{
  lib,
  stdenv,
  pkg-config,
  hyprland,
}:
stdenv.mkDerivation {
  pname = "hyprspeed";
  version = "0.2.0";
  src = ./.;

  nativeBuildInputs = [pkg-config] ++ hyprland.nativeBuildInputs;
  buildInputs = [hyprland] ++ hyprland.buildInputs;

  dontUseCmakeConfigure = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 hyprspeed.so $out/lib/libhyprspeed.so
    runHook postInstall
  '';

  meta = {
    description = "3x3 speed-dial workspace preview for Hyprland";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.linux;
  };
}
