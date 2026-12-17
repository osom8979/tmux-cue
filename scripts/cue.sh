#!/bin/sh
#
# tmux-cue 컨트롤러: Markdown 코드 블록을 한 단계씩 다른 tmux 팬으로 보냅니다.
#
# POSIX sh 와 표준 도구(awk, stty, dd, sed)만 씁니다. dash, bash, busybox ash,
# zsh(sh 모드) 등에서 동작합니다. 'local' 을 쓰지 않으므로 함수 안의 변수는
# 함수마다 다른 접두사를 붙여 겹치지 않게 했습니다.

CUE_VERSION=0.1.0
CUE_ROOT=$(cd -P "$(dirname "$0")/.." && pwd)

ESC=$(printf '\033')
CR=$(printf '\r')
FF=$(printf '\014')
BS=$(printf '\010')
DEL=$(printf '\177')
NL='
'
TILDE='~'

TARGET=""
FILE_ARG=""
DELAY=""
LANGS=""
LANGS_SET=0
SPLIT=""
MOUSE=""
SCEN_ARG=""
DUMP=0
WAIT_ERR=0

WORK=""
SAVED_STTY=""

usage() {
	cat <<EOF
tmux-cue $CUE_VERSION: Markdown 코드 블록을 한 단계씩 다른 tmux 팬으로 보냅니다.

사용법: cue.sh [옵션] [FILE.md]

  -t, --target PANE     명령을 보낼 팬 (기본: 같은 창에서 오른쪽에 있는 팬)
  -s, --scenario N|all  바로 열 시나리오 번호(1부터) 또는 all
  -d, --delay SEC       타이핑 효과: 글자 사이 지연(초). 0 이면 한 번에 보냄
  -l, --langs LIST      이 언어의 코드 블록만 씀 (예: "bash,sh". '-' 는 언어 표시 없음)
  -m, --mode MODE       단계 나누기: block(빈 줄·주석 기준, 기본) | line(명령 한 줄씩)
      --no-mouse        마우스 클릭과 휠을 쓰지 않음
      --dump            화면 없이 해석 결과만 출력
  -h, --help            이 도움말
  -V, --version         버전
EOF
}

die() {
	printf 'tmux-cue: %s\n' "$*" >&2
	if [ "$WAIT_ERR" = 1 ] && [ -t 0 ]; then
		printf '\n(아무 키나 누르면 닫힙니다) ' >&2
		stty -icanon -echo 2>/dev/null
		dd bs=1 count=1 >/dev/null 2>&1
	fi
	exit 1
}

need_arg() {
	[ "$1" -ge 2 ] || die "$2 옵션에 값이 필요합니다"
}

while [ $# -gt 0 ]; do
	case $1 in
	-t | --target) need_arg $# "$1"; TARGET=$2; shift 2 ;;
	-s | --scenario) need_arg $# "$1"; SCEN_ARG=$2; shift 2 ;;
	-d | --delay) need_arg $# "$1"; DELAY=$2; shift 2 ;;
	-l | --langs) need_arg $# "$1"; LANGS=$2; LANGS_SET=1; shift 2 ;;
	-m | --mode) need_arg $# "$1"; SPLIT=$2; shift 2 ;;
	--no-mouse) MOUSE=0; shift ;;
	--dump) DUMP=1; shift ;;
	--wait-on-error) WAIT_ERR=1; shift ;;
	-h | --help) usage; exit 0 ;;
	-V | --version) echo "tmux-cue $CUE_VERSION"; exit 0 ;;
	--) shift; [ $# -gt 0 ] && FILE_ARG=$1; break ;;
	-*) die "알 수 없는 옵션: $1 (--help 참고)" ;;
	*) FILE_ARG=$1; shift ;;
	esac
done

# tmux 전역 옵션 값을 읽습니다. tmux 밖이거나 값이 없으면 기본값.
tmux_opt() {
	to_v=""
	[ -n "${TMUX:-}" ] && to_v=$(tmux show-option -gqv "$1" 2>/dev/null </dev/null)
	if [ -n "$to_v" ]; then printf '%s\n' "$to_v"; else printf '%s\n' "$2"; fi
}

[ -n "$DELAY" ] || DELAY=$(tmux_opt @cue-typing-delay 0)
[ "$LANGS_SET" = 1 ] || LANGS=$(tmux_opt @cue-langs "")
[ -n "$SPLIT" ] || SPLIT=$(tmux_opt @cue-split block)
[ -n "$MOUSE" ] || MOUSE=$(tmux_opt @cue-mouse on)

case $DELAY in
*[!0-9.]* | *.*.*) DELAY=0 ;;
*[1-9]*) ;;
*) DELAY=0 ;;
esac
case $SPLIT in line) ;; *) SPLIT=block ;; esac
case $MOUSE in 0 | off | no | false) MOUSE=0 ;; *) MOUSE=1 ;; esac

# UTF-8 상자 문자를 쓸지 결정합니다.
UTF8=0
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
*[Uu][Tt][Ff]-8* | *[Uu][Tt][Ff]8*) UTF8=1 ;;
*) ;;
esac
if [ "$UTF8" = 0 ] && [ -n "${TMUX:-}" ]; then
	client_utf8=$(tmux display-message -p '#{client_utf8}' 2>/dev/null </dev/null)
	[ "$client_utf8" = 1 ] && UTF8=1
fi
COLOR=1
[ -n "${NO_COLOR:-}" ] && COLOR=0

# ─── 임시 파일 ──────────────────────────────────────────────────────────

make_work() {
	mw_base=${TMPDIR:-/tmp}
	mw_n=0
	while :; do
		WORK="$mw_base/tmux-cue.$$.$mw_n"
		mkdir -m 700 "$WORK" 2>/dev/null && break
		mw_n=$((mw_n + 1))
		[ "$mw_n" -lt 50 ] || { WORK=""; die "임시 디렉터리를 만들 수 없습니다: $mw_base"; }
	done
	DATA=$WORK/data
	META=$WORK/meta
	FLIST=$WORK/files
	: >"$DATA"
	: >"$META"
	: >"$FLIST"
}

cleanup() {
	if [ -n "$SAVED_STTY" ]; then
		printf '%s' "${ESC}[?1000l${ESC}[?1006l${ESC}[?7h${ESC}[?25h${ESC}[0m${ESC}[?1049l"
		stty "$SAVED_STTY" 2>/dev/null
	fi
	[ -n "$WORK" ] && rm -rf "$WORK"
}

# ─── 해석 ───────────────────────────────────────────────────────────────

# $1 을 해석해 DATA, NSC(시나리오 수), NST(단계 수)를 채웁니다.
parse_file() {
	if [ ! -f "$1" ] || [ ! -r "$1" ]; then
		ERR="파일을 읽을 수 없습니다: $1"
		return 1
	fi
	if ! CUE_LANGS=$LANGS CUE_SPLIT=$SPLIT LC_ALL=C awk -f "$CUE_ROOT/scripts/parse.awk" <"$1" >"$DATA.new"; then
		ERR="해석하지 못했습니다: $1"
		return 1
	fi
	pf_n=$(LC_ALL=C awk -F '\t' '$1 == "S" { s++ } $1 == "T" { t++ } END { print s + 0, t + 0 }' "$DATA.new")
	pf_sc=${pf_n% *}
	if [ "$pf_sc" -eq 0 ]; then
		ERR="보낼 코드 블록이 없습니다: ${1##*/}"
		return 1
	fi
	mv "$DATA.new" "$DATA"
	NSC=$pf_sc
	NST=${pf_n#* }
}

# ─── tmux 로 보내기 ─────────────────────────────────────────────────────

target_ok() {
	tmux display-message -p -t "$TARGET" '' >/dev/null 2>&1 </dev/null && return 0
	ERRMSG="대상 팬 $TARGET 을(를) 찾을 수 없습니다. 닫혔는지 확인하세요."
	return 1
}

# tmux 는 ';' 로 끝나는 인자를 명령 구분자로 읽으므로 끝의 ';' 는 '\;' 로 보냅니다.
tmux_text() {
	tt_s=$1
	case $tt_s in *';') tt_s="${tt_s%;}\\;" ;; *) ;; esac
	if [ "$2" = 1 ]; then
		tmux send-keys -t "$TARGET" -l -- "$tt_s" \; send-keys -t "$TARGET" Enter </dev/null
	else
		tmux send-keys -t "$TARGET" -l -- "$tt_s" </dev/null
	fi
}

tmux_key() {
	tmux send-keys -t "$TARGET" "$1" </dev/null
}

# 한 줄을 보냅니다. $2=1 이면 Enter 까지.
send_line() {
	if [ -z "$1" ]; then
		[ "$2" = 1 ] && tmux_key Enter
		return 0
	fi
	if [ "$DELAY" = 0 ]; then
		tmux_text "$1" "$2"
		return 0
	fi
	printf '%s\n' "$1" | CUE_MODE=chars LC_ALL=C awk -f "$CUE_ROOT/scripts/view.awk" >"$WORK/chars"
	while IFS= read -r sl_c <&4; do
		tmux_text "$sl_c" 0
		sleep "$DELAY"
	done 4<"$WORK/chars"
	[ "$2" = 1 ] && tmux_key Enter
	return 0
}

# 단계 $1 의 명령 줄을 모두 보냅니다. $2=1 이면 마지막 줄도 Enter. 보낸 줄 수는 SENT.
send_step() {
	LC_ALL=C awk -F '\t' -v j="$1" \
		'$1 == "C" && $2 == j { print substr($0, length($1) + length($2) + length($3) + 4) }' \
		"$DATA" >"$WORK/cmd"
	SENT=$(LC_ALL=C awk 'END { print NR }' "$WORK/cmd")
	ss_i=0
	while IFS= read -r ss_line <&3 || [ -n "$ss_line" ]; do
		ss_i=$((ss_i + 1))
		if [ "$ss_i" -lt "$SENT" ] || [ "$2" = 1 ]; then
			send_line "$ss_line" 1
		else
			send_line "$ss_line" 0
		fi
	done 3<"$WORK/cmd"
}

clear_pending() {
	if [ "$PENDING" -ge 0 ] && [ "$PENDING" != "$1" ]; then
		tmux_key C-u
		PENDING=-1
	fi
}

mark_done() {
	case $DONE in *",$1,"*) ;; *) DONE="$DONE$1," ;; esac
}

run_step() {
	rs_j=$((FIRST + CUR))
	target_ok || return 0
	clear_pending "$rs_j"
	if [ "$PENDING" = "$rs_j" ]; then
		tmux_key Enter
		SENT=1
	else
		if [ "$DELAY" != 0 ]; then
			STATUS="입력하는 중..."
			render
		fi
		send_step "$rs_j" 1
	fi
	PENDING=-1
	mark_done "$rs_j"
	if [ "$SENT" -eq 0 ]; then
		STATUS="$((CUR + 1))단계는 메모입니다 (보낸 명령 없음)"
	else
		STATUS="$((CUR + 1))단계를 보냈습니다"
	fi
	if [ "$CUR" -lt $((COUNT - 1)) ]; then
		CUR=$((CUR + 1))
	else
		STATUS="$STATUS. 마지막 단계입니다"
	fi
}

type_step() {
	ts_j=$((FIRST + CUR))
	if [ "$PENDING" = "$ts_j" ]; then
		STATUS="이미 입력했습니다. Enter 로 실행하세요"
		return 0
	fi
	target_ok || return 0
	clear_pending "$ts_j"
	if [ "$DELAY" != 0 ]; then
		STATUS="입력하는 중..."
		render
	fi
	send_step "$ts_j" 0
	if [ "$SENT" -eq 0 ]; then
		STATUS="메모 단계라 보낼 명령이 없습니다"
		return 0
	fi
	PENDING=$ts_j
	STATUS="입력만 했습니다. Enter 로 실행하세요"
}

# ─── 화면 상태 ──────────────────────────────────────────────────────────
# VIEW: files | scenarios | steps
# 커서: FCUR(파일), SCUR(시나리오), CUR(단계). VTOP 은 맨 위에 보이는 줄.

VIEW=files
FCUR=0
SCUR=0
CUR=0
VTOP=0
SEL=0
FIRST=0
COUNT=0
NSC=0
NST=0
NFILES=0
DONE=","
PENDING=-1
ALL_CUR=0
CUR_FILE=""
STATUS=""
ERRMSG=""
ROWS=24
COLS=80
RESIZED=0
KBUF=""

get_size() {
	gs_s=$(stty size 2>/dev/null)
	ROWS=${gs_s% *}
	COLS=${gs_s#* }
	case "$ROWS$COLS" in
	'' | *[!0-9]*)
		gs_s=$(tmux display-message -p -t "${TMUX_PANE:-}" '#{pane_height} #{pane_width}' 2>/dev/null </dev/null)
		ROWS=${gs_s% *}
		COLS=${gs_s#* }
		;;
	*) ;;
	esac
	case $ROWS in '' | *[!0-9]*) ROWS=24 ;; *) ;; esac
	case $COLS in '' | *[!0-9]*) COLS=80 ;; *) ;; esac
}

render() {
	case $VIEW in
	files) rd_cur=$FCUR; rd_in=$FLIST ;;
	scenarios) rd_cur=$SCUR; rd_in=$DATA ;;
	*) rd_cur=$CUR; rd_in=$DATA ;;
	esac
	CUE_MODE=render CUE_VIEW=$VIEW CUE_ROWS=$ROWS CUE_COLS=$COLS CUE_CUR=$rd_cur \
		CUE_VTOP=$VTOP CUE_SEL=$SEL CUE_FIRST=$FIRST CUE_COUNT=$COUNT CUE_DONE=$DONE \
		CUE_PENDING=$PENDING CUE_STATUS=$STATUS CUE_ERROR=$ERRMSG CUE_FILE=$CUR_FILE \
		CUE_CWD=$PWD CUE_TARGET=$TARGET CUE_UTF8=$UTF8 CUE_COLOR=$COLOR CUE_META=$META \
		LC_ALL=C awk -f "$CUE_ROOT/scripts/view.awk" "$rd_in"
	IFS= read -r VTOP <"$META"
	case $VTOP in '' | *[!0-9]*) VTOP=0 ;; *) ;; esac
}

# 현재 디렉터리(한 단계 아래까지)의 md 파일과 플러그인 예제를 목록으로 만듭니다.
scan_files() {
	: >"$FLIST.p"
	sf_pwd=$(pwd -P)
	sf_ex=$CUE_ROOT/examples/demo.md
	for sf_f in ./*.md ./*.markdown ./*/*.md ./*/*.markdown; do
		[ -f "$sf_f" ] || continue
		case $sf_f in *"$NL"* | *'	'*) continue ;; *) ;; esac
		sf_f=${sf_f#./}
		[ "$sf_pwd/$sf_f" = "$sf_ex" ] && sf_ex=""
		printf '%s\t%s\n' "$sf_f" "$sf_f" >>"$FLIST.p"
	done
	[ -n "$sf_ex" ] && [ -f "$sf_ex" ] && printf '%s\t%s\n' "$sf_ex" "[예제] tmux-cue/examples/demo.md" >>"$FLIST.p"
	LC_ALL=C awk -F '\t' '
	{
		t = ""; n = 0; inf = 0
		while ((getline l < $1) > 0 && n++ < 80) {
			if (l ~ /^[ \t]*(```|~~~)/) inf = !inf
			else if (!inf && l ~ /^# /) { t = substr(l, 3); gsub(/[`*]/, "", t); break }
		}
		close($1)
		print $1 "\t" $2 "\t" t
	}' "$FLIST.p" >"$FLIST"
	rm -f "$FLIST.p"
	NFILES=$(LC_ALL=C awk 'END { print NR }' "$FLIST")
	[ "$FCUR" -lt "$NFILES" ] || FCUR=0
}

to_files() {
	VIEW=files
	VTOP=0
	scan_files
	# 지금 열린 파일에 커서를 둡니다.
	tf_n=$(LC_ALL=C awk -F '\t' -v f="$CUR_FILE" -v d="$PWD/" \
		'$1 == f || d $1 == f { print NR - 1; exit }' "$FLIST")
	[ -n "$tf_n" ] && FCUR=$tf_n
}

save_cursor() {
	if [ "$SEL" -lt 0 ]; then
		ALL_CUR=$CUR
	else
		eval "SC_CUR_$SEL=\$CUR"
	fi
}

reset_progress() {
	rp_i=0
	while [ "$rp_i" -lt 64 ]; do
		unset "SC_CUR_$rp_i"
		rp_i=$((rp_i + 1))
	done
	DONE=","
	PENDING=-1
	ALL_CUR=0
}

# $1: 시나리오 번호(0부터), -1 이면 전체
open_scenario() {
	SEL=$1
	if [ "$SEL" -lt 0 ]; then
		FIRST=0
		COUNT=$NST
		CUR=$ALL_CUR
	else
		os_fc=$(LC_ALL=C awk -F '\t' -v s="$SEL" '$1 == "S" && $2 == s { print $3, $4; exit }' "$DATA")
		FIRST=${os_fc% *}
		COUNT=${os_fc#* }
		eval "CUR=\${SC_CUR_$SEL:-0}"
	fi
	[ "$CUR" -lt "$COUNT" ] || CUR=0
	VIEW=steps
	VTOP=0
	PENDING=-1
}

load_file() {
	lf_p=$1
	case $lf_p in
	"$TILDE"/*) lf_p=$HOME/${lf_p#"$TILDE"/} ;;
	/*) ;;
	*) lf_p=$PWD/$lf_p ;;
	esac
	if ! parse_file "$lf_p"; then
		ERRMSG=$ERR
		return 1
	fi
	CUR_FILE=$lf_p
	reset_progress
	STATUS="${lf_p##*/}: 시나리오 ${NSC}개, ${NST}단계"
	if [ "$NSC" -eq 1 ]; then
		open_scenario 0
	else
		VIEW=scenarios
		SCUR=0
		VTOP=0
	fi
	return 0
}

reload_file() {
	rl_view=$VIEW
	rl_sel=$SEL
	rl_cur=$CUR
	if ! parse_file "$CUR_FILE"; then
		ERRMSG=$ERR
		to_files
		return 0
	fi
	reset_progress
	if [ "$rl_view" = steps ]; then
		[ "$rl_sel" -lt "$NSC" ] || rl_sel=0
		if [ "$rl_sel" -lt 0 ]; then ALL_CUR=$rl_cur; else eval "SC_CUR_$rl_sel=\$rl_cur"; fi
		open_scenario "$rl_sel"
	else
		VIEW=scenarios
		[ "$SCUR" -le "$NSC" ] || SCUR=0
	fi
	STATUS="다시 읽었습니다: 시나리오 ${NSC}개, ${NST}단계"
}

go_back() {
	save_cursor
	if [ "$NSC" -gt 1 ]; then
		VIEW=scenarios
		VTOP=0
		if [ "$SEL" -lt 0 ]; then SCUR=$NSC; else SCUR=$SEL; fi
	else
		to_files
	fi
}

prompt_path() {
	printf '%s' "${ESC}[?1000l${ESC}[?1006l${ESC}[?7h${ESC}[$ROWS;1H${ESC}[0m${ESC}[K${ESC}[?25h"
	stty "$SAVED_STTY" 2>/dev/null
	printf 'md 파일 경로: '
	pp_path=""
	IFS= read -r pp_path
	tty_raw
	[ -n "$pp_path" ] && load_file "$pp_path"
}

# ─── 키 입력 ────────────────────────────────────────────────────────────

tty_raw() {
	# min 0 time 5: 0.5초 동안 입력이 없으면 빈 값으로 돌아와 창 크기 변경을 확인합니다.
	stty -icanon -echo -icrnl -ixon min 0 time 5 2>/dev/null
	printf '%s' "${ESC}[?25l${ESC}[?7l"
	[ "$MOUSE" = 1 ] && printf '%s' "${ESC}[?1000h${ESC}[?1006h"
	return 0
}

read_chunk() {
	rc_s=$(dd bs=64 count=1 2>/dev/null; echo x)
	printf '%s' "${rc_s%x}"
}

# KBUF 앞에서 키 하나를 꺼내 KEY 에 넣습니다.
read_key() {
	KEY=""
	if [ -z "$KBUF" ]; then
		KBUF=$(read_chunk)
		if [ -z "$KBUF" ]; then
			KEY=TIMEOUT
			return 0
		fi
		if [ "$KBUF" = "${ESC}" ]; then
			# ESC 하나만 왔으면 뒤따르는 바이트가 있는지 0.1초 더 봅니다.
			stty min 0 time 1 2>/dev/null
			KBUF=$KBUF$(read_chunk)
			stty min 0 time 5 2>/dev/null
		fi
	fi
	rk_p=""
	case $KBUF in
	"${ESC}[A"* | "${ESC}OA"*) KEY=UP; rk_p=3 ;;
	"${ESC}[B"* | "${ESC}OB"*) KEY=DOWN; rk_p=3 ;;
	"${ESC}[C"* | "${ESC}OC"*) KEY=RIGHT; rk_p=3 ;;
	"${ESC}[D"* | "${ESC}OD"*) KEY=LEFT; rk_p=3 ;;
	"${ESC}[H"* | "${ESC}OH"*) KEY=HOME; rk_p=3 ;;
	"${ESC}[F"* | "${ESC}OF"*) KEY=END; rk_p=3 ;;
	"${ESC}[1~"* | "${ESC}[7~"*) KEY=HOME; rk_p=4 ;;
	"${ESC}[4~"* | "${ESC}[8~"*) KEY=END; rk_p=4 ;;
	"${ESC}[5~"*) KEY=PGUP; rk_p=4 ;;
	"${ESC}[6~"*) KEY=PGDN; rk_p=4 ;;
	"${ESC}[<"*)
		rk_m=${KBUF#"${ESC}[<"}
		case $rk_m in
		*[Mm]*)
			rk_b=${rk_m%%[Mm]*}
			rk_f=${rk_m#"$rk_b"}
			KBUF=${rk_f#?}
			rk_f=${rk_f%"$KBUF"}
			# 버튼;열;행 중 버튼과 행만 씁니다.
			MB=${rk_b%%;*}
			MY=${rk_b##*;}
			KEY=IGNORE
			case "$MB$MY" in
			'' | *[!0-9]*) ;;
			*) [ "$rk_f" = M ] && KEY=MOUSE ;;
			esac
			;;
		*) KBUF=""; KEY=IGNORE ;;
		esac
		return 0
		;;
	"${ESC}[${ESC}"* | "${ESC}O${ESC}"*) KEY=IGNORE; KBUF=${KBUF#"${ESC}"}; KBUF=${KBUF#?}; return 0 ;;
	"${ESC}["*)
		# 모르는 CSI 시퀀스는 끝 바이트까지 버립니다.
		rk_t=${KBUF#"${ESC}["}
		rk_q=${rk_t%%[!0-9\;?\<=\>]*}
		rk_t=${rk_t#"$rk_q"}
		KBUF=${rk_t#?}
		KEY=IGNORE
		return 0
		;;
	"${ESC}${ESC}"* | "${ESC}") KEY=ESC; KBUF=${KBUF#"${ESC}"}; return 0 ;;
	"${ESC}"*) KEY=IGNORE; KBUF=${KBUF#"${ESC}"}; KBUF=${KBUF#?}; return 0 ;;
	*) ;;
	esac
	if [ -n "$rk_p" ]; then
		# 앞의 시퀀스(3~4 바이트)만큼 지웁니다.
		while [ "$rk_p" -gt 0 ]; do
			KBUF=${KBUF#?}
			rk_p=$((rk_p - 1))
		done
		return 0
	fi
	rk_rest=${KBUF#?}
	rk_c=${KBUF%"$rk_rest"}
	KBUF=$rk_rest
	case $rk_c in
	"$CR" | "$NL") KEY=ENTER ;;
	' ') KEY=SPACE ;;
	"$DEL" | "$BS") KEY=BACKSPACE ;;
	"$FF") KEY=CTRL_L ;;
	*) KEY=$rk_c ;;
	esac
}

# ─── 키 처리 ────────────────────────────────────────────────────────────

clamp() { # 값 개수 → 0..개수-1
	cl_v=$1
	[ "$cl_v" -ge "$2" ] && cl_v=$(($2 - 1))
	[ "$cl_v" -lt 0 ] && cl_v=0
	printf '%s' "$cl_v"
}

# 마우스: 휠은 위/아래, 왼쪽 클릭은 항목 선택(이미 선택된 항목이면 Enter).
mouse_key() {
	case $MB in
	64) KEY=UP; return 0 ;;
	65) KEY=DOWN; return 0 ;;
	0) ;;
	*) return 1 ;;
	esac
	[ "$MY" -ge 3 ] && [ "$MY" -le $((ROWS - 2)) ] || return 1
	mk_i=$(sed -n "$((MY - 1))p" "$META")
	case $mk_i in '' | *[!0-9]*) return 1 ;; *) ;; esac
	case $VIEW in
	files) mk_c=$FCUR ;;
	scenarios) mk_c=$SCUR ;;
	*) mk_c=$CUR ;;
	esac
	if [ "$mk_i" = "$mk_c" ]; then
		KEY=ENTER
		return 0
	fi
	case $VIEW in
	files) FCUR=$mk_i ;;
	scenarios) SCUR=$mk_i ;;
	*) CUR=$mk_i ;;
	esac
	return 1
}

# 목록 공통 이동. 처리했으면 0.
list_move() { # 현재값 개수 → LM
	LM=$1
	case $KEY in
	UP | k) LM=$(($1 - 1)) ;;
	DOWN | j) LM=$(($1 + 1)) ;;
	PGUP) LM=$(($1 - 5)) ;;
	PGDN) LM=$(($1 + 5)) ;;
	HOME | g) LM=0 ;;
	END | G) LM=$(($2 - 1)) ;;
	*) return 1 ;;
	esac
	LM=$(clamp "$LM" "$2")
	return 0
}

key_files() {
	if list_move "$FCUR" "$NFILES"; then
		FCUR=$LM
		return 0
	fi
	case $KEY in
	ENTER | RIGHT | l)
		if [ "$NFILES" -gt 0 ]; then
			kf_p=$(LC_ALL=C awk -F '\t' -v n=$((FCUR + 1)) 'NR == n { print $1; exit }' "$FLIST")
			load_file "$kf_p"
		fi
		;;
	o | /) prompt_path ;;
	r) scan_files; STATUS="목록을 새로 읽었습니다" ;;
	*) ;;
	esac
}

key_scenarios() {
	if list_move "$SCUR" $((NSC + 1)); then
		SCUR=$LM
		return 0
	fi
	case $KEY in
	ENTER | RIGHT | l)
		if [ "$SCUR" -ge "$NSC" ]; then open_scenario -1; else open_scenario "$SCUR"; fi
		;;
	LEFT | h | BACKSPACE) to_files ;;
	r) reload_file ;;
	*) ;;
	esac
}

key_steps() {
	if list_move "$CUR" "$COUNT"; then
		CUR=$LM
		return 0
	fi
	case $KEY in
	ENTER) run_step ;;
	SPACE) type_step ;;
	c) target_ok && tmux_key C-c && STATUS="Ctrl-C 를 보냈습니다" ;;
	CTRL_L) target_ok && tmux_key C-l && STATUS="대상 화면을 지웠습니다" ;;
	r) reload_file ;;
	LEFT | h | BACKSPACE) go_back ;;
	*) ;;
	esac
}

handle_key() {
	if [ "$KEY" = MOUSE ]; then
		mouse_key || return 0
	fi
	case $KEY in ESC | q) exit 0 ;; *) ;; esac
	case $VIEW in
	files) key_files ;;
	scenarios) key_scenarios ;;
	*) key_steps ;;
	esac
}

# ─── 대상 팬 ────────────────────────────────────────────────────────────

# --target 이 없으면 같은 창에서 내 오른쪽 팬, 없으면 다른 팬 중 첫 번째.
resolve_target() {
	if [ -z "$TARGET" ]; then
		if [ -z "${TMUX:-}" ] || [ -z "${TMUX_PANE:-}" ]; then
			ERR="tmux 안에서 실행하거나 --target 으로 팬을 지정하세요"
			return 1
		fi
		TARGET=$(tmux list-panes -t "$TMUX_PANE" -F '#{pane_id} #{pane_left} #{pane_top} #{pane_right} #{pane_bottom}' </dev/null |
			awk -v me="$TMUX_PANE" '
			{ id[NR] = $1; l[NR] = $2; t[NR] = $3; r[NR] = $4; b[NR] = $5; if ($1 == me) m = NR }
			END {
				best = ""; bl = -1
				for (i = 1; i <= NR; i++)
					if (i != m && l[i] > r[m] && t[i] <= b[m] && b[i] >= t[m] && (bl < 0 || l[i] < bl)) { best = id[i]; bl = l[i] }
				if (best == "")
					for (i = 1; i <= NR; i++)
						if (i != m) { best = id[i]; break }
				print best
			}')
		if [ -z "$TARGET" ]; then
			ERR="명령을 보낼 다른 팬이 없습니다. 창을 나누거나 --target 을 지정하세요"
			return 1
		fi
	fi
	rt_id=$(tmux display-message -p -t "$TARGET" '#{pane_id}' 2>/dev/null </dev/null)
	if [ -z "$rt_id" ]; then
		ERR="대상 팬을 찾을 수 없습니다: $TARGET"
		return 1
	fi
	TARGET=$rt_id
	if [ "$TARGET" = "${TMUX_PANE:-}" ]; then
		ERR="컨트롤러가 떠 있는 팬($TARGET)에는 보낼 수 없습니다"
		return 1
	fi
	return 0
}

# ─── 시작 ───────────────────────────────────────────────────────────────

trap cleanup EXIT
trap 'exit 130' INT TERM HUP
make_work

if [ "$DUMP" = 1 ]; then
	[ -n "$FILE_ARG" ] || die "--dump 에는 파일이 필요합니다"
	case $FILE_ARG in /*) ;; *) FILE_ARG=$PWD/$FILE_ARG ;; esac
	parse_file "$FILE_ARG" || die "$ERR"
	CUE_MODE=dump LC_ALL=C awk -f "$CUE_ROOT/scripts/view.awk" "$DATA"
	exit 0
fi

if [ ! -t 0 ] || [ ! -t 1 ]; then
	die "터미널에서 실행해야 합니다"
fi
command -v tmux >/dev/null 2>&1 || die "tmux 가 필요합니다"
resolve_target || die "$ERR"

SAVED_STTY=$(stty -g)
trap 'RESIZED=1' WINCH
printf '%s' "${ESC}[?1049h${ESC}[H${ESC}[2J"
tty_raw
get_size

if [ -n "$FILE_ARG" ] && load_file "$FILE_ARG"; then
	case $SCEN_ARG in
	all | ALL | 0) [ "$NSC" -gt 1 ] && open_scenario -1 ;;
	'' | *[!0-9]*) ;;
	*) [ "$SCEN_ARG" -le "$NSC" ] && open_scenario $((SCEN_ARG - 1)) ;;
	esac
else
	to_files
fi

DIRTY=1
while :; do
	if [ "$RESIZED" = 1 ]; then
		RESIZED=0
		get_size
		DIRTY=1
	fi
	if [ "$DIRTY" = 1 ]; then
		render
		DIRTY=0
	fi
	read_key
	case $KEY in TIMEOUT | IGNORE | '') continue ;; *) ;; esac
	DIRTY=1
	STATUS=""
	ERRMSG=""
	handle_key
done
