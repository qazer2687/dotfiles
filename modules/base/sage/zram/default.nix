{
  lib,
  config,
  ...
}: {
  options.modules.zram.enable = lib.mkEnableOption "";

  config = lib.mkIf config.modules.zram.enable {
    zramSwap = {
      enable = true;
      # zstd beats lz4 on ratio: less RAM consumed per GB swapped, which
      # matters because the zram pool is made of the memory being reclaimed.
      algorithm = "zstd";
      memoryPercent = 25;
    };
  };
}
