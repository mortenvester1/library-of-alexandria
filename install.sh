#!/bin/bash
set -eu

# string formatters
if [[ -t 1 ]]
then
  tty_escape() { printf "\033[%sm" "$1"; }
else
  tty_escape() { :; }
fi
tty_mkbold() { tty_escape "1;$1"; }
tty_underline="$(tty_escape "4;39")"
tty_blue="$(tty_mkbold 34)"
tty_red="$(tty_mkbold 31)"
tty_bold="$(tty_mkbold 39)"
tty_reset="$(tty_escape 0)"

shell_join() {
  local arg
  printf "%s" "$1"
  shift
  for arg in "$@"
  do
    printf " "
    printf "%s" "${arg// /\ }"
  done
}

info() {
  printf "${tty_blue}INFO${tty_reset}: %s\n" "$(shell_join "$@")" >&2
}

warn() {
  printf "${tty_red}WARNING${tty_reset}: %s\n" "$(shell_join "$@")" >&2
}

error() {
  printf "${tty_red}ERROR${tty_reset}: %s\n" "$(shell_join "$@")" >&2
  exit 1
}


usage() {
  cat <<EOS
library of alexandria installer
Usage: [SKIP_GIT=1] install.sh [options]
    -h, --help       Display this message.
    SKIP_GIT         Skip git operations. Use when script is run from local filesystem
EOS
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]
do
  case "$1" in
    -h | --help) usage ;;
    *)
      error "unrecognized option: '$1'"
      usage 1
      ;;
  esac
done

# Detect OS
if [[ "$(uname)" == "Darwin" ]]
then
  OS="MacOS"
elif grep -qi "cachyos" /etc/os-release 2>/dev/null
then
  OS="CachyOS"
else
  error "install is only supported on macOS and CachyOS"
fi

# Set XDG_CONFIG_HOME if not already
XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-${HOME}/.config}
XDG_DATA_HOME=${XDG_DATA_DIR:-${HOME}/.local/share}

REPO_DEST="${HOME}/git/library-of-alexandria"
if [[ -n "${SKIP_GIT-}" && -d ${REPO_DEST} ]]
then
  info "skipping git operations. Will install/upgrade based on state of local repo"
elif [[ -d "${REPO_DEST}" ]];
then
 	warn "'${REPO_DEST}' already exists. Will stash and pull main"
 	git -C ${REPO_DEST} stash push -m "library-of-alexandria-upgrade"
 	git -C ${REPO_DEST} checkout main
 	git -C ${REPO_DEST} pull
else
  info "'${REPO_DEST}' does not exist. Will clone repo"
 	mkdir -p "${HOME}/git"
 	git clone https://github.com/mortenvester1/library-of-alexandria.git ${REPO_DEST}
fi

# CachyOS package setup
if [[ "${OS}" == "CachyOS" ]]
then
  # third-party repos: copied (not stowed) so root-read config isn't user-writable
  REX_KEY_FPR="E28636AC71905C6DDE40C1EDFAA6B80F641307A7"
  REX_KEY="$(mktemp)"
  REX_GNUPGHOME="$(mktemp -d)"
  curl -fsSL -o "${REX_KEY}" https://pkgs.superlogical.com/rex/keys/rex.asc
  REX_KEY_GOT="$(gpg --homedir "${REX_GNUPGHOME}" --show-keys --with-colons "${REX_KEY}" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')"
  rm -rf "${REX_GNUPGHOME}"
  [[ "${REX_KEY_GOT}" == "${REX_KEY_FPR}" ]] || error "rex signing key fingerprint mismatch: got '${REX_KEY_GOT}'"
  sudo pacman-key --init
  sudo pacman-key --add "${REX_KEY}"
  sudo pacman-key --lsign-key "${REX_KEY_FPR}"
  rm -f "${REX_KEY}"
  sudo install -Dm644 "${REPO_DEST}/pkgs/pacman/repos/rex.conf" /etc/pacman.d/rex.conf
  grep -qxF "Include = /etc/pacman.d/rex.conf" /etc/pacman.conf \
    || echo "Include = /etc/pacman.d/rex.conf" | sudo tee -a /etc/pacman.conf > /dev/null

  sudo pacman -Syu --noconfirm
  xargs sudo pacman -S --needed --noconfirm < ${REPO_DEST}/pkgs/pacman/pkgs.txt
  xargs paru -S --needed --noconfirm < ${REPO_DEST}/pkgs/aur/pkgs.txt

  # local additions
  if [[ -s "${REPO_DEST}/pkgs/pacman/pkgs.local.txt" ]]
  then
    xargs sudo pacman -S --needed --noconfirm < ${REPO_DEST}/pkgs/pacman/pkgs.local.txt
  fi

  if [[ -s "${REPO_DEST}/pkgs/aur/pkgs.local.txt" ]]
  then
    xargs paru -S --needed --noconfirm < ${REPO_DEST}/pkgs/aur/pkgs.local.txt
  fi

  sudo systemctl enable --now docker
  sudo usermod -aG docker "$(whoami)"
  chsh -s "$(which zsh)"
fi

# install brew + install packages (macOS only)
if [[ "${OS}" == "MacOS" ]]
then
  if [[ -n $(command -v brew) ]]
  then
    info "homebrew is already installed. Will update"
    brew update
  else
    info "homebrew not installed. Will install"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi

  export PATH="/opt/homebrew/bin:$PATH"

  # Add homebrew zsh to allowed shells and set as default
  if [[ ! $(grep "$(brew --prefix)/bin/zsh" /etc/shells) ]]; then
    echo "$(brew --prefix)/bin/zsh" | sudo tee -a /etc/shells

    chsh -s "$(brew --prefix)/bin/zsh"
  fi

  # Install brew dependencies
  info "installing brew bundle. sudo access may be requested..."
  NONINTERACTIVE=1 brew bundle install --file "${REPO_DEST}/pkgs/homebrew/Brewfile"

  # local additions
  if [[ -s "${REPO_DEST}/pkgs/homebrew/Brewfile.local" ]]
  then
    info "installing local brew bundle. sudo access may be requested..."
    NONINTERACTIVE=1 brew bundle install --file "${REPO_DEST}/pkgs/homebrew/Brewfile.local"
  fi
fi

# setup dotfiles
info "installing dotfiles..."
# Ensure gitignored AGENTS.local.md exists so tracked symlinks aren't dangling after fresh clone
touch "${REPO_DEST}/dotfiles/common/AGENTS.local.md"
stow --target ${HOME} --dir "${REPO_DEST}/dotfiles" -R --no-folding git gnupg starship vim zsh k9s ghostty
chmod 700 "${HOME}/.config/gnupg"
if [[ "${OS}" == "MacOS" || "${OS}" == "CachyOS" ]]
then
  stow --target ${HOME} --dir "${REPO_DEST}/dotfiles" -R --no-folding zed opencode claude omp codex skillshare rex
fi

# link personal skills into every agent skill dir
if [[ -n $(command -v skillshare) ]]
then
  info "syncing skills..."
  skillshare sync
fi

# bootstrap zinit + plugins; bypass stowed git insteadOf rewrite (no SSH keys yet on fresh installs)
info "bootstrapping zinit..."
GIT_CONFIG_GLOBAL=/dev/null zsh -i -l -c "true" || warn "zinit bootstrap had errors; check first shell startup"

info "installation complete. You should reload your shell with 'exec \$SHELL'"
