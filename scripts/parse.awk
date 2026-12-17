# parse.awk: Markdown 문서를 tmux-cue 데이터 파일로 바꿉니다.
#
# POSIX awk 로 작성했고 LC_ALL=C(바이트 단위)로 실행합니다.
#
# 규칙
#   - 펜스 코드 블록(``` 또는 ~~~) 하나가 시나리오 하나입니다.
#   - 시나리오 이름: 정보 문자열의 title="..." > 바로 위 제목(#) > 바로 위 문단 줄.
#   - 블록 안에서는 빈 줄과 주석 줄이 단계를 나눕니다. 명령 앞의 주석이 단계 제목이 되고,
#     이어지는 주석 줄은 설명이 됩니다.
#   - 줄 끝 백슬래시, heredoc, for/if/case/{ } 같은 묶음은 한 단계로 유지합니다.
#   - console 블록(또는 "$ " 프롬프트가 있는 블록)은 "$ " 줄만 명령으로 쓰고 나머지는 출력으로 봅니다.
#   - 정보 문자열에 skip 이 있으면 그 블록은 건너뜁니다.
#
# 출력 (탭 구분, 한 줄에 레코드 하나)
#   D  문서제목
#   S  시나리오번호  첫단계번호  단계수  언어  시작줄  이름
#   T  단계번호  시나리오번호  메모여부(1=명령 없음)  제목
#   X  단계번호  설명
#   C  단계번호  새명령여부(1=새 명령, 0=이어지는 줄)  명령
#
# 환경 변수
#   CUE_LANGS  쓸 언어 목록(쉼표나 공백으로 구분, '-' 는 언어 표시가 없는 블록). 비면 전부.
#   CUE_SPLIT  block(기본: 빈 줄·주석 기준) | line(명령 한 줄씩)

BEGIN {
	nsc = 0
	nst = 0
	infence = 0
	splitmode = ENVIRON["CUE_SPLIT"]
	filter = 0
	n = split(ENVIRON["CUE_LANGS"], a, /[ ,]+/)
	for (i = 1; i <= n; i++)
		if (a[i] != "") {
			want[tolower(a[i])] = 1
			filter = 1
		}
}

{ sub(/\r$/, "") }

infence {
	if (is_close($0)) {
		finish_block()
		infence = 0
		para = ""
		next
	}
	bl[++nbl] = dedent($0, findent)
	next
}

open_fence($0) { next }

is_heading($0) { next }

{ note_para($0) }

END {
	if (infence)
		finish_block()
	print "D\t" doc
}

function trim(s) {
	sub(/^[ \t]+/, "", s)
	sub(/[ \t]+$/, "", s)
	return s
}

# 제목·이름에서 마크다운 장식을 걷어 냅니다.
function clean(s,    t, p) {
	gsub(/`/, "", s)
	gsub(/\*\*/, "", s)
	gsub(/!\[/, "[", s)
	while (match(s, /\[[^]]*\]\([^)]*\)/)) {
		t = substr(s, RSTART + 1)
		p = index(t, "]")
		t = substr(t, 1, p - 1)
		s = substr(s, 1, RSTART - 1) t substr(s, RSTART + RLENGTH)
	}
	gsub(/\t/, " ", s)
	return trim(s)
}

function dedent(s, n,    k) {
	k = 0
	while (k < n && (substr(s, 1, 1) == " " || substr(s, 1, 1) == "\t")) {
		s = substr(s, 2)
		k++
	}
	return s
}

function open_fence(s,    ind, ch, n, rest) {
	ind = 0
	while (substr(s, ind + 1, 1) == " " || substr(s, ind + 1, 1) == "\t")
		ind++
	ch = substr(s, ind + 1, 1)
	if (ch != "`" && ch != "~")
		return 0
	n = 0
	while (substr(s, ind + 1 + n, 1) == ch)
		n++
	if (n < 3)
		return 0
	rest = substr(s, ind + 1 + n)
	if (ch == "`" && index(rest, "`") > 0)
		return 0
	infence = 1
	fch = ch
	flen = n
	findent = ind
	finfo = rest
	fline = NR
	nbl = 0
	return 1
}

function is_close(s,    i, n) {
	i = 0
	while (substr(s, i + 1, 1) == " " || substr(s, i + 1, 1) == "\t")
		i++
	n = 0
	while (substr(s, i + 1 + n, 1) == fch)
		n++
	if (n < flen)
		return 0
	return substr(s, i + 1 + n) ~ /^[ \t]*$/
}

function is_heading(s,    lvl, t) {
	if (s !~ /^ ? ? ?#/)
		return 0
	sub(/^ */, "", s)
	lvl = 0
	while (substr(s, lvl + 1, 1) == "#")
		lvl++
	if (lvl > 6)
		return 0
	t = substr(s, lvl + 1)
	if (t != "" && t !~ /^[ \t]/)
		return 0
	sub(/[ \t]+#+[ \t]*$/, "", t)
	t = clean(t)
	heading = t
	hcount = 0
	para = ""
	if (lvl == 1 && doc == "")
		doc = t
	return 1
}

function note_para(s) {
	s = trim(s)
	if (s == "" || s ~ /^<!--/ || s ~ /^\|/ || s ~ /^[-*_= ]+$/)
		return
	sub(/^([-*+>]|[0-9]+[.)])[ \t]+/, "", s)
	s = clean(s)
	sub(/:$/, "", s)
	if (s != "")
		para = s
}

function comment(l) {
	sub(/^[ \t]*#+[ \t]?/, "", l)
	gsub(/\t/, " ", l)
	l = trim(l)
	if (l == "")
		return
	if (st_t == "")
		st_t = l
	else
		dsc[++st_nd] = l
}

function addcmd(l, p) {
	cmd[++st_nc] = l
	cmdp[st_nc] = p
}

# 줄에 heredoc 시작(<<WORD, <<-WORD, <<'WORD')이 있으면 끝 표지를 기억합니다.
function scan_heredoc(l,    p, rest) {
	p = index(l, "<<")
	while (p > 0) {
		rest = substr(l, p + 2)
		if (substr(rest, 1, 1) == "<") {
			l = substr(rest, 2)
			p = index(l, "<<")
			continue
		}
		hdtab = 0
		if (substr(rest, 1, 1) == "-") {
			hdtab = 1
			rest = substr(rest, 2)
		}
		sub(/^[ \t]*/, "", rest)
		sub(/^["'\\]/, "", rest)
		if (match(rest, /^[A-Za-z_][A-Za-z0-9_]*/)) {
			hd = substr(rest, 1, RLENGTH)
			return
		}
		l = rest
		p = index(l, "<<")
	}
}

function flush(sc,    k) {
	if (st_nc > 0 || st_t != "") {
		print "T\t" nst "\t" sc "\t" (st_nc > 0 ? 0 : 1) "\t" st_t
		for (k = 1; k <= st_nd; k++)
			print "X\t" nst "\t" dsc[k]
		for (k = 1; k <= st_nc; k++)
			print "C\t" nst "\t" cmdp[k] "\t" cmd[k]
		nst++
	}
	st_t = ""
	st_nd = 0
	st_nc = 0
	cont = 0
	hd = ""
	depth = 0
}

function finish_block(    info, title, flags, w, n, i, f, lang, name, console, each, l, t, s, p, first, sc) {
	info = trim(finfo)
	title = ""
	if (match(info, /title="[^"]*"/)) {
		title = substr(info, RSTART + 7, RLENGTH - 8)
		info = substr(info, 1, RSTART - 1) " " substr(info, RSTART + RLENGTH)
	} else if (match(info, /title='[^']*'/)) {
		title = substr(info, RSTART + 7, RLENGTH - 8)
		info = substr(info, 1, RSTART - 1) " " substr(info, RSTART + RLENGTH)
	} else if (match(info, /title=[^ \t}]+/)) {
		title = substr(info, RSTART + 6, RLENGTH - 6)
		info = substr(info, 1, RSTART - 1) " " substr(info, RSTART + RLENGTH)
	}
	flags = info
	gsub(/[{},]/, " ", flags)
	flags = trim(flags)
	n = (flags == "") ? 0 : split(flags, w, /[ \t]+/)
	lang = ""
	if (n > 0 && w[1] !~ /=/) {
		lang = tolower(w[1])
		sub(/^\./, "", lang)
	}
	for (i = 1; i <= n; i++) {
		f = tolower(w[i])
		if (f == "skip" || f == "no-cue" || f == "nocue" || f == "cue=off" || f == "cue=skip")
			return
	}
	if (filter && !(((lang == "") ? "-" : lang) in want))
		return

	# 이름: title 속성 > (제목 아래 첫 블록이면) 제목 > 바로 위 문단 > 번호 붙인 제목
	name = clean(title)
	if (name == "" && hcount == 0)
		name = heading
	if (name == "")
		name = para
	if (name == "" && heading != "")
		name = heading " (" (hcount + 1) ")"
	if (name == "")
		name = "코드 블록 " (nsc + 1)

	console = (lang == "console" || lang == "shell-session" || lang == "shellsession" || lang == "sh-session" || lang == "terminal")
	if (!console)
		for (i = 1; i <= nbl; i++)
			if (bl[i] ~ /^[ \t]*\$[ \t]/) {
				console = 1
				break
			}
	each = console || splitmode == "line"

	sc = nsc
	first = nst
	st_t = ""
	st_nd = 0
	st_nc = 0
	cont = 0
	hd = ""
	hdtab = 0
	depth = 0
	for (i = 1; i <= nbl; i++) {
		l = bl[i]
		# heredoc 본문: 끝 표지가 나올 때까지 그대로 보냅니다.
		if (hd != "") {
			addcmd(l, 0)
			s = l
			if (hdtab)
				sub(/^\t+/, "", s)
			if (s == hd) {
				hd = ""
				if (each && !cont && depth == 0)
					flush(sc)
			}
			continue
		}
		# 앞 줄이 백슬래시로 끝났으면 이어지는 줄입니다.
		if (cont) {
			if (console)
				sub(/^> ?/, "", l)
			addcmd(l, 0)
			cont = (l ~ /\\$/)
			scan_heredoc(l)
			if (each && !cont && hd == "" && depth == 0)
				flush(sc)
			continue
		}
		if (i == 1 && l ~ /^#!/)
			continue
		if (l ~ /^[ \t]*$/) {
			if (st_nc > 0 && depth == 0)
				flush(sc)
			continue
		}
		if (console) {
			if (l ~ /^[ \t]*[$%][ \t]/) {
				if (st_nc > 0 && depth == 0)
					flush(sc)
				sub(/^[ \t]*[$%][ \t]/, "", l)
			} else if (depth > 0 && l ~ /^[ \t]*>[ \t]/) {
				sub(/^[ \t]*>[ \t]/, "", l)
			} else if (l ~ /^[ \t]*#/) {
				if (st_nc > 0)
					flush(sc)
				comment(l)
				continue
			} else {
				continue
			}
		} else if (l ~ /^[ \t]*#/) {
			# 명령 묶음 안쪽이나 들여쓴 주석은 보내지도, 나누지도 않습니다.
			if (st_nc > 0 && (depth > 0 || l !~ /^#/))
				continue
			if (st_nc > 0)
				flush(sc)
			comment(l)
			continue
		}

		t = trim(l)
		p = (depth == 0)
		if (depth > 0 && t ~ /^(done|fi|esac)([^A-Za-z0-9_]|$)|^[})]/) {
			depth--
			p = 0
		}
		addcmd(l, p)
		if (t ~ /^(for|while|until|select|if|case)([ \t]|$)/ && t !~ /[;&|][ \t]*(done|fi|esac)([^A-Za-z0-9_]|$)/)
			depth++
		else if (t ~ /[{(][ \t]*$/)
			depth++
		cont = (l ~ /\\$/)
		scan_heredoc(l)
		if (each && !cont && hd == "" && depth == 0)
			flush(sc)
	}
	flush(sc)
	if (nst == first)
		return
	print "S\t" sc "\t" first "\t" (nst - first) "\t" lang "\t" fline "\t" name
	nsc++
	hcount++
}
