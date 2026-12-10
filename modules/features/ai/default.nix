# AI feature namespace: cyberfighter.features.ai.*, one subdirectory per
# agent/runtime. The split that matters: `ollama` serves models, everything
# else consumes them through the one server -- N runtimes means N copies of
# the weights on one GPU.
{
  imports = [
    ./litellm/default.nix
    ./odysseus/default.nix
    ./ollama/default.nix
    ./paperclip/default.nix
  ];
}
