set -g fish_greeting ""


fish_add_path ~/.local/scripts/
fish_add_path ~/go/bin
fish_add_path ~/dev/torrent/jai/bin/

if status is-interactive
# Commands to run in interactive sessions can go here
    alias jai=jai-linux
end


# pnpm
set -gx PNPM_HOME "/home/treeplanter/.local/share/pnpm"
if not string match -q -- $PNPM_HOME $PATH
  set -gx PATH "$PNPM_HOME" $PATH
end
# pnpm end
