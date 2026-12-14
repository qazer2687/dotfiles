{
  lib,
  config,
  pkgs,
  base16,
  ...
}: let
  scheme = base16 "kanagawa-dragon";

  # Generated from the base16 scheme like the waybar module, so the config
  # directory in the repo carries no literal-hex Theme.qml of its own.
  theme = pkgs.writeText "Theme.qml" ''
pragma Singleton

import QtQuick
import Quickshell

Singleton {
	readonly property color base00: "#${scheme.base00}"
	readonly property color base01: "#${scheme.base01}"
	readonly property color base02: "#${scheme.base02}"
	readonly property color base03: "#${scheme.base03}"
	readonly property color base04: "#${scheme.base04}"
	readonly property color base05: "#${scheme.base05}"
	readonly property color base06: "#${scheme.base06}"
	readonly property color base07: "#${scheme.base07}"
	readonly property color base08: "#${scheme.base08}"
	readonly property color base09: "#${scheme.base09}"
	readonly property color base0A: "#${scheme.base0A}"
	readonly property color base0B: "#${scheme.base0B}"
	readonly property color base0C: "#${scheme.base0C}"
	readonly property color base0D: "#${scheme.base0D}"
	readonly property color base0E: "#${scheme.base0E}"
	readonly property color base0F: "#${scheme.base0F}"

	readonly property color bg: base01
	readonly property color fg: base05
	readonly property color track: base02
	readonly property color inactive: base03

	// Bar height matches the old waybar (28px); modules keep 2px margins like
	// waybar's, and the bar edges get waybar's 20px clock/battery margins.
	readonly property int barHeight: 28
	readonly property int moduleMargin: 2
	readonly property int edgeMargin: 20
	readonly property int moduleGap: 8
	readonly property int modulePadX: 16
	readonly property int moduleHeight: barHeight - 2 * moduleMargin

	readonly property string fontFamily: "TX02"
	readonly property int fontSize: 15
}
'';

  bar = pkgs.runCommand "bar" { nativeBuildInputs = [pkgs.coreutils]; } ''
    mkdir -p $out
    cp -r ${./bar}/. $out/
    cp ${theme} $out/Theme.qml
  '';
in {
  options.modules.quickshell.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.quickshell.enable {
    programs.quickshell = {
      enable = true;
      configs.bar = bar;
      activeConfig = "bar";
    };
  };
}