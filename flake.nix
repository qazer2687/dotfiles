{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    niri-package = {
      url = "github:urayde/niri";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.niri-unstable.follows = "niri-package";
    };
    asahi.url = "github:nix-community/nixos-apple-silicon";
    #asahi.url = "github:nix-community/nixos-apple-silicon/749992a1cd11092ac9eea8a05fb953f591df59db";
    sops-nix.url = "github:Mic92/sops-nix";
    flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    #hyprland.url = "github:hyprwm/Hyprland/c8b5023bb0610be4d1d2987ef05168834b2661ba";
    hyprland.url = "github:hyprwm/Hyprland";

    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

    # Chaotic-Nyx: the CachyOS-signed (Easy Anti-Cheat v2) kernel and systemd-boot.
    # Only used by modules/base/sage/fortnite.
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    # Personal
    nix-base16.url = "github:qazer2687/nix-base16";
    helium = {
      url = "github:schembriaiden/helium-browser-nix-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {self, ...} @ inputs: {
    overlays = import ./overlays {inherit inputs;};

    nixosConfigurations = {
      # Desktop
      sage = (import ./flake/sage) {inherit inputs self;};

      # Primary Laptop
      jet = (import ./flake/jet) {inherit inputs self;};

      # Secondary Laptop
      coal = (import ./flake/coal) {inherit inputs self;};
    };
  };
}
