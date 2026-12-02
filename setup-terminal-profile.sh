#!/usr/bin/env bash
set -euo pipefail

if ! command -v git >/dev/null 2>&1; then
    printf '%s\n' '请先安装 Git：sudo apt install git' >&2
    exit 1
fi

profile_dir="$HOME/.config/zhicun-terminal"
profile="$profile_dir/profile.bash"
bashrc="$HOME/.bashrc"
load_line='[[ ! -r "$HOME/.config/zhicun-terminal/profile.bash" ]] || source "$HOME/.config/zhicun-terminal/profile.bash"'

mkdir -p -- "$profile_dir"
temporary_profile=$(mktemp "$profile_dir/.profile.XXXXXX")
trap 'rm -f -- "$temporary_profile"' EXIT

cat > "$temporary_profile" <<'BASH'
# Installed by setup-terminal-profile.sh.
[[ $- == *i* ]] || return 0

_terminal_profile_switch_git_user() {
    local account=${1-} email
    if (( $# != 1 )) || [[ $account != kion && $account != personal ]]; then
        printf '用法：git-switch-user {kion|personal}\n' >&2
        return 2
    fi

    case $account in
        kion) email='zhicun.tan@kiongroup.com' ;;
        personal) email='tanzc9866@126.com' ;;
    esac

    git config --global --replace-all user.name 'Zhicun Tan' &&
        git config --global --replace-all user.email "$email" &&
        printf 'Git 全局提交身份已切换为 %s（%s）\n' "$account" "$email"
}

alias git-switch-user='_terminal_profile_switch_git_user'

parse_git_prompt() {
    local branch email

    branch=$(git symbolic-ref --quiet --short HEAD 2>/dev/null) ||
        branch=$(git rev-parse --verify --short HEAD 2>/dev/null) || return 0
    email=$(git config --get user.email 2>/dev/null) || email=''

    if [[ $email == 'zhicun.tan@kiongroup.com' ]]; then
        printf '[kion: %s]' "$branch"
    else
        printf '[%s]' "$branch"
    fi
}

_terminal_profile_ros_label() {
    local workspace=${ROS_WS-} name
    name=${RosTeamWS_WS_NAME:-${workspace##*/}}
    if [[ -n $name ]]; then
        printf '[%s]' "$name"
    fi
}

_terminal_profile_git_color() {
    local status line color='0;32' staged=0 unstaged=0 untracked=0
    status=$(git status --porcelain=v1 --branch 2>/dev/null) || return 0

    while IFS= read -r line; do
        case $line in
            '## '*ahead*behind*) color='0;33' ;;
            '## '*ahead*) color='0;34' ;;
            '## '*) ;;
            '?? '*) untracked=1 ;;
            *)
                if [[ ${line:1:1} == ' ' ]]; then
                    staged=1
                else
                    unstaged=1
                fi
                ;;
        esac
    done <<< "$status"

    if (( unstaged )); then
        color='0;31'
    elif (( staged )); then
        color='1;33'
    elif (( untracked )); then
        color='1;31'
    fi
    printf '\033[%sm' "$color"
}

# Keep RosTeamWorkspace's prompt formatting when its Git fragment is available.
rtw_git_prompt='$(parse_git_bracket)\[$(set_git_color)\]$(get_gitbranch)\[\e[0;32m\]>'
if [[ ${PS1-} == *"$rtw_git_prompt"* ]]; then
    PS1=${PS1/"$rtw_git_prompt"/'\[$(set_git_color)\]$(parse_git_prompt)'}
elif [[ ${PS1-} != *'$(parse_git_prompt)'* ]]; then
    PS1='\[\e]0;$(_terminal_profile_ros_label)\a\]'
    PS1+='\[\e[1;32m\]\u\[\e[0;37m\]@\[\e[0;33m\]\h\[\e[1;33m\]${SSH_CLIENT:+-ssh}'
    PS1+='\[\e[0;37m\]:\[\e[0;36m\]$(_terminal_profile_ros_label)\[\e[0m\]'
    PS1+='\[$(_terminal_profile_git_color)\]$(parse_git_prompt)\[\e[1;35m\]\W\$\[\e[0m\] '
fi
unset rtw_git_prompt
BASH

bash -n "$temporary_profile"
if ! cmp -s -- "$temporary_profile" "$profile"; then
    mv -f -- "$temporary_profile" "$profile"
fi

if ! grep -Fxq -- "$load_line" "$bashrc" 2>/dev/null; then
    if [[ -f $bashrc ]]; then
        backup=$(mktemp "$HOME/.bashrc.before-terminal-profile.XXXXXX")
        cp -p -- "$bashrc" "$backup"
        printf '原配置已备份至 %s\n' "$backup"
    fi
    printf '\n# Portable Bash prompt and Git identities.\n%s\n' "$load_line" >> "$bashrc"
fi

printf '%s\n' '终端配置已安装。重新打开 Bash，或执行 source ~/.bashrc。'
