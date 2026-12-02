{
  lib,
  config,
  pkgs,
  ...
}: {
  options.modules.llamacpp.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.llamacpp.enable {
    services.llama-cpp = {
      enable = true;
  
      package = pkgs.llama-cpp.override {
        rocmSupport = true;
        rocmGpuTargets = [ "gfx1201" ];
      };
  
      openFirewall = false;
  
      settings = {
        host = "0.0.0.0";
        port = 8090;
  
        models-preset = (pkgs.formats.ini { }).generate "llama-models.ini" {
          "*" = {
            #c = "65536";
            c = "200000";
            parallel = "1";
  
            fit = "on";
            fit-target = "2048";
  
            flash-attn = "on";
            cache-type-k = "q8_0";
            cache-type-v = "q8_0";
  
            batch-size = "1024";
            ubatch-size = "256";
  
            jinja = "true";
            reasoning = "on";
            reasoning-preserve = "true";
  
            chat-template-kwargs =
              ''{"enable_thinking":true,"preserve_thinking":true}'';
  
            no-mmproj = "true";
          };
  
          "qwen38-27b" = {
            hf-repo = "unsloth/Qwen3.8-27B-GGUF";
            hf-file = "Qwen3.8-27B-UD-Q4_K_XL.gguf";
  
            load-on-startup = "false";
  
            temp = "1.0";
            top-p = "0.95";
            top-k = "20";
            min-p = "0.0";
            presence-penalty = "0.0";
            repeat-penalty = "1.0";
          };

          "flash-next-coder" = {
            hf-repo = "ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-Coder-GGUF";
            hf-file = "IQ1_M/Qwen3.8-Flash-Next-GSQ-RCO-IQ1_M-00001-of-00002.gguf";
          
            c = "200000";
            load-on-startup = "false";
          
            # If it runs out of VRAM at load, uncomment and raise N until it loads
            # (keeps expert weights of the first N layers in system RAM):
            # n-cpu-moe = "20";
          
            hf-repo-draft = "drluoto/Qwen3.8-Flash-Next-MTP-GGUF:Q8_0";
            spec-type = "draft-mtp";
            spec-draft-n-max = "3";
            temp = "1.0";
            top-p = "0.95";
            top-k = "20";
          };
        };
  
        models-max = 1;
        models-autoload = true;
        sleep-idle-seconds = 900;
      };
    };
  
    systemd.services.llama-cpp = {
      serviceConfig.SupplementaryGroups = [
        "render"
        "video"
      ];

      # Full speed when nothing else wants the CPU; gives way under load.
      serviceConfig.Nice = 10;
      serviceConfig.CPUWeight = 25;
      serviceConfig.IOWeight = 25;
  
      environment = {
        XDG_CACHE_HOME = "/var/cache/llama-cpp";
        MESA_SHADER_CACHE_DIR = "/var/cache/llama-cpp";
      };
    };
  };
}
