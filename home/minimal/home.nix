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
      };

      tools = {
      };
    };
  };

}
