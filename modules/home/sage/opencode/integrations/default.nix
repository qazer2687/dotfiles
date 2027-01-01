{ lib, ... }@args: let
  entries = builtins.readDir ./.;
  names = lib.filter (name:
    entries.${name} == "directory" && builtins.pathExists (./. + "/${name}/default.nix")
  ) (lib.attrNames entries);
  fragments = map (name: import (./. + "/${name}/default.nix") args) names;
  merge = acc: frag: {
    packages = acc.packages ++ (frag.packages or []);
    mcp = lib.recursiveUpdate acc.mcp (frag.mcp or {});
    skills = lib.recursiveUpdate acc.skills (frag.skills or {});
    sops = lib.recursiveUpdate acc.sops (frag.sops or {});
  };
in
  lib.foldl' merge { packages = []; mcp = {}; skills = {}; sops = {}; } fragments