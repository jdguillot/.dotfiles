# Minimal home: only the default-on modules (ssh, zsh, starship, neovim with
# LazyVim, tmux, btop, lazygit, yazi, carapace) plus vim.
{
  imports = [
    ../modules
  ];

  cyberfighter.features.editor.vim.enable = true;
}
