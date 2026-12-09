{
  lib,
  stdenv,
  pkg-config,
  glib,
  imagemagick,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "strata-tray";
  version = "0.1.0";
  src = ./.;

  nativeBuildInputs = [
    pkg-config
    imagemagick
  ];
  buildInputs = [ glib ];

  NIX_CFLAGS_COMPILE = [ "-Wall" ];

  buildPhase = ''
    runHook preBuild

    # ICON_DIR is the folder the item hands the tray host as IconThemePath, so the icons baked
    # into this same store path are the ones the bar shows.

    cc strata-tray.c -o strata-tray \
      $(pkg-config --cflags --libs gio-2.0) \
      -DICON_DIR="\"$out/share/strata-tray\""

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 strata-tray -t $out/bin

    # Waybar looks for <IconName>.png in IconThemePath/hicolor/<size>/<context>/, closest size to
    # the bar's icon-size first, then in IconThemePath itself. The marks are hand-drawn 48x48
    # PNGs (strata-enabled.png serves, strata-disabled.png does not), resized down from there.
    for size in 16 24 32 48 64; do
      dir="$out/share/strata-tray/hicolor/''${size}x''${size}/apps"
      mkdir -p "$dir"
      magick strata-enabled.png -resize ''${size}x''${size} "$dir/strata.png"
      magick strata-disabled.png -resize ''${size}x''${size} "$dir/strata-idle.png"
    done

    magick strata-enabled.png -resize 96x96 "$out/share/strata-tray/strata.png"
    magick strata-disabled.png -resize 96x96 "$out/share/strata-tray/strata-idle.png"

    runHook postInstall
  '';

  meta = {
    description = "Tray icon whose menu starts and stops a strata launch";
    homepage = "https://github.com/Niko1221/Strata";
    license = lib.licenses.mit;
    mainProgram = "strata-tray";
    platforms = lib.platforms.linux;
  };
})