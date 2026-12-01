{
  pkgs,
  ...
}:
{
  imports = [
    ../modules
  ];

  cyberfighter = {
    features = {

      shell = {
      };

      editor = {
        vim.enable = true;
        neovim.enable = true;
        lazyvim.enable = true;
      };

      tools = {
      };
    };
  };

}
