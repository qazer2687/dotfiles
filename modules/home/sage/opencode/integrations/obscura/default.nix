{ lib, pkgs, ... }: {
  packages = [ pkgs.obscura ];

  mcp = {
    obscura = {
      type = "local";
      command = [ (lib.getExe pkgs.obscura) "mcp" "--slim" ];
    };
  };

  skills = { obscura = ./.; };
}