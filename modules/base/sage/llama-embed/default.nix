{
  lib,
  config,
  pkgs,
  ...
}:
let
  # Download the GGUF once into the state dir, sha256-verified; skip if
  # present. Mirrors the retired fern pod's init-container pattern.
  fetchModel = pkgs.writeShellScript "llama-embed-fetch-model" ''
    set -eu
    MODEL=/var/lib/llama-embed/Qwen3-Embedding-0.6B-Q8_0.gguf
    if [ -f "$MODEL" ]; then
      echo "model already present, skipping download"
      exit 0
    fi
    ${pkgs.curl}/bin/curl -fL --retry 3 -o "$MODEL.part" "https://huggingface.co/Qwen/Qwen3-Embedding-0.6B-GGUF/resolve/main/Qwen3-Embedding-0.6B-Q8_0.gguf"
    echo "06507c7b42688469c4e7298b0a1e16deff06caf291cf0a5b278c308249c3e439  $MODEL.part" | ${pkgs.coreutils}/bin/sha256sum -c -
    ${pkgs.coreutils}/bin/mv "$MODEL.part" "$MODEL"
  '';
in {
  options.modules.llama-embed.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.llama-embed.enable {
    # OpenViking embedding endpoint: Qwen3-Embedding-0.6B (Q8_0, 1024-dim)
    # served CPU-only on port 8081, replacing the fern `apps/llama-cpp` pod
    # (moved 2026-12-23). The 4-core 2400G ran embeddings at 30-79 tok/s, so
    # extraction batches queued ahead of recall queries and starved the
    # opencode plugin's synchronous per-prompt OpenViking recall; the load
    # also tripped the pod's liveness probe into a SIGKILL restart cycle.
    #
    # CPU-only on purpose: strata holds ~15.3/15.9 GiB of VRAM, so a GPU
    # embedding server would squeeze the chat model. Nice/CPUWeight keep it
    # out of the way under load (same pattern the old llamacpp module used).
    # Tailnet reach: sage's INPUT chain runs tailscale's interface-based
    # ts-input before nixos-fw, so 8081 is reachable from the cluster like
    # strata's 8080 is; no firewall rule and no NAT exposure (router only
    # forwards 80/443/6881).
    systemd.services.llama-embed = {
      description = "OpenViking embedding endpoint (Qwen3-Embedding-0.6B, CPU)";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      serviceConfig = {
        ExecStartPre = "${fetchModel}";
        # Same alias, ctx-size (8192/slot across parallel 2), and quant as the
        # retired fern pod, so OpenViking only needs a URL change and the
        # existing 1024-dim vectors stay valid — no reindex.
        ExecStart = lib.concatStringsSep " " [
          "${pkgs.llama-cpp}/bin/llama-server"
          "--model" "/var/lib/llama-embed/Qwen3-Embedding-0.6B-Q8_0.gguf"
          "--alias" "qwen3-embedding-0.6b"
          "--host" "0.0.0.0"
          "--port" "8081"
          "--embeddings"
          "--ctx-size" "16384"
          "--parallel" "2"
        ];
        StateDirectory = "llama-embed";
        Restart = "always";
        RestartSec = 5;

        # Full speed when nothing else wants the CPU; gives way under load.
        Nice = 10;
        CPUWeight = 25;
        IOWeight = 25;
      };
    };
  };
}