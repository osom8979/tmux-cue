# tmux-cue 예제 데모

`prefix + T` 로 이 파일을 열면 왼쪽 팬에 단계 목록이 나오고,
Enter 를 누를 때마다 오른쪽 팬으로 명령이 하나씩 넘어갑니다.

코드 블록 하나가 시나리오 하나입니다. 블록 안에서는 **주석이 단계 제목**이 되고,
빈 줄이나 다음 주석이 나오면 단계가 나뉩니다.

## 쉘 기초

```bash
# 인사하기
echo "안녕하세요, tmux-cue 데모입니다 👋"

# 지금 시각과 호스트 이름
# 한 단계에 명령 여러 줄을 넣을 수도 있습니다.
date
hostname

# 임시 작업 디렉터리로 이동
cd "$(mktemp -d)" && pwd
```

## 파일 다루기

```bash title="파일 만들고 살펴보기"
# 파일 세 개 만들기
for name in alpha beta gamma; do
  echo "hello $name" > "$name.txt"
done

# 목록 보기
ls -l

# heredoc 으로 설정 파일 쓰기
cat > config.ini <<'EOF'
[demo]
name = tmux-cue

mode = step-by-step
EOF

# 내용 확인
cat config.ini
```

## 오래 걸리는 명령

```bash
# 카운트다운 (도중에 c 를 누르면 Ctrl-C 를 보냅니다)
for i in 5 4 3 2 1; do echo "$i..."; sleep 1; done; echo "발사! 🚀"

# 여기까지입니다. 이 단계처럼 명령 없이 주석만 있으면 '메모' 단계가 됩니다.
```

## README 스타일

README 에 흔한 console 블록은 `$ ` 로 시작하는 줄만 명령으로 보냅니다.

```console
$ uname -s
Linux
$ echo "$SHELL"
/bin/bash
```

## 시연에서 뺄 블록

```yaml skip
# 정보 문자열에 skip 이 있는 블록은 목록에 나오지 않습니다.
hidden: true
```
