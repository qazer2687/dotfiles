{
  lib,
  stdenv,
  pkg-config,
  glib,
  librsvg,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "strata-tray";
  version = "0.1.0";
  src = ./.;

  nativeBuildInputs = [
    pkg-config
    librsvg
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
    # the bar's icon-size first, then in IconThemePath itself. A "scalable" folder is deliberately
    # left out: it matches every size, and gdk-pixbuf is not guaranteed to load the SVG there.
    for size in 16 24 32 48 64; do
      dir="$out/share/strata-tray/hicolor/''${size}x''${size}/apps"
      mkdir -p "$dir"
      rsvg-convert -w "$size" -h "$size" -o "$dir/strata.png" strata-mark.svg
      rsvg-convert -w "$size" -h "$size" -o "$dir/strata-idle.png" strata-mark-idle.svg
    done

    rsvg-convert -w 96 -h 96 -o "$out/share/strata-tray/strata.png" strata-mark.svg
    rsvg-convert -w 96 -h 96 -o "$out/share/strata-tray/strata-idle.png" strata-mark-idle.svg

    # The marks themselves, so the rasters can be regenerated or restyled.
    install -Dm644 strata-mark.svg "$out/share/strata-tray/strata.svg"
    install -Dm644 strata-mark-idle.svg "$out/share/strata-tray/strata-idle.svg"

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
