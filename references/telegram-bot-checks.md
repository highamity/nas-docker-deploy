# 텔레그램 봇 배포 검증 & 토큰 사고 대응

배포 후 "컨테이너는 떠 있는데 봇이 응답하지 않는다"를 빠르게 좁히는 절차. **토큰 값을 출력하지 않는 것**이 규칙이다.

## 1. 30초 진단

```sh
docker ps -a -f name=^<name>$ --format '{{.Names}} | {{.Status}}'
docker logs --since 30m <name> 2>&1 | sed 's/[0-9][0-9]*:[A-Za-z0-9_-][A-Za-z0-9_-]*/<TOKEN>/g' | tail -n 40
```

정상 기동 로그 예:

```
INFO notice_bot Polling started
INFO notice_bot Schedule reminder worker started
INFO telegram.ext.Application Application started
```

`Application started`가 없다면 인증/네트워크/초기화 단계에서 실패한 것이다.

## 2. 실행 중인 컨테이너의 봇 ID 확인 (핵심)

토큰의 `:` 앞 숫자가 **봇 ID**다. 값 자체는 비밀이 아니다.

```sh
docker exec <name> python -c "import os;print(os.environ['TELEGRAM_BOT_TOKEN'].split(':')[0])"
```

BotFather에서 토큰을 Revoke해도 **봇 ID는 유지**된다. ID가 바뀌었다면 `/newbot`으로 다른 봇을 만든 것이다.

> 실제 사고: Revoke 대신 새 봇을 만들어 그 토큰을 넣음 → 컨테이너는 정상 기동(`getMe` 성공)하지만 채팅방에는 기존 봇이 있어 **응답이 없음**. 봇 ID 비교로 즉시 판별.

## 3. API 상태 확인 (토큰 출력 없이)

```sh
docker exec <name> python -c "import os,urllib.request,json
t=os.environ['TELEGRAM_BOT_TOKEN']
def call(m):
    with urllib.request.urlopen('https://api.telegram.org/bot'+t+'/'+m,timeout=15) as r: return json.load(r)
try:
    d=call('getMe'); print('getMe:',d['ok'],d['result']['username'])
    w=call('getWebhookInfo')['result']; print('webhook:',repr(w.get('url')),'pending:',w.get('pending_update_count'))
except Exception as e:
    print('api error:',type(e).__name__,str(e)[:90].replace(t,'<TOKEN>'))
"
```

| 결과 | 의미 |
|---|---|
| `getMe ok`, `pending: 0` | 인증·수신 정상. 핸들러 로직 문제를 본다 |
| `pending`이 계속 증가 | polling이 안 돌거나, 다른 인스턴스가 업데이트를 가져감 |
| `webhook` URL이 있음 | polling과 충돌. 웹훅 삭제 필요 |
| `api error: HTTPError 401` | 토큰 무효/폐기됨 |

## 4. 토큰이 로그에 새는 문제

`httpx`는 INFO 레벨에서 요청 URL을 남기고, 텔레그램 API URL에는 토큰이 들어간다.

```
INFO httpx HTTP Request: POST https://api.telegram.org/bot<BOT_ID>:<TOKEN>/getMe "HTTP/1.1 200 OK"
```

해결:

```python
logging.getLogger("httpx").setLevel(logging.WARNING)
logging.getLogger("httpcore").setLevel(logging.WARNING)
```

- 이미 노출된 로그는 컨테이너를 재생성하면 사라진다(새 컨테이너는 로그를 새로 쌓음).
- 그래도 **토큰은 재발급**한다. 로그·스크린샷·채팅에 남았을 수 있다.

## 5. 토큰 교체 절차 (같은 봇 유지)

1. BotFather → `/mybots` → 해당 봇 → **API Token** → **Revoke current token**
2. NAS의 `.env`만 수정 (저장소 커밋 금지)
   ```sh
   # 파일 권한 확인
   chmod 600 .env
   # 봇 ID가 그대로인지 확인 (값 출력 없이)
   grep '^TELEGRAM_BOT_TOKEN=' .env | cut -d: -f1
   ```
3. **`FORCE=1`로 재배포** — 환경변수는 컨테이너 생성 시에만 읽히므로 재시작으로는 반영되지 않는다.
   ```sh
   FORCE=1 /bin/sh scripts/nas_deploy.sh
   ```
4. §3으로 `getMe`/봇 ID 재확인.

## 6. 그 밖의 "응답 없음" 원인

| 원인 | 확인 |
|---|---|
| 그룹 Privacy Mode ON | BotFather `/setprivacy` → Disable 후 봇 재초대 |
| 봇이 그룹에서 제거됨 | 채팅 멤버 목록 확인 |
| 같은 토큰으로 두 인스턴스 polling | 다른 서버/예전 컨테이너 확인 (`docker ps -a`) |
| 핸들러 예외 | 로그에서 `Traceback`, `ERROR` 검색 |
| `!` 명령 필터 | `filters.TEXT & ~filters.COMMAND` 등 필터가 메시지를 막는지 |

## 7. 배포 후 체크리스트

- [ ] 컨테이너 `Up`, 재시작 루프 없음
- [ ] 봇 ID가 채팅방의 봇과 일치
- [ ] `getMe` ok, `pending_update_count` 0
- [ ] 로그에 토큰 패턴 0건
- [ ] 데이터 볼륨 유지(`notices.db` 등 mtime/크기)
- [ ] 실제 명령 1회 응답 확인
