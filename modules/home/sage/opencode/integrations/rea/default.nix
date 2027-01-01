{ pkgs, ... }: {
  packages = [ pkgs.rea ];

  mcp = {
    rea = {
      type = "local";
      command = [ "${pkgs.rea}/bin/rea" "mcp" ];
    };
  };

  # The skill ships inside the package; the attribute name becomes the skill id.
  skills = {
    reverse-engineer-anything = "${pkgs.rea}/lib/node_modules/rea-agents/skills/reverse-engineer-anything";
  };
}