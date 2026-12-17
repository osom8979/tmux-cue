# tmux-cue

Markdown 문서의 코드 블록을 한 단계씩 다른 tmux 팬으로 보내는 발표·시연용 플러그인입니다.

왼쪽 팬에는 단계가 상자로 나열되고, Enter 를 누를 때마다 지금 단계(`>`)의 명령이 오른쪽 팬으로 넘어가 실행됩니다.
명령을 미리 Markdown 에 적어 두면 시연 중에 타이핑하거나 복사해 붙일 일이 없습니다.

```
 tmux-cue  demo.md                     → %0 │ $ echo "안녕하세요, tmux-cue 데모입니다 👋"
 쉘 기초  2/3 · 완료 1                       │ 안녕하세요, tmux-cue 데모입니다 👋
  ╭─ ✓ 1 ──────────────────────────────╮     │ $
  │ 인사하기                           │     │
  │ $ echo "안녕하세요, tmux-cue 데모… │     │
  ╰────────────────────────────────────╯     │
  ╭─ 2 ────────────────────────────────╮     │
> │ 지금 시각과 호스트 이름            │     │
  │ $ date                             │     │
  │ $ hostname                         │     │
  ╰────────────────────────────────────╯     │
 1단계를 보냈습니다                          │
 ⏎ 실행  ␣ 입력만  ↑↓ 이동  ← 뒤로  …        │
```

- 설치 외에 따로 필요한 것이 없습니다. POSIX `sh` 와 `awk`, `stty`, `dd`, `sed` 만 씁니다.
  dash, bash, busybox ash 에서 테스트했고, awk 는 mawk, gawk, busybox awk 에서 결과가 같습니다.
- 한글·한자·이모지의 화면 폭(2칸)을 직접 계산하므로 상자 테두리가 어긋나지 않습니다.
- 끝이 `;` 인 명령이나 `find … -exec … \;` 도 그대로 보냅니다. tmux 는 `;` 로 끝나는 인자를 명령 구분자로 읽는데, 이 경우를 따로 처리합니다.

## 설치

### TPM

`~/.tmux.conf` 에 추가하고 `prefix + I` 를 누릅니다.

```tmux
set -g @plugin 'osom8979/tmux-cue'
```

### 직접 설치

```sh
git clone https://github.com/osom8979/tmux-cue ~/.tmux/plugins/tmux-cue
```

```tmux
run-shell ~/.tmux/plugins/tmux-cue/tmux-cue.tmux
```

## 사용법

1. 시연할 디렉터리의 팬에서 `prefix + T` 를 누릅니다.
2. 왼쪽에 컨트롤러 팬이 열리고 지금 디렉터리(한 단계 아래까지)의 `.md` 파일 목록이 나옵니다.
   목록 맨 끝의 `[예제]` 를 고르면 [examples/demo.md](examples/demo.md) 로 바로 해 볼 수 있습니다.
3. 파일을 고르면 시나리오(코드 블록) 목록이 나옵니다. 블록이 하나뿐이면 바로 단계 화면으로 갑니다.
4. 단계 화면에서 Enter 를 누를 때마다 명령이 오른쪽 팬으로 가고, 커서가 다음 단계로 내려갑니다.

| 키 | 동작 |
|---|---|
| `↑` `↓` / `k` `j` | 위아래로 이동 (`PgUp` `PgDn`, `g` `G` 도 됩니다) |
| `Enter` | 지금 단계를 보내 실행하고 다음 단계로 |
| `Space` | 입력만 하고 Enter 는 누르지 않음. 설명한 뒤 `Enter` 로 실행 |
| `c` | 오른쪽 팬에 `Ctrl-C` (오래 걸리는 명령 중단) |
| `Ctrl-L` | 오른쪽 팬 화면 지우기 |
| `r` | Markdown 파일 다시 읽기 (시연 직전 수정했을 때) |
| `←` / `h` / `Backspace` | 시나리오 목록이나 파일 목록으로 돌아가기 |
| `o` / `/` | (파일 목록에서) 경로 직접 입력 |
| `Esc` / `q` | 종료. 컨트롤러 팬이 닫힙니다 |
| 마우스 | 상자를 클릭하면 선택, 선택된 상자를 다시 클릭하면 실행. 휠로 이동 |

시나리오 목록의 `[ALL] 전체 실행` 은 문서의 모든 블록을 순서대로 한 목록으로 이어 붙입니다.

## Markdown 형식

평범한 Markdown 을 그대로 씁니다. 이미 있는 README 를 열어도 됩니다.

````markdown
## 파일 다루기                  ← 이 제목이 시나리오 이름이 됩니다

```bash
# 파일 세 개 만들기            ← 명령 앞의 주석이 단계 제목
for name in alpha beta gamma; do
  echo "hello $name" > "$name.txt"
done
                                ← 빈 줄이나 다음 주석에서 단계가 나뉩니다
# 목록 보기
# 둘째 줄부터의 주석은 설명으로 표시됩니다
ls -l
```
````

- **시나리오**: 펜스 코드 블록(```` ``` ```` 또는 `~~~`) 하나가 시나리오 하나입니다.
  이름은 정보 문자열의 `title="…"`, 바로 위 제목, 바로 위 문단 줄 순서로 정합니다.
- **단계**: 블록 안에서 빈 줄과 주석 줄이 단계를 나눕니다. 한 단계의 여러 줄은 한 줄씩 차례로 보냅니다.
- **묶음 유지**: 줄 끝 `\`, heredoc(`<<EOF`), `for`/`while`/`if`/`case`/`{ }` 는 중간에 빈 줄이나 주석이 있어도 한 단계로 유지합니다.
- **메모 단계**: 명령 없이 주석만 있는 단계입니다. Enter 를 누르면 아무것도 보내지 않고 다음으로 넘어갑니다.
- **console 블록**: ```` ```console ```` 블록이나 `$ ` 프롬프트가 붙은 블록은 `$ ` 로 시작하는 줄만 명령으로 보내고 나머지는 출력으로 봅니다.
- **제외**: 정보 문자열에 `skip` 을 넣으면 그 블록은 목록에 나오지 않습니다. (```` ```yaml skip ````)
- **정보 문자열 예**: ```` ```bash title="설치" ````, ```` ```{.bash title="설치"} ````, ```` ~~~sh title='설치' ````

## 옵션

`~/.tmux.conf` 에서 설정합니다.

| 옵션 | 기본값 | 설명 |
|---|---|---|
| `@cue-key` | `T` | `prefix` 다음에 누를 키. `none` 이면 묶지 않음 |
| `@cue-file` | (없음) | 지정하면 파일 목록을 건너뛰고 이 파일을 엽니다. 상대 경로는 현재 팬 디렉터리 기준 |
| `@cue-width` | `40%` | 컨트롤러 팬 너비 (`50`, `35%` 등) |
| `@cue-position` | `left` | 컨트롤러 팬 위치: `left` / `right` |
| `@cue-shell` | `/bin/sh` | 컨트롤러를 실행할 셸 |
| `@cue-typing-delay` | `0` | 타이핑 효과. 글자 사이 지연(초), 예: `0.03` |
| `@cue-langs` | (전부) | 이 언어의 블록만 씁니다. 예: `bash,sh,console`. 언어 표시 없는 블록은 `-` |
| `@cue-split` | `block` | `line` 이면 명령 한 줄이 한 단계 (묶음은 유지) |
| `@cue-mouse` | `on` | `off` 면 마우스를 쓰지 않음 |

```tmux
set -g @cue-key 'C-d'
set -g @cue-width '35%'
set -g @cue-typing-delay '0.02'
```

색을 끄려면 환경 변수 `NO_COLOR=1` 을 설정합니다.

## 명령줄에서 쓰기

`bin/tmux-cue` 를 PATH 에 두면 키 바인딩 없이도 씁니다.

```sh
ln -s ~/.tmux/plugins/tmux-cue/bin/tmux-cue ~/.local/bin/tmux-cue

tmux-cue demo.md                 # tmux 안: 지금 팬 왼쪽에 컨트롤러를 엽니다
tmux-cue demo.md                 # tmux 밖: 새 세션을 만들어 같은 배치로 엽니다
tmux-cue -s 2 demo.md            # 2번 시나리오를 바로 엽니다 (all 이면 전체)
tmux-cue --here -t %3 demo.md    # 지금 터미널에서 실행하고 %3 팬으로 보냅니다
tmux-cue --dump demo.md          # 화면 없이 해석 결과만 출력합니다
tmux-cue --active demo.md        # 활성 팬 옆에 엽니다 (run-shell, 메뉴용)
tmux-cue --stop                  # 지금 세션의 컨트롤러 팬을 모두 닫습니다
tmux-cue --help
```

컨트롤러 팬에 포커스가 있을 때 다시 열려고 하면 열지 않습니다. 컨트롤러가 자기 자신에게 명령을 보내게 되기 때문입니다.

### 메뉴에서 쓰기 (tmux-fzf 등)

`run-shell` 이나 메뉴에서는 `TMUX_PANE` 이 없으므로 `--active` 를 씁니다. 그러면 활성 팬 옆에 컨트롤러가 열립니다.
[tmux-fzf](https://github.com/sainnhe/tmux-fzf) 의 `TMUX_FZF_MENU` 는 명령을 `xargs` 로 넘기기 때문에 명령에 따옴표나 `#{…}` 를 쓰면 안 됩니다.
그래서 아래처럼 인자 없이 쓸 수 있게 해 두었습니다.

```tmux
set-environment -g TMUX_FZF_MENU \
'Cue Start (prefix+T)\n~/.tmux/plugins/tmux-cue/bin/tmux-cue --active\n'\
'Cue Example\n~/.tmux/plugins/tmux-cue/bin/tmux-cue --active ~/.tmux/plugins/tmux-cue/examples/demo.md\n'\
'Cue Stop\n~/.tmux/plugins/tmux-cue/bin/tmux-cue --stop\n'
```

tmux-fzf 는 메뉴 이름을 `sed` 패턴으로 찾아서, 이름이 다른 이름의 일부이면 두 명령이 함께 실행됩니다. 이름이 서로 겹치지 않게 지으세요.

## 요구 사항

- tmux. 3.4 에서 테스트했습니다. 3.0, 3.1 이전 버전에서 달라지는 `split-window` 인자도 처리하도록 작성했지만 그 버전에서 실제로 돌려 보지는 않았습니다.
- POSIX `sh`, `awk`, `stty`, `dd`, `sed`
- 타이핑 효과(`@cue-typing-delay`)는 소수 초를 받는 `sleep` 이 필요합니다. GNU, BSD, busybox 의 `sleep` 은 모두 됩니다.

## 개발

```sh
sh tests/run.sh
```

테스트는 지금 쓰고 있는 tmux 서버와 따로 tmux 서버(`-L`)를 띄워서 돌리고, 끝나면 그 서버를 닫습니다.

- shellcheck: 선택 규칙까지 켜고 경고 0건. 설정은 [.shellcheckrc](.shellcheckrc)
- 해석 결과: 설치된 셸(sh, dash, bash, busybox ash)과 awk(mawk, gawk, busybox awk)의 모든 조합에서 같은지 비교
- 실제 동작: 키 바인딩 경로로 컨트롤러를 열고 키·마우스 입력을 보내 오른쪽 팬의 결과를 확인

## 구조

```
tmux-cue.tmux       TPM 진입점. prefix + @cue-key 를 묶습니다
bin/tmux-cue        실행기. 팬을 나누고 컨트롤러를 띄웁니다
scripts/cue.sh      컨트롤러. 키 입력, 상태, tmux send-keys
scripts/parse.awk   Markdown → 단계 데이터
scripts/view.awk    화면 그리기, 글자 폭 계산
examples/demo.md    예제 시나리오
tests/              테스트
```

## 라이선스

MIT
