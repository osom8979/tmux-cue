# 경계 사례

## 세미콜론으로 끝나는 명령

```sh
# 끝이 세미콜론
echo "semi";
# find -exec \;
find . -maxdepth 1 -name 'edge.md' -exec echo found {} \;
```

1. 목록 안에 들여쓴 블록:

   ```bash
   # 들여쓴 블록
   echo indented
   ```

~~~sh title='물결 펜스'
echo tilde
~~~

````markdown
```bash
echo nested-should-not-run
```
````

```{.bash title="판독 pandoc 스타일"}
echo pandoc
```

```bash
$ echo prompt-in-bash
prompt-in-bash
```

```
echo no-lang
```

```bash
#!/bin/bash
# 줄 이음
echo one \
  two
```
## CRLF

```sh
# 윈도우 줄끝
echo crlf
```
