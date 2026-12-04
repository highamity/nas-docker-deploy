# nas-docker-deploy

QNAP NAS에서 Docker로 돌아가는 봇·앱을 **git push 후 자동 또는 요청 시 배포**하도록 구성하는 [OpenCode](https://opencode.ai) 스킬입니다.

- 변경이 있을 때만 재빌드 (평소 부하 거의 없음)
- 문서만 바뀐 커밋은 재빌드/재시작 생략
- 실패 시 기존 컨테이너 유지
- 토큰을 로그에 남기지 않는 검증 절차 포함

## 설치

스킬 디렉터리에 그대로 클론하면 됩니다.

```powershell
git clone https://github.com/highamity/nas-docker-deploy.git "$env:USERPROFILE\.config\opencode\skills\nas-docker-deploy"
```

```bash
# macOS / Linux
git clone https://github.com/highamity/nas-docker-deploy.git ~/.config/opencode/skills/nas-docker-deploy
```

OpenCode를 다시 시작하면 `nas-docker-deploy` 스킬이 인식됩니다.

## 사용

세션에서 자연어로 요청하면 스킬이 자동으로 참조됩니다.

- "이 봇 NAS에 자동 배포되게 해줘"
- "배포했는데 코드가 반영이 안 돼"
- "봇이 응답을 안 해"

스킬을 직접 지정하려면 `/skills` 또는 "nas-docker-deploy 스킬 써서 구성해줘"처럼 요청합니다.

## 구성

| 파일 | 역할 |
|---|---|
| `SKILL.md` | 워크플로, 철칙, 함정 표, 보안 체크리스트 |
| `references/qnap-notes.md` | QNAP 경로·권한·셸·스케줄러 제약 (실측) |
| `references/telegram-bot-checks.md` | 배포 후 진단, 봇 ID 확인, 토큰 사고 대응 |
| `templates/nas_deploy.sh` | 변경 감지 배포 스크립트 (일반화) |
| `templates/remote-run.ps1` | PowerShell 인용 문제를 피하는 원격 실행 헬퍼 |
| `templates/.gitattributes` | 셸 스크립트 LF 고정 |
| `templates/.dockerignore` | 비밀값·DB가 이미지에 들어가지 않게 |

## 프로젝트에 적용

```powershell
$skill = "$env:USERPROFILE\.config\opencode\skills\nas-docker-deploy"
New-Item -ItemType Directory -Force .\scripts | Out-Null
Copy-Item "$skill\templates\nas_deploy.sh" .\scripts\ -Force
Copy-Item "$skill\templates\.gitattributes" . -Force
Copy-Item "$skill\templates\.dockerignore" . -Force
```

`scripts/nas_deploy.sh` 상단의 `IMAGE`, `CONTAINER`, `DATA_DIR`, `IMAGE_PATHS`를 프로젝트에 맞게 수정합니다.
`IMAGE_PATHS`는 `Dockerfile`의 `COPY` 대상과 일치시켜야 문서-only 커밋에서 재빌드를 건너뜁니다.

NAS에서는 다음처럼 실행합니다.

```sh
/bin/sh /share/<볼륨>/<경로>/scripts/nas_deploy.sh
FORCE=1 /bin/sh /share/<볼륨>/<경로>/scripts/nas_deploy.sh   # 같은 커밋으로 강제 재배포
```

## 요구사항

- QNAP Container Station (docker CLI, compose 불필요)
- NAS에서의 `git`, `ssh` 접근
- 로컬에서 NAS로의 SSH 키 인증

## 보안

- 이 저장소에는 자격증명이 없습니다. 모든 예시는 `<TOKEN>`, `<계정>` 플레이스홀더입니다.
- 토큰은 NAS의 `.env`(권한 `600`)에만 두고, `.gitignore`/`.dockerignore`로 제외하세요.
- 한 번이라도 노출된 토큰은 재발급하세요.

## 라이선스

라이선스 미지정. 필요하면 이슈로 알려주세요.
