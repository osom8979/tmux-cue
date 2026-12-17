# view.awk: tmux-cue 화면 그리기와 보조 기능.
#
# POSIX awk 로 작성했고 LC_ALL=C(바이트 단위)로 실행합니다. 한글·한자·이모지의 화면 폭은
# UTF-8 바이트열을 코드 포인트 범위와 비교해 직접 계산합니다. UTF-8 바이트열의 사전순은
# 코드 포인트 순서와 같으므로 문자열 비교만으로 범위를 판정할 수 있습니다.
#
# CUE_MODE
#   render  화면 한 장을 그립니다. (입력: 데이터 파일, files 화면이면 파일 목록)
#   chars   입력 줄을 글자 하나씩 한 줄에 출력합니다. (타이핑 효과용)
#   dump    데이터 파일을 사람이 읽는 형태로 출력합니다.
#
# render 가 읽는 환경 변수
#   CUE_VIEW(files|scenarios|steps) CUE_ROWS CUE_COLS CUE_CUR CUE_VTOP CUE_SEL CUE_FIRST
#   CUE_COUNT CUE_DONE CUE_PENDING CUE_STATUS CUE_ERROR CUE_FILE CUE_CWD CUE_TARGET
#   CUE_UTF8 CUE_COLOR CUE_META(스크롤 위치와 줄별 항목 번호를 적을 파일)

BEGIN {
	FS = "\t"
	MODE = ENVIRON["CUE_MODE"]
	VIEW = ENVIRON["CUE_VIEW"]
	# UTF-8 을 스스로 이해하는 awk 이면 글자 단위, 아니면 바이트 단위로 동작합니다.
	BYTEMODE = (length("\352\260\200") == 3)
}

MODE == "chars" {
	chars($0)
	next
}

VIEW == "files" {
	NFILES++
	FP[NFILES] = $1
	FL[NFILES] = $2
	FT[NFILES] = $3
	next
}

$1 == "D" {
	DOC = rest(2)
	next
}

$1 == "S" {
	s = $2 + 0
	SCF[s] = $3 + 0
	SCC[s] = $4 + 0
	SCL[s] = $5
	SCLN[s] = $6
	SCN[s] = rest(7)
	if (s + 1 > NSC)
		NSC = s + 1
	next
}

$1 == "T" {
	j = $2 + 0
	TSC[j] = $3 + 0
	TNOTE[j] = $4 + 0
	TT[j] = rest(5)
	if (j + 1 > NST)
		NST = j + 1
	next
}

$1 == "X" {
	j = $2 + 0
	XD[j, ++XN[j]] = rest(3)
	next
}

$1 == "C" {
	j = $2 + 0
	CN[j]++
	CP[j, CN[j]] = $3 + 0
	CC[j, CN[j]] = rest(4)
	next
}

END {
	if (MODE == "render")
		render()
	else if (MODE == "dump")
		dump()
}

# n 번째 필드부터 줄 끝까지 (필드 안의 탭도 그대로)
function rest(n,    i, p) {
	p = 1
	for (i = 1; i < n; i++)
		p += length($i) + 1
	return substr($0, p)
}

# ─── 글자 폭 ───────────────────────────────────────────────────────────

# s 의 i 번째 위치에서 시작하는 글자 하나의 길이(awk 문자열 단위)
function clen(s, i,    b) {
	if (!BYTEMODE)
		return 1
	b = substr(s, i, 1)
	if (b < "\300")
		return 1
	if (b < "\340")
		return 2
	if (b < "\360")
		return 3
	return 4
}

# 글자 하나(UTF-8 바이트열)의 화면 폭: 0, 1, 2
function cw(c) {
	if (c < "\200")
		return 1
	# 결합 문자, 폭 없는 공백, 이체 선택자, 한글 중성·종성 자모
	if ((c >= "\314\200" && c <= "\315\257") || (c >= "\342\200\213" && c <= "\342\200\217") || (c >= "\357\270\200" && c <= "\357\270\217") || (c >= "\341\205\240" && c <= "\341\207\277"))
		return 0
	if ((c >= "\341\204\200" && c <= "\341\205\237") || (c >= "\342\272\200" && c <= "\343\200\276") || (c >= "\343\201\201" && c <= "\343\217\277") || (c >= "\343\220\200" && c <= "\344\266\277") || (c >= "\344\270\200" && c <= "\351\277\277") || (c >= "\352\200\200" && c <= "\352\223\217") || (c >= "\352\245\240" && c <= "\352\245\277") || (c >= "\352\260\200" && c <= "\355\236\243") || (c >= "\357\244\200" && c <= "\357\253\277") || (c >= "\357\270\260" && c <= "\357\271\217") || (c >= "\357\274\200" && c <= "\357\275\240") || (c >= "\357\277\240" && c <= "\357\277\246") || (c >= "\360\237\214\200" && c <= "\360\237\231\217") || (c >= "\360\237\232\200" && c <= "\360\237\233\277") || (c >= "\360\237\244\200" && c <= "\360\237\253\277") || (c >= "\360\240\200\200" && c <= "\360\277\277\275"))
		return 2
	return 1
}

function swidth(s,    i, L, k, w) {
	if (s !~ /[^ -~]/)
		return length(s)
	w = 0
	i = 1
	L = length(s)
	while (i <= L) {
		k = clen(s, i)
		w += cw(substr(s, i, k))
		i += k
	}
	return w
}

# 탭은 공백으로, 제어 문자는 ? 로 바꿉니다.
function san(s) {
	gsub(/\t/, "    ", s)
	gsub(/[\001-\037\177]/, "?", s)
	return s
}

# s 를 폭 max 이하의 줄로 나눕니다(가능하면 공백에서). 결과: WL[1..n], WW[1..n]
function wrap(s, max,    n, p, cut, chunk, i, L, k, c, w, cur, curw, sp, spw) {
	n = 0
	if (max < 4)
		max = 4
	if (s !~ /[^ -~]/) {
		while (length(s) > max) {
			cut = max
			chunk = substr(s, 1, max + 1)
			for (p = max + 1; p > 1; p--)
				if (substr(chunk, p, 1) == " ")
					break
			if (p > 1 && substr(s, 1, p - 1) ~ /[^ ]/)
				cut = p - 1
			WL[++n] = substr(s, 1, cut)
			WW[n] = cut
			s = substr(s, cut + 1)
			if (substr(s, 1, 1) == " ")
				s = substr(s, 2)
		}
		WL[++n] = s
		WW[n] = length(s)
		return n
	}
	cur = ""
	curw = 0
	sp = 0
	spw = 0
	i = 1
	L = length(s)
	while (i <= L) {
		k = clen(s, i)
		c = substr(s, i, k)
		i += k
		w = cw(c)
		if (curw + w > max && curw > 0) {
			if (c == " ") {
				WL[++n] = cur
				WW[n] = curw
				cur = ""
				curw = 0
				sp = 0
				continue
			}
			if (sp > 0) {
				WL[++n] = substr(cur, 1, sp - 1)
				WW[n] = spw
				cur = substr(cur, sp + 1)
				curw = curw - spw - 1
			} else {
				WL[++n] = cur
				WW[n] = curw
				cur = ""
				curw = 0
			}
			sp = 0
			if (curw + w > max && curw > 0) {
				WL[++n] = cur
				WW[n] = curw
				cur = ""
				curw = 0
			}
		}
		if (c == " " && cur ~ /[^ ]/) {
			sp = length(cur) + 1
			spw = curw
		}
		cur = cur c
		curw += w
	}
	WL[++n] = cur
	WW[n] = curw
	return n
}

# 폭 max 에 맞게 자릅니다. 잘렸으면 말줄임표를 붙입니다. 결과 폭은 TW.
function trunc(s, max,    i, L, k, c, w, out, ow) {
	if (max <= 0) {
		TW = 0
		return ""
	}
	TW = swidth(s)
	if (TW <= max)
		return s
	out = ""
	ow = 0
	i = 1
	L = length(s)
	while (i <= L) {
		k = clen(s, i)
		c = substr(s, i, k)
		w = cw(c)
		if (ow + w > max - 1)
			break
		out = out c
		ow += w
		i += k
	}
	TW = ow + 1
	return out G_ELL
}

function pad(n,    s) {
	s = ""
	while (n-- > 0)
		s = s " "
	return s
}

function rep(ch, n,    s) {
	s = ""
	while (n-- > 0)
		s = s ch
	return s
}

function chars(s,    i, L, k) {
	i = 1
	L = length(s)
	while (i <= L) {
		k = clen(s, i)
		print substr(s, i, k)
		i += k
	}
}

# ─── 화면 ──────────────────────────────────────────────────────────────

function setup(    color) {
	E = "\033"
	R = E "[0m"
	BOLD = E "[1m"
	DIM = E "[2m"
	REV = E "[7m"
	color = (ENVIRON["CUE_COLOR"] != "0")
	C_CUR = color ? E "[1;36m" : BOLD
	C_MARK = color ? E "[1;33m" : BOLD
	C_OK = color ? E "[32m" : ""
	C_ERR = color ? E "[1;31m" : BOLD
	C_BOX = color ? E "[90m" : ""
	C_PROMPT = color ? E "[32m" : ""
	if (ENVIRON["CUE_UTF8"] == "1") {
		G_TL = "╭"
		G_TR = "╮"
		G_BL = "╰"
		G_BR = "╯"
		G_H = "─"
		G_V = "│"
		G_OK = "✓"
		G_ELL = "…"
		G_DOT = "·"
		G_ARROW = "→"
		G_UP = "▲"
		G_DOWN = "▼"
		K_ENTER = "⏎"
		K_SPACE = "␣"
		K_UPDOWN = "↑↓"
		K_LEFT = "←"
	} else {
		G_TL = "+"
		G_TR = "+"
		G_BL = "+"
		G_BR = "+"
		G_H = "-"
		G_V = "|"
		G_OK = "v"
		G_ELL = "~"
		G_DOT = "-"
		G_ARROW = "->"
		G_UP = "^"
		G_DOWN = "v"
		K_ENTER = "Enter"
		K_SPACE = "Space"
		K_UPDOWN = "Up/Down"
		K_LEFT = "Left"
	}
}

function add(s, owner) {
	BODY[++NB] = s
	OWN[NB] = owner
}

function put(row, s) {
	return E "[" row ";1H" s R E "[K"
}

function render(    i, o, out, left, right, mid, avail, mw, h2, name, suffix, msg, ind, hint, ndone, k, meta) {
	setup()
	ROWS = ENVIRON["CUE_ROWS"] + 0
	COLS = ENVIRON["CUE_COLS"] + 0
	CUR = ENVIRON["CUE_CUR"] + 0
	BH = ROWS - 4
	if (BH < 1)
		BH = 1
	NB = 0
	S0 = 1
	S1 = 1
	if (VIEW == "files")
		body_files()
	else if (VIEW == "scenarios")
		body_scen()
	else
		body_steps()
	scroll()

	# 머리 1: 이름, 파일(또는 디렉터리), 대상 팬
	left = " tmux-cue "
	right = (ENVIRON["CUE_TARGET"] != "") ? G_ARROW " " ENVIRON["CUE_TARGET"] " " : ""
	if (VIEW == "files") {
		mid = ENVIRON["CUE_CWD"]
		if (ENVIRON["HOME"] != "" && index(mid, ENVIRON["HOME"]) == 1)
			mid = "~" substr(mid, length(ENVIRON["HOME"]) + 1)
	} else {
		mid = ENVIRON["CUE_FILE"]
		sub(/.*\//, "", mid)
	}
	avail = COLS - 1 - length(left) - 1 - swidth(right)
	mid = trunc(san(mid), avail)
	mw = TW
	out = put(1, REV BOLD left R " " BOLD mid R pad(avail - mw) DIM right)

	# 머리 2: 지금 화면 이름
	if (VIEW == "files") {
		h2 = " " BOLD trunc("md 파일 선택", COLS - 2) R
		suffix = "  " NFILES "개"
		if (TW + swidth(suffix) < COLS - 1)
			h2 = h2 DIM suffix
	} else if (VIEW == "scenarios") {
		h2 = " " BOLD "시나리오 선택" R
		if (DOC != "")
			h2 = h2 DIM "  " trunc(san(DOC), COLS - 18)
	} else {
		name = (SEL < 0) ? "전체 실행" : SCN[SEL]
		ndone = 0
		for (k = 0; k < COUNT; k++)
			if (index(DONE, "," (FIRST + k) ",") > 0)
				ndone++
		suffix = "  " (COUNT > 0 ? CUR + 1 : 0) "/" COUNT " " G_DOT " 완료 " ndone
		h2 = " " C_CUR BOLD trunc(san(name), COLS - 2 - swidth(suffix)) R DIM suffix
	}
	out = out put(2, h2)

	for (i = 0; i < BH; i++)
		out = out put(3 + i, BODY[VTOP + i + 1])

	# 상태 줄: 메시지와 스크롤 표시
	ind = ""
	if (VTOP > 0)
		ind = ind G_UP
	if (VTOP + BH < NB)
		ind = ind G_DOWN
	if (ENVIRON["CUE_ERROR"] != "")
		msg = C_ERR " " trunc(san(ENVIRON["CUE_ERROR"]), COLS - 5) R
	else if (ENVIRON["CUE_STATUS"] != "")
		msg = C_OK " " trunc(san(ENVIRON["CUE_STATUS"]), COLS - 5) R
	else {
		msg = ""
		TW = 0
	}
	out = out put(ROWS - 1, msg pad(COLS - 2 - TW - (msg != "") - swidth(ind)) DIM ind)

	# 도움말 줄
	if (VIEW == "files")
		hint = K_ENTER " 열기  o 경로 입력  r 새로고침  esc 종료"
	else if (VIEW == "scenarios")
		hint = K_ENTER " 열기  " K_LEFT " 파일 목록  r 다시 읽기  esc 종료"
	else
		hint = K_ENTER " 실행  " K_SPACE " 입력만  " K_UPDOWN " 이동  " K_LEFT " 뒤로  c ^C  ^L 지우기  r 다시 읽기  esc 종료"
	out = out put(ROWS, DIM " " trunc(hint, COLS - 2))

	printf "%s", out

	meta = ENVIRON["CUE_META"]
	if (meta != "") {
		print VTOP > meta
		for (i = 1; i <= BH; i++) {
			o = OWN[VTOP + i]
			print ((o == "") ? "-" : o) > meta
		}
		close(meta)
	}
}

# 지금 항목(S0..S1)이 보이도록 VTOP 을 맞춥니다. 위아래 한 줄씩 여유를 둡니다.
function scroll(    top, maxtop) {
	top = ENVIRON["CUE_VTOP"] + 0
	if (S1 - S0 + 1 >= BH) {
		top = S0 - 1
	} else {
		if (S0 - 1 < top)
			top = S0 - 1
		if (S1 > top + BH)
			top = S1 - BH
		if (S1 < NB && S1 + 1 > top + BH && S1 + 1 - BH <= S0 - 1)
			top = S1 + 1 - BH
		if (S0 > 1 && S0 - 2 < top && S0 - 2 >= S1 - BH)
			top = S0 - 2
		maxtop = NB - BH
		if (maxtop < 0)
			maxtop = 0
		if (top > maxtop)
			top = maxtop
	}
	if (top < 0)
		top = 0
	VTOP = top
}

function item(i, l1, l2,    w) {
	w = COLS - 5
	if (i == CUR) {
		S0 = NB + 1
		add(" " C_MARK ">" R " " C_CUR BOLD trunc(san(l1), w) R, i)
	} else {
		add("   " trunc(san(l1), w), i)
	}
	if (l2 != "")
		add("     " DIM trunc(san(l2), w - 2) R, i)
	if (i == CUR)
		S1 = NB
}

function body_files(    i) {
	if (NFILES == 0) {
		add("   " DIM "이 디렉터리에 md 파일이 없습니다." R, "")
		add("   " DIM "o 키를 눌러 경로를 직접 입력하세요." R, "")
		return
	}
	for (i = 1; i <= NFILES; i++)
		item(i - 1, FL[i], FT[i])
}

function body_scen(    s, f, l1, l2, prev) {
	for (s = 0; s <= NSC; s++) {
		if (s < NSC) {
			f = SCF[s]
			l1 = (s + 1) ". " SCN[s]
			prev = (CN[f] > 0) ? "$ " CC[f, 1] : TT[f]
			l2 = ((SCL[s] == "") ? "text" : SCL[s]) " " G_DOT " " SCC[s] "단계 " G_DOT " " prev
		} else {
			l1 = "[ALL] 전체 실행"
			l2 = "모든 시나리오를 순서대로 " G_DOT " " NST "단계"
		}
		item(s, l1, l2)
	}
}

function body_steps(    bw, cw_, k, j, iscur, isdone, bc, tc, xc, lab, labs, lw, t, n, i, d, c, nl, pre, mk, s) {
	FIRST = ENVIRON["CUE_FIRST"] + 0
	COUNT = ENVIRON["CUE_COUNT"] + 0
	SEL = ENVIRON["CUE_SEL"] + 0
	DONE = ENVIRON["CUE_DONE"]
	bw = COLS - 3
	if (bw < 16)
		bw = 16
	cw_ = bw - 4
	for (k = 0; k < COUNT; k++) {
		j = FIRST + k
		iscur = (k == CUR)
		isdone = (index(DONE, "," j ",") > 0)
		bc = iscur ? C_CUR : C_BOX
		tc = (isdone && !iscur) ? DIM : BOLD
		xc = (isdone && !iscur) ? DIM : ""
		if (isdone) {
			lab = " " G_OK " " (k + 1) " "
			labs = C_OK lab bc
		} else {
			lab = " " (k + 1) " "
			labs = R bc BOLD lab R bc
		}
		lw = swidth(lab)
		if (iscur)
			S0 = NB + 1
		add("  " bc G_TL G_H labs rep(G_H, bw - 3 - lw) G_TR, k)

		# 상자 안 줄: LT(꾸민 글), LW(폭)
		nl = 0
		t = TT[j]
		if (t == "" && SEL < 0 && SCF[TSC[j]] == j)
			t = SCN[TSC[j]]
		if (t != "") {
			n = wrap(san(t), cw_)
			for (i = 1; i <= n; i++) {
				LT[++nl] = tc WL[i] R
				LW[nl] = WW[i]
			}
		}
		for (d = 1; d <= XN[j]; d++) {
			n = wrap(san(XD[j, d]), cw_)
			for (i = 1; i <= n; i++) {
				LT[++nl] = DIM WL[i] R
				LW[nl] = WW[i]
			}
		}
		if (TNOTE[j]) {
			s = "(메모 " G_DOT " 보낼 명령 없음)"
			LT[++nl] = DIM s R
			LW[nl] = swidth(s)
		} else {
			for (c = 1; c <= CN[j]; c++) {
				n = wrap(san(CC[j, c]), cw_ - 2)
				for (i = 1; i <= n; i++) {
					if (i > 1)
						pre = "  "
					else if (CP[j, c])
						pre = C_PROMPT "$" R " "
					else
						pre = DIM ">" R " "
					LT[++nl] = pre xc WL[i] R
					LW[nl] = WW[i] + 2
				}
			}
		}
		for (i = 1; i <= nl; i++) {
			mk = (iscur && i == 1) ? C_MARK ">" R " " : "  "
			add(mk bc G_V R " " LT[i] pad(cw_ - LW[i]) " " bc G_V, k)
		}
		add("  " bc G_BL rep(G_H, bw - 2) G_BR, k)
		if (iscur)
			S1 = NB
	}
}

# ─── dump ──────────────────────────────────────────────────────────────

function dump(    s, j, d, c) {
	printf "문서 제목: %s\n", (DOC == "") ? "(없음)" : DOC
	printf "시나리오 %d개, 단계 %d개\n", NSC, NST
	for (s = 0; s < NSC; s++) {
		printf "\n[%d] %s  (언어: %s, %d번째 줄, %d단계)\n", s + 1, SCN[s], (SCL[s] == "") ? "-" : SCL[s], SCLN[s], SCC[s]
		for (j = SCF[s]; j < SCF[s] + SCC[s]; j++) {
			printf "  %d. %s\n", j - SCF[s] + 1, (TT[j] == "") ? "(제목 없음)" : TT[j]
			for (d = 1; d <= XN[j]; d++)
				printf "       # %s\n", XD[j, d]
			if (TNOTE[j])
				printf "       (메모: 보낼 명령 없음)\n"
			for (c = 1; c <= CN[j]; c++)
				printf "       %s %s\n", CP[j, c] ? "$" : ">", CC[j, c]
		}
	}
}
