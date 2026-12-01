{
  lib,
  ...
}:

{
  options.cyberfighter.features.themes = {
    activeTheme = lib.mkOption {
      type = lib.types.attrs;
      default = import ./catppuccin-frappe-blue.nix;
      description = "Color palette of the theme identity (Catppuccin Frappé, blue accent)";
    };
  };
}
