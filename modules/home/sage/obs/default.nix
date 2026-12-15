{
  lib,
  config,
  pkgs,
  ...
}: let
  obsSink = "alsa_output.usb-3142_fifine_Microphone-00.analog-stereo";
  obsSource = "alsa_input.usb-3142_fifine_Microphone-00.iec958-stereo";

  obsSessionStart = pkgs.writeShellApplication {
    name = "obs-session-start";
    runtimeInputs = with pkgs; [bash pulseaudio gnugrep procps];
    text = ''
      rm -rf "$HOME/.config/obs-studio/.sentinel"
      if pgrep -f 'obs --minimize-to-tray' >/dev/null; then
        exit 0
      fi

      ${pkgs.coreutils}/bin/timeout 20 ${pkgs.systemd}/bin/systemctl --user start \
        xdg-desktop-portal.service xdg-desktop-portal-hyprland.service || true
      deadline=$((SECONDS + 30))
      until ${pkgs.systemd}/bin/busctl --user call org.freedesktop.DBus \
          /org/freedesktop/DBus org.freedesktop.DBus NameHasOwner \
          s org.freedesktop.portal.Desktop | ${pkgs.gnugrep}/bin/grep -q 'true'; do
        (( SECONDS < deadline )) || break
        sleep 0.5
      done

      deadline=$((SECONDS + 30))
      until ${pkgs.pulseaudio}/bin/pactl list short sinks | ${pkgs.gnugrep}/bin/grep -Fq -- '${obsSink}' \
        && ${pkgs.pulseaudio}/bin/pactl list short sources | ${pkgs.gnugrep}/bin/grep -Fq -- '${obsSource}'; do
        (( SECONDS < deadline )) || break
        sleep 0.5
      done

      ${pkgs.pulseaudio}/bin/pactl set-sink-mute '${obsSink}' 0 || true
      ${pkgs.pulseaudio}/bin/pactl set-source-mute '${obsSource}' 0 || true
      ${pkgs.pulseaudio}/bin/pactl set-sink-volume '${obsSink}' 50% || true
      exec ${pkgs.obs-studio}/bin/obs --minimize-to-tray --startreplaybuffer
    '';
  };

  obsSceneDefaults = pkgs.writeShellApplication {
    name = "obs-scene-defaults";
    runtimeInputs = with pkgs; [python3];
    text = ''
      export OBS_SCENE="$HOME/.config/obs-studio/basic/scenes/Untitled.json"
      export OBS_SINK_MONITOR='${obsSink}.monitor'
      export OBS_SOURCE='${obsSource}'
      exec ${pkgs.python3}/bin/python3 ${./scripts/obs-scene-defaults.py}
    '';
  };

  obsPickerOnce = pkgs.writeShellApplication {
    name = "obs-screen-picker-dp3";
    text = ''
      printf '[SELECTION]r/screen:DP-3\n'
    '';
  };
in {
  options.modules.obs.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.obs.enable {
    home.packages = with pkgs; [
      obs-studio
      obs-cmd
      obsSessionStart
      obsSceneDefaults
      obsPickerOnce
    ];

    xdg.configFile."hypr/xdph.conf".text = ''
      screencopy:custom_picker_binary = ${obsPickerOnce}/bin/obs-screen-picker-dp3
    '';

    home.activation.obsSceneDefaults = lib.hm.dag.entryAfter ["writeBoundary"] ''
      ${obsSceneDefaults}/bin/obs-scene-defaults
    '';
  };
}