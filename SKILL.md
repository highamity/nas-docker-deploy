---
name: NAS Docker Deploy
description: QNAP NAS(Docker)에서 돌아가는 봇·앱을 git push 후 자동 또는 요청 시 배포하도록 구성하거나, 배포가 반영되지 않을 때 점검할 때 사용한다. SSH 키 준비, 변경 감지 배포 스크립트, 작업 스케줄러 등록, 토큰 노출 없는 검증, 자주 겪는 함정을 담았다. Use when deploying a Dockerized bot/app to a QNAP NAS, setting up push-to-deploy, or debugging a deploy that did not take effect.
---

# NAS(QNAP) Docker 배포 자동화

로컬에서 `git push` → NAS에서 **변경이 있을 때만** 재빌드/재생성하는 구조를 만든다.
요청 시 배포와 정기 자동 배포가 **같은 스크립트 하나**를 호출하게 한다.

```
[로컬] commit & push
   │
   ├─ (요청 시)  ssh nas "sh <repo>/scripts/nas_deploy.sh"
   └─ (자동)     QNAP 작업 스케줄러 10~30분마다 같은 스크립트
                        │
              git ls-remote 로 해시 비교
                        ├─ 같음 → 즉시 종료 (부하 없음)
                        └─ 다름 → ff-only pull → docker build → 컨테이너 교체 → 로그
```

## 1. 철칙

1. **멱등하게.** 변경이 없으면 네트워크 조회 1회로 끝나야 한다. 매번 재빌드하면 약한 NAS CPU와 디스크 절전에 부담이 된다.
2. **이미지에 코드가 들어가면 재시작은 무효.** 반드시 재빌드 후 컨테이너를 **재생성**한다.
3. **데이터는 볼륨, 설정은 `.env`.** 볼륨 경로는 기존 컨테이너와 **정확히 같아야** DB가 유지된다.
4. **비밀값은 절대 출력하지 않는다.** 토큰은 `.env`(권한 600)에만, 검증은 길이/봇 ID/성공 여부만 출력.
5. **컨테이너를 지우기 전에 검증한다.** `.env` 존재와 이미지 빌드 성공을 먼저 확인하고, 실패하면 기존 컨테이너를 건드리지 않는다.
6. **`.sh`는 LF 고정.** `.gitattributes`에 `*.sh text eol=lf`가 없으면 NAS에서 `syntax error`가 난다.
7. **배포는 서비스 재시작이다.** 스케줄러 주기와 무관하게, 사용자에게 짧은 중단이 있음을 알린다.

## 2. 새 프로젝트에 적용하는 순서

| 단계 | 할 일 | 확인 |
|---|---|---|
| 1 | `Dockerfile` 확인 | 코드를 `COPY`하는가, `ENV` 기본값, 데이터 경로 |
| 2 | `.dockerignore` 추가 | `.env`, `*.db`, `.git`, 테스트가 이미지에 안 들어감 |
| 3 | `.gitattributes` 추가 | `*.sh text eol=lf` |
| 4 | NAS에 `.env` 생성 | 권한 `600`, 저장소에는 커밋 금지 |
| 5 | `scripts/nas_deploy.sh` 배치 | 변수(이미지/컨테이너/볼륨/이미지 경로) 채우기 |
| 6 | SSH 키 등록 | `ssh -o BatchMode=yes nas true` 성공 |
| 7 | 수동 1회 배포 | 로그에 `배포 완료` |
| 8 | 검증 | 컨테이너 `Up`, 코드 반영, 로그 오류 없음, 데이터 유지 |
| 9 | 작업 스케줄러 등록(선택) | 30분 간격, 변경 없으면 무출력 |
| 10 | 문서화 | README/AGENTS에 배포 절차와 `FORCE=1` 규칙 |

템플릿: `templates/nas_deploy.sh`, `templates/.gitattributes`, `templates/.dockerignore`, `templates/remote-run.ps1`.

## 3. 배포 스크립트 설계 포인트

| 요소 | 이유 |
|---|---|
| `git ls-remote origin <branch>` 선조회 | 오브젝트를 받지 않고 해시만 비교 → 5분 폴링도 부담 없음 |
| `git merge --ff-only` | NAS에 로컬 수정이 있으면 조용히 덮어쓰지 않고 실패 |
| `IMAGE_PATHS` 목록 | 문서만 바뀐 커밋에서 재빌드/재시작을 생략 |
| `FORCE=1` | 같은 커밋으로 강제 재배포(토큰 교체 등) |
| `flock` | cron과 수동 실행이 겹치지 않게 |
| docker 경로 탐색 | QNAP은 비대화형 SSH에서 `docker`가 PATH에 없음 |
| `DOCKER_CONFIG` 지정 | QNAP에서 기본 설정 경로가 읽기 불가해 경고가 쏟아짐 |
| `.env` 사전 검증 | 컨테이너를 지운 뒤 시작 실패하는 상황 방지 |
| health check | `docker ps -q -f name=^<name>$` 로 실제 기동 확인 |
| `deploy.log` | 스케줄 배포는 아무도 안 보므로 기록이 유일한 단서 |

## 4. NAS 접속 준비 (1회)

```powershell
# 1) 키 생성 (암호 없이 쓰려면 -N "", 공유 PC라면 암호 추가 권장)
cmd /c 'ssh-keygen -t ed25519 -f "%USERPROFILE%\.ssh\id_ed25519" -N "" -C "deploy"'

# 2) 공개키를 NAS 계정에 등록 (비밀번호 1회 입력)
Get-Content "$env:USERPROFILE\.ssh\id_ed25519.pub" | ssh <계정>@nas "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"

# 3) 별칭 등록: ~/.ssh/config
# Host nas
#     HostName nas
#     User <계정>
#     IdentityFile ~/.ssh/id_ed25519
#     IdentitiesOnly yes

# 4) 확인
ssh -o BatchMode=yes nas "hostname; command -v git"
```

QNAP은 계정이 **administrators** 그룹이어야 `docker`를 쓸 수 있다. 홈 디렉터리가 비활성인 계정은 `~/.ssh`가 없어 실패하므로 `/share/homes/<계정>/.ssh/authorized_keys`를 쓴다.

## 5. NAS에서 docker 실행하기

```sh
export PATH=/share/*/.qpkg/container-station/bin:$PATH   # 실제 경로는 ls /share/*/.qpkg
export DOCKER_CONFIG=/tmp/docker-config-$USER            # 경고 억제
docker --version
docker compose version                                   # QNAP 기본 제공 안 됨(대개)
```

- Container Station 기본 환경에는 **docker compose 플러그인이 없다.** `docker-compose.yml` 대신 `docker build` + `docker run`을 쓴다.
- `docker ps --format '...'` 같은 인자가 PowerShell 인용과 섞이면 깨진다. 복잡한 명령은 **스크립트 파일을 stdin으로 파이프**해서 실행한다(§8).

## 6. 검증 (비밀값 노출 없이)

```sh
# 컨테이너 상태
docker ps -f name=^<name>$ --format '{{.Names}} | {{.Status}}'

# 토큰은 값이 아니라 길이/식별자만
docker exec <name> env | awk -F= '/^TOKEN=/{print $1, length($2) " chars"}'

# 로그에 토큰이 남았는지 개수만
docker logs <name> 2>&1 | grep -c 'bot[0-9]' || true

# 최근 로그는 마스킹해서 확인
docker logs --tail 30 <name> 2>&1 | sed 's/[0-9][0-9]*:[A-Za-z0-9_-][A-Za-z0-9_-]*/<TOKEN>/g'
```

텔레그램 봇이면 추가로: 실행 중인 컨테이너의 **봇 ID**가 채팅방에 있는 봇과 같은지, `getMe`가 `ok`, `getWebhookInfo`의 `pending_update_count`가 0인지 확인한다. 자세한 절차는 `references/telegram-bot-checks.md`.

## 7. 자주 겪는 함정

| 증상 | 원인 | 해결 |
|---|---|---|
| `docker: command not found` (SSH) | 비대화형 PATH에 Container Station bin 없음 | 스크립트에서 `/share/*/.qpkg/container-station/bin` 탐색 |
| `docker: 'compose' is not a docker command` | QNAP에 compose 플러그인 없음 | docker CLI로 build/run |
| 코드를 고쳤는데 동작이 그대로 | 이미지에 코드를 COPY, 재시작만 함 | 재빌드 + 컨테이너 재생성 |
| `.env`를 바꿨는데 반영 안 됨 | 환경변수는 컨테이너 생성 시에만 읽힘 | `FORCE=1`로 재생성 |
| 봇이 응답 없음, `getMe`는 성공 | 토큰이 **다른 봇**의 것 (BotFather `/newbot` 실수) | 봇 ID 비교 후 올바른 봇 토큰으로 교체 |
| 로그에 봇 토큰이 그대로 | `httpx`가 INFO에서 요청 URL을 남김 | `httpx`/`httpcore` 로거를 WARNING으로 |
| `sh: syntax error near unexpected token` | CRLF 셸 스크립트 | `.gitattributes` `*.sh text eol=lf` |
| `Container name already in use` | 기존 `docker run` 컨테이너와 이름 충돌 | `docker rm -f <name>` 후 재생성(볼륨 유지) |
| DB가 비어 보임 | 볼륨 경로가 기존과 다름 | 기존 컨테이너의 `Mounts.Source`와 동일하게 |
| PowerShell에서 ssh 명령이 깨짐 | 인용/`$` 이스케이프 | 로컬 `.sh` 작성 후 `cmd /c "type x.sh \| ssh nas sh -s"` |
| 스케줄 작업이 재부팅 후 사라짐 | `/etc/config/crontab`은 재생성됨 | QNAP **작업 스케줄러(GUI)** 사용 |

## 8. 원격 명령을 안전하게 실행하는 패턴

PowerShell 인용 문제를 피하려면 로컬에 스크립트를 쓰고 stdin으로 넘긴다.

```powershell
cmd /c "type C:\path\job.sh | ssh nas sh -s"
```

`sftp`/`scp` 없이도 되고, 원격 셸이 `ash`여도 안전하다. 템플릿 `templates/remote-run.ps1` 참고.

## 9. 스케줄 등록 (QNAP)

제어판 → 시스템 → **작업 스케줄러** → 작업 생성 → 예약된 작업 → **사용자 정의 스크립트**.

```sh
/bin/sh /share/<볼륨>/<경로>/scripts/nas_deploy.sh
```

- 주기: 10~30분. 변경 없으면 `git ls-remote` 1회로 끝난다.
- HDD 절전을 쓰는 NAS라면 5분 폴링은 디스크를 계속 깨우므로 30분 이상 권장.
- 즉시 반영이 꼭 필요하면 웹훅 또는 "요청 시 배포"를 쓴다.

## 10. 보안 체크리스트

- [ ] `.env` 권한 `600`, 저장소·이미지에 포함되지 않음(`.gitignore` + `.dockerignore`)
- [ ] 로그에 토큰이 남지 않음(HTTP 클라이언트 로거 WARNING)
- [ ] 한 번이라도 노출된 토큰은 **재발급**. BotFather `Revoke`는 같은 봇 ID를 유지한다.
- [ ] SSH 키는 용도 전용, 공유 PC면 passphrase 추가
- [ ] 배포 스크립트는 `ff-only`로 NAS 로컬 수정을 덮어쓰지 않음
- [ ] 실패 시 기존 컨테이너가 계속 동작

## 11. 참고 자료

- `references/qnap-notes.md` — QNAP 경로·권한·스케줄러·셸 제약
- `references/telegram-bot-checks.md` — 텔레그램 봇 배포 검증과 토큰 사고 대응
- `templates/` — 배포 스크립트, gitattributes, dockerignore, 원격 실행 헬퍼
