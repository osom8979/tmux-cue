#!/bin/sh
#
# tmux-cue 테스트
#
#   1. shellcheck (설치되어 있으면)
#   2. 해석 결과: 쓸 수 있는 셸(sh, dash, bash, busybox ash) x awk(awk, mawk, gawk, busybox) 조합이 모두 같은지
#   3. 실제 동작: 따로 띄운 tmux 서버(-L)에서 키 바인딩 경로로 컨트롤러를 열고 키를 보내 결과를 확인
#
# 사용법: sh tests/run.sh
# 지금 쓰고 있는 tmux 서버에는 아무것도 하지 않습니다.

ROOT=$(cd -P "$(dirname "$0")/.." && pwd)
SOCK=tmux-cue-test-$$
WORK=${TMPDIR:-/tmp}/tmux-cue-test.$$
unset TMUX TMUX_PANE
PASS=0
FAIL=0

mkdir -m 700 "$WORK" || exit 1

T() {
	tmux -L "$SOCK" -f /dev/null "$@"
}

cleanup() {
	cl_sock=$(T display-message -p '#{socket_path}' 2>/dev/null)
	T kill-server 2>/dev/null
	[ -n "$cl_sock" ] && rm -f "$cl_sock"
	rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

ok() {
	PASS=$((PASS + 1))
	printf '  ok    %s\n' "$1"
}

ng() {
	FAIL=$((FAIL + 1))
	printf '  FAIL  %s\n' "$1"
	if [ -n "${2:-}" ]; then
		printf '%s\n' "$2" | sed 's/^/        | /'
	fi
}

# 팬 화면에 글자가 나타날 때까지 최대 약 6초 기다립니다.
wait_for() {
	wf_i=0
	while [ "$wf_i" -lt 60 ]; do
		T capture-pane -p -t "$1" 2>/dev/null | grep -qF -- "$2" && return 0
		sleep 0.1
		wf_i=$((wf_i + 1))
	done
	return 1
}

expect_screen() { # 설명 팬 글자
	if wait_for "$2" "$3"; then
		ok "$1"
	else
		es_scr=$(T capture-pane -p -t "$2" 2>/dev/null)
		es_scr=$(printf '%s\n' "$es_scr" | sed '/^ *$/d')
		ng "$1" "$es_scr"
	fi
}

pane_count() {
	T list-panes -t "$1" 2>/dev/null | wc -l | tr -d ' '
}

wait_panes() { # 세션 개수
	wp_i=0
	while [ "$wp_i" -lt 60 ]; do
		wp_n=$(pane_count "$1")
		[ "$wp_n" = "$2" ] && return 0
		sleep 0.1
		wp_i=$((wp_i + 1))
	done
	return 1
}

# ─── 1. shellcheck ───────────────────────────────────────────────────────

echo "[shellcheck]"
if command -v shellcheck >/dev/null 2>&1; then
	sc_out=$(shellcheck -s sh -o all -e SC2250 "$ROOT/scripts/cue.sh" "$ROOT/bin/tmux-cue" "$ROOT/tmux-cue.tmux" "$ROOT/tests/run.sh" 2>&1)
	if [ -z "$sc_out" ]; then ok "경고 없음"; else ng "shellcheck" "$sc_out"; fi
else
	echo "  skip  shellcheck 가 없습니다"
fi

# ─── 2. 해석 결과 ────────────────────────────────────────────────────────

echo "[해석]"
# 셸과 awk 를 바꿔 끼우려고 이름만 맞춘 링크를 만듭니다.
shells=""
for s in sh dash bash; do
	command -v "$s" >/dev/null 2>&1 && shells="$shells $s"
done
if command -v busybox >/dev/null 2>&1; then
	mkdir -p "$WORK/bin-busybox"
	bb=$(command -v busybox)
	ln -s "$bb" "$WORK/bin-busybox/ash"
	ln -s "$bb" "$WORK/bin-busybox/awk"
	shells="$shells $WORK/bin-busybox/ash"
fi
awks=""
for a in awk mawk gawk; do
	p=$(command -v "$a" 2>/dev/null) || continue
	mkdir -p "$WORK/bin-$a"
	ln -s "$p" "$WORK/bin-$a/awk"
	awks="$awks $WORK/bin-$a"
done
[ -d "$WORK/bin-busybox" ] && awks="$awks $WORK/bin-busybox"

for doc in examples/demo.md tests/fixtures/edge.md; do
	ref=""
	refname=""
	for s in $shells; do
		for a in $awks; do
			out=$(cd "$ROOT" && PATH="$a:$PATH" "$s" scripts/cue.sh --dump "$doc" 2>&1)
			sum=$(printf '%s' "$out" | cksum)
			if [ -z "$ref" ]; then
				ref=$sum
				refname="${s##*/} + ${a##*/bin-}"
				refout=$out
			elif [ "$sum" != "$ref" ]; then
				combo="${s##*/} + ${a##*/bin-}"
				ng "$doc: $combo 결과가 $refname 과 다름" "$out"
				continue
			fi
		done
	done
	ok "$doc: 모든 셸·awk 조합의 결과가 같음"
	case $doc in
	*demo.md) want="시나리오 4개, 단계 11개" ;;
	*) want="시나리오 9개, 단계 10개" ;;
	esac
	if printf '%s\n' "$refout" | grep -qF "$want"; then ok "$doc: $want"; else ng "$doc: $want" "$refout"; fi
done

n=$(cd "$ROOT" && sh scripts/cue.sh --dump --langs console examples/demo.md | sed -n 2p)
if [ "$n" = "시나리오 1개, 단계 2개" ]; then ok "--langs console"; else ng "--langs console" "$n"; fi
n=$(cd "$ROOT" && sh scripts/cue.sh --dump --mode line examples/demo.md | sed -n 2p)
if [ "$n" = "시나리오 4개, 단계 12개" ]; then ok "--mode line"; else ng "--mode line" "$n"; fi

# ─── 3. tmux 안에서의 동작 ───────────────────────────────────────────────

echo "[tmux]"
if ! command -v tmux >/dev/null 2>&1; then
	echo "  skip  tmux 가 없습니다"
else
	HOSTNAME_NOW=$(hostname)
	mkdir -p "$WORK/proj"
	cp "$ROOT/examples/demo.md" "$WORK/proj/demo.md"
	cp "$ROOT/tests/fixtures/edge.md" "$WORK/proj/edge.md"

	T new-session -d -s base -x 200 -y 50 "sleep 600"
	T set -g escape-time 10
	T run-shell "$ROOT/tmux-cue.tmux"
	if T list-keys -T prefix | grep -q 'tmux-cue.*--key'; then ok "TPM 진입점이 prefix + T 를 묶음"; else ng "prefix + T 바인딩 없음"; fi

	# 새 세션에서 키 바인딩과 같은 방법으로 컨트롤러를 엽니다. CTRL 에 컨트롤러 팬, TGT 에 대상 팬.
	open_cue() { # 세션이름 [@cue-file]
		T set -g @cue-file "${2:-}"
		T new-session -d -s "$1" -x 180 -y 45 -c "$WORK/proj" "env PS1='$ ' ENV= sh"
		TGT=$(T display-message -p -t "$1:" '#{pane_id}')
		T run-shell -t "$TGT" "sh '$ROOT/bin/tmux-cue' --key '#{pane_id}'"
		wait_panes "$1" 2 || ng "$1: 컨트롤러 팬이 열리지 않음"
		CTRL=$(T list-panes -t "$1" -F '#{pane_id}' | grep -v "^$TGT\$")
	}

	for shname in $shells; do
		label=${shname##*/}
		T set -g @cue-shell "$shname"
		T set -g @cue-typing-delay 0

		# 파일 선택 → 시나리오 선택 → 단계 실행 → ESC
		open_cue "a-$label"
		expect_screen "$label: 파일 선택 화면" "$CTRL" "md 파일 선택"
		T send-keys -t "$CTRL" Enter
		expect_screen "$label: 시나리오 선택 화면" "$CTRL" "시나리오 선택"
		T send-keys -t "$CTRL" Enter
		expect_screen "$label: 단계 상자" "$CTRL" "인사하기"
		T send-keys -t "$CTRL" Enter
		expect_screen "$label: Enter 로 1단계 실행" "$TGT" "안녕하세요, tmux-cue 데모입니다"
		T send-keys -t "$CTRL" Enter
		expect_screen "$label: 2단계(명령 두 줄)" "$TGT" "$HOSTNAME_NOW"
		expect_screen "$label: 완료 표시" "$CTRL" "완료 2"
		T send-keys -t "$CTRL" Escape
		if wait_panes "a-$label" 1; then ok "$label: ESC 로 종료하면 팬이 닫힘"; else ng "$label: ESC 종료"; fi
		T kill-session -t "a-$label"

		# 세미콜론으로 끝나는 명령, find -exec \;
		open_cue "b-$label" "edge.md"
		expect_screen "$label: @cue-file 로 바로 열림" "$CTRL" "시나리오 선택"
		T send-keys -t "$CTRL" Enter
		expect_screen "$label: 첫 시나리오" "$CTRL" "끝이 세미콜론"
		T send-keys -t "$CTRL" Enter
		T send-keys -t "$CTRL" Enter
		expect_screen "$label: 끝이 ; 인 명령" "$TGT" 'echo "semi";'
		expect_screen "$label: find -exec {} \\;" "$TGT" "found ./edge.md"
		T send-keys -t "$CTRL" q
		wait_panes "b-$label" 1
		T kill-session -t "b-$label"
	done

	T set -g @cue-shell /bin/sh

	# 타이핑 효과: 한글과 이모지를 글자 단위로 나눠 보내도 깨지지 않아야 합니다.
	T set -g @cue-typing-delay 0.002
	open_cue c "demo.md"
	expect_screen "타이핑 효과: 시나리오 선택" "$CTRL" "시나리오 선택"
	T send-keys -t "$CTRL" Enter
	expect_screen "타이핑 효과: 단계 화면" "$CTRL" "인사하기"
	T send-keys -t "$CTRL" Enter
	expect_screen "타이핑 효과: 한글·이모지 출력" "$TGT" "안녕하세요, tmux-cue 데모입니다 👋"
	T send-keys -t "$CTRL" q
	wait_panes c 1
	T kill-session -t c
	T set -g @cue-typing-delay 0

	# Space 는 입력만, Enter 로 실행
	open_cue d "demo.md"
	expect_screen "입력만: 시나리오 선택" "$CTRL" "시나리오 선택"
	T send-keys -t "$CTRL" Down Enter
	expect_screen "입력만: 단계 화면" "$CTRL" "파일 세 개 만들기"
	T send-keys -t "$CTRL" Down Down Space
	expect_screen "입력만: 상태 메시지" "$CTRL" "입력만 했습니다"
	if T capture-pane -p -t "$TGT" | grep -q '^name = tmux-cue'; then
		ng "입력만: heredoc 이 실행되어 버림"
	else
		ok "입력만: 아직 실행 안 됨"
	fi
	T send-keys -t "$CTRL" Enter Enter
	# heredoc 을 입력하는 동안에도 "> mode = ..." 가 보이므로, cat 출력(줄 전체가 일치)을 기다립니다.
	wl_i=0
	while [ "$wl_i" -lt 60 ]; do
		T capture-pane -p -t "$TGT" | grep -qx 'mode = step-by-step' && break
		sleep 0.1
		wl_i=$((wl_i + 1))
	done
	if [ "$wl_i" -lt 60 ]; then ok "입력만: Enter 후 다음 단계(cat)까지 실행"; else ng "입력만: Enter 후 cat 출력 없음"; fi
	line3=$(sed -n 3p "$WORK/proj/config.ini" 2>/dev/null)
	line4=$(sed -n 4p "$WORK/proj/config.ini" 2>/dev/null)
	if [ -f "$WORK/proj/config.ini" ] && [ -z "$line3" ] && [ "$line4" = "mode = step-by-step" ]; then
		ok "heredoc 안의 빈 줄 보존"
	else
		cf=$(cat "$WORK/proj/config.ini" 2>&1)
		ng "heredoc 안의 빈 줄 보존" "$cf"
	fi
	T send-keys -t "$CTRL" q
	wait_panes d 1
	T kill-session -t d

	# 마우스: 다른 상자 클릭은 선택, 선택된 상자 클릭은 실행
	open_cue e "demo.md"
	expect_screen "마우스: 시나리오 선택" "$CTRL" "시나리오 선택"
	T send-keys -t "$CTRL" Enter
	expect_screen "마우스: 단계 화면" "$CTRL" "인사하기"
	E=$(printf '\033')
	row=$(T capture-pane -p -t "$CTRL" | grep -n '임시 작업 디렉터리로 이동' | cut -d: -f1)
	T send-keys -t "$CTRL" -l "${E}[<0;10;${row}M"
	expect_screen "마우스: 클릭으로 3단계 선택" "$CTRL" "3/3"
	T send-keys -t "$CTRL" -l "${E}[<0;10;${row}M"
	expect_screen "마우스: 다시 클릭하면 실행" "$TGT" "mktemp -d)\" && pwd"
	T send-keys -t "$CTRL" q
	wait_panes e 1
	T kill-session -t e

	# 메뉴·run-shell 경로: --active, 컨트롤러 팬에서 다시 열기 막기, --stop
	T set -g @cue-file ""
	T new-session -d -s g -x 180 -y 45 -c "$WORK/proj" "env PS1='$ ' ENV= sh"
	TGT=$(T display-message -p -t g: '#{pane_id}')
	T run-shell -t "$TGT" "sh '$ROOT/bin/tmux-cue' --active"
	if wait_panes g 2; then ok "--active: 활성 팬 옆에 열림"; else ng "--active: 열리지 않음"; fi
	CTRL=$(T list-panes -t g -F '#{pane_id}' | grep -v "^$TGT\$")
	expect_screen "--active: 파일 선택 화면" "$CTRL" "md 파일 선택"
	T run-shell -t "$CTRL" "sh '$ROOT/bin/tmux-cue' --active"
	T run-shell -t "$CTRL" "sh '$ROOT/bin/tmux-cue' --key '$CTRL'"
	sleep 0.5
	g_n=$(pane_count g)
	if [ "$g_n" = 2 ]; then ok "컨트롤러 팬에서는 다시 열지 않음"; else ng "컨트롤러 팬에서 또 열림 (팬 $g_n 개)"; fi
	T run-shell -t "$TGT" "sh '$ROOT/bin/tmux-cue' --stop"
	if wait_panes g 1; then ok "--stop 으로 컨트롤러가 닫힘"; else ng "--stop"; fi
	T run-shell -t "$TGT" "sh '$ROOT/bin/tmux-cue' --active '$ROOT/examples/demo.md'"
	wait_panes g 2
	CTRL=$(T list-panes -t g -F '#{pane_id}' | grep -v "^$TGT\$")
	expect_screen "--active FILE: 그 파일로 바로 열림" "$CTRL" "시나리오 선택"
	T kill-session -t g

	# 없는 파일
	open_cue f "no-such-file.md"
	expect_screen "없는 파일: 오류를 띄우고 파일 선택으로" "$CTRL" "파일을 읽을 수 없습니다"
	T send-keys -t "$CTRL" Escape
	wait_panes f 1
	T kill-session -t f
fi

echo
printf '통과 %d, 실패 %d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
