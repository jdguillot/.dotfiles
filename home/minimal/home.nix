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

      ssh = {
        enable = true;
      };

      shell = {
      };

      editor = {
        vim.enable = true;
        neovim.enable = true;
        lazyvim.enable = true;
      };

      tools = {
        tmux.enable = true;
      };
    };
  };

}
