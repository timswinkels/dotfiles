# If you come from bash you might have to change your $PATH.
typeset -U path PATH   # zsh: drop duplicates automatically
path+=($HOME/.local/bin $HOME/.devcontainers/bin)
export TZ='Europe/Amsterdam'

# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# Set name of the theme to load --- if set to "random", it will
# load a random theme each time oh-my-zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/robbyrussell/oh-my-zsh/wiki/Themes
# ZSH_THEME="robbyrussell"
source "/opt/homebrew/opt/spaceship/spaceship.zsh"

SPACESHIP_PROMPT_ORDER=(
  dir
  git
  line_sep
  char
)

SPACESHIP_DIR_TRUNC_REPO=true
SPACESHIP_DIR_COLOR="blue"
SPACESHIP_GIT_BRANCH_COLOR="magenta"
SPACESHIP_GIT_STATUS_COLOR="cyan"

# Which plugins would you like to load?
# Standard plugins can be found in ~/.oh-my-zsh/plugins/*
# Custom plugins may be added to ~/.oh-my-zsh/custom/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(
  git
)

source $ZSH/oh-my-zsh.sh

# Set personal aliases, overriding those provided by oh-my-zsh libs,
# plugins, and themes. Aliases can be placed here, though oh-my-zsh
# users are encouraged to define aliases within the ZSH_CUSTOM folder.
# For a full list of active aliases, run `alias`.
alias vim="nvim"
alias v="nvim"
alias gprune="git checkout main && git fetch --prune && git pull --rebase origin HEAD && git branch -l | xargs git branch -D"
alias ls='eza -lha --icons=auto'

# Set up fzf key bindings and fuzzy completion
source <(fzf --zsh)

# Direnv for
eval "$(direnv hook zsh)"

# Mise for managing language runtimes (node, python, etc.)
eval "$(mise activate zsh)"

# Zoxide for fast navigation.
# Must be initialized LAST: zoxide warns if direnv/mise register their
# chpwd/precmd hooks after it (see _ZO_DOCTOR).
eval "$(zoxide init zsh --cmd cd)"

# Make lazydocker work with Docker through Colima
export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"

# Devcontainer shortcuts
# `dcbuild` bakes user tools into the image via additional features.
# `dcup` brings the container up and pulls user shell config via dotfiles.
# Edit ~/dotfiles/devcontainer/default-features.json to change defaults.
# SSH agent: Colima (`forwardAgent: true` in ~/.colima/default/colima.yaml) links
# the host agent to /run/host-services/ssh-auth.sock in its VM — the same path
# Docker Desktop uses — so dc-up bind-mounts it and every dc* sets SSH_AUTH_SOCK.
# Git identity: a copy of ~/.gitconfig.local is mounted and symlinked into the
# container user's home by devcontainer_install.sh. Never mount the real file:
# the host's git config includes it, so a container writing to it could make
# the host run arbitrary commands (core.pager, core.sshCommand, aliases, ...).
DC_SSH_SOCK=/run/host-services/ssh-auth.sock
alias dc-build='devcontainer build'
unalias dc-up 2>/dev/null  # was an alias; avoid a parse error on re-source
dc-up() {
  local -a mounts=(--mount "type=bind,source=$DC_SSH_SOCK,target=$DC_SSH_SOCK")
  if [[ -f ~/.gitconfig.local ]]; then
    # Under $HOME so Colima's default mount makes it visible to Docker
    local copy=~/.cache/devcontainer/gitconfig.local
    mkdir -p "${copy:h}"
    rm -f "$copy" && cp ~/.gitconfig.local "$copy" || return
    mounts+=(--mount "type=bind,source=$copy,target=/run/host-gitconfig.local")
  fi
  local result
  result=$(devcontainer up \
    --dotfiles-repository https://github.com/timswinkels/dotfiles \
    --dotfiles-target-path '~/dotfiles' \
    --dotfiles-install-command devcontainer_install.sh \
    --additional-features "$(jq -c . ~/dotfiles/devcontainer/default-features.json)" \
    "${mounts[@]}" \
    --remote-env "SSH_AUTH_SOCK=$DC_SSH_SOCK" \
    "$@") || { print -r -- "$result"; return 1; }
  print -r -- "$result"
  _dc_rex_register "$result"
}

# Rex: the rex and sshd features (default-features.json) run a Rex server in the
# container on its Unix socket only. Register the container as the Rex host
# `dc-<folder name>` at ssh://<remoteUser>@dc-<container id>, which
# devcontainer/ssh_config (included from ~/.ssh/config) reaches through
# `docker exec ... sshd -i`, and authorize the ssh-agent's keys for the remote user.
_dc_rex_register() {
  command -v rex >/dev/null || return 0
  local id user folder name endpoint
  id=$(jq -r '.containerId // empty' <<<"$1" 2>/dev/null)
  user=$(jq -r '.remoteUser // empty' <<<"$1" 2>/dev/null)
  [[ -n $id && -n $user ]] || return 0
  # Projects whose features were overridden may lack rex or sshd: nothing to do.
  docker exec "$id" sh -c 'command -v rex && test -x /usr/sbin/sshd' >/dev/null 2>&1 || return 0
  folder=$(docker inspect --format '{{ index .Config.Labels "devcontainer.local_folder" }}' "$id") || return 0
  name=${${${folder:t}:l}//[^a-z0-9-]/-}
  endpoint="ssh://$user@dc-${id:0:12}"
  ssh-add -L 2>/dev/null | grep '^ssh-' | docker exec -i -u "$user" "$id" sh -c '
    umask 077; mkdir -p ~/.ssh; touch ~/.ssh/authorized_keys
    while IFS= read -r key; do
      grep -qxF "$key" ~/.ssh/authorized_keys || printf "%s\n" "$key" >> ~/.ssh/authorized_keys
    done'
  local current
  current=$(rex hosts --json 2>/dev/null \
    | jq -r --arg l "dc-$name" '.hosts[] | select(.host.label == $l) | .host.endpoints | join(" ")')
  if [[ -z $current ]]; then
    rex hosts add "dc-$name" "$endpoint" >/dev/null
  elif [[ $current != $endpoint ]]; then
    rex hosts edit "dc-$name" --endpoint "$endpoint" >/dev/null
  fi
  print -r -- "Rex: connect to dc-$name (rex -S dc-$name ls, or the Rex app)"
}
alias dc-exec='devcontainer exec --remote-env "SSH_AUTH_SOCK=$DC_SSH_SOCK"'
alias dc='devcontainer exec --remote-env "SSH_AUTH_SOCK=$DC_SSH_SOCK" zsh'

dc-stop() {
  local projects
  projects=$(docker ps -aq --filter "label=devcontainer.local_folder" \
    | xargs -r docker inspect --format '{{ index .Config.Labels "com.docker.compose.project" }}' 2>/dev/null \
    | sort -u | grep -v '^$')
  for p in ${(f)projects}; do
    docker ps -q --filter "label=com.docker.compose.project=$p" | xargs -r docker stop
  done
  docker ps -q --filter "label=devcontainer.local_folder" | xargs -r docker stop
}

dc-rm() {
  local projects
  projects=$(docker ps -aq --filter "label=devcontainer.local_folder" \
    | xargs -r docker inspect --format '{{ index .Config.Labels "com.docker.compose.project" }}' 2>/dev/null \
    | sort -u | grep -v '^$')
  for p in ${(f)projects}; do
    docker ps -aq --filter "label=com.docker.compose.project=$p" | xargs -r docker rm -f
  done
  docker ps -aq --filter "label=devcontainer.local_folder" | xargs -r docker rm -f
}
