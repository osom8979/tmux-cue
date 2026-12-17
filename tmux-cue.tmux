#!/bin/sh
#
# TPM 진입점: prefix + @cue-key(기본 T) 를 누르면 현재 팬 왼쪽에 tmux-cue 컨트롤러를 엽니다.

CURRENT_DIR=$(cd -P "$(dirname "$0")" && pwd)

get_option() {
	go_v=$(tmux show-option -gqv "$1")
	if [ -n "$go_v" ]; then printf '%s\n' "$go_v"; else printf '%s\n' "$2"; fi
}

key=$(get_option @cue-key T)
case $key in
'' | none | off) ;;
*) tmux bind-key "$key" run-shell -b "sh '$CURRENT_DIR/bin/tmux-cue' --key '#{pane_id}'" ;;
esac
