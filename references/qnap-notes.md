# QNAP 환경 메모 (실측)

QNAP + Container Station(Celeron급 모델)에서 확인한 내용. 펌웨어/모델에 따라 일부 다르지만 대체로 유지된다.

## 경로

| 항목 | 값 |
|---|---|
| 공유 폴더 루트 | `/share/CACHEDEV1_DATA`, `/share/CACHEDEV2_DATA`, `/share/Container` |
| docker 바이너리 | `/share/CACHEDEV1_DATA/.qpkg/container-station/bin/docker` |
| docker 버전 예 | `Docker version 27.1.2-qnap8` |
| 홈 디렉터리 | `/share/CACHEDEV1_DATA/homes/<계정>` |
| system docker | 같은 bin의 `system-docker` (컨테이너 실행에는 일반 docker 사용) |

`docker`는 `/usr/bin`에 없어서 **비대화형 SSH 세션에서는 PATH에 없다.** 스크립트가 `/share/*/.qpkg/container-station/bin`을 탐색해야 한다.

## docker 실행 시 경고

```
WARNING: Error loading config file: .../container-station/homes/<계정>/.docker/config.json: permission denied
```

HOME이 Container Station 홈으로 잡혀 생기는 경고다. `DOCKER_CONFIG=/tmp/docker-config-$USER`를 지정하면 사라진다. 사설 레지스트리 로그인을 쓰지 않는 경우 그대로 두어도 무해하지만 로그가 지저분해진다.

## docker compose

Container Station 기본 설치에는 `docker compose`도 `docker-compose`도 없다.

```
docker: 'compose' is not a docker command.
```

→ `docker build` + `docker run`으로 배포 스크립트를 작성한다. compose를 꼭 쓰려면 별도 바이너리를 설치해야 하고, NAS 업데이트 때 다시 깔아야 할 수 있다.

## 계정/권한

- `administrators` 그룹이어야 `docker` 사용 가능.
- 계정 홈이 비활성이면 `~/.ssh`가 없어 키 등록이 실패한다. 이때는 `/share/homes/<계정>/.ssh/authorized_keys`.
- SSH는 제어판 → 네트워크 및 파일 서비스 → Telnet/SSH에서 활성화.

## 셸

- 기본 셸은 BusyBox 계열 `ash`. `bash` 전용 문법(`[[ ]]`, 배열, `pipefail`) 금지.
- `flock`이 있을 수도 없을 수도 있다. 스크립트에서 `command -v flock`으로 분기.
- `date '+%Y-%m-%d %H:%M:%S'`는 동작. `date -Iseconds`는 없을 수 있다.
- `python`은 기본 설치되어 있지 않다(검증 스크립트는 컨테이너 안에서 실행).

## 작업 스케줄러 (자동 배포)

`/etc/config/crontab`은 부팅 시 재생성되므로 직접 수정하면 사라진다.

제어판 → 시스템 → **작업 스케줄러** → 작업 생성 → 예약된 작업 → **사용자 정의 스크립트**:

```sh
/bin/sh /share/CACHEDEV1_DATA/homes/<계정>/<repo>/scripts/nas_deploy.sh
```

- 주기 10~30분 권장.
- 변경이 없으면 `git ls-remote` 1회로 끝나 CPU/네트워크 부하는 무시할 수준.
- **HDD 절전(hibernation)** 을 쓰면 5분 폴링이 디스크를 계속 깨운다. 절전이 중요하면 30분 이상 또는 웹훅 사용.

## 데이터 볼륨

- 기존 컨테이너의 `Mounts.Source`와 **완전히 같은 경로**를 써야 데이터가 유지된다.
  ```sh
  docker inspect -f '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{println}}{{end}}' <name>
  ```
- 볼륨 디렉터리는 root 소유일 수 있으나 컨테이너가 root로 돌면 문제 없다.

## 시간대

시스템/컨테이너 모두 KST로 동작하는 경우가 많다. 스케줄·로그 시각을 해석할 때 UTC와 혼동하지 말 것(컨테이너 로그가 UTC로 보이는 예가 있었다).

## 리소스

- Celeron급 CPU라 `pip install`이 포함된 **콜드 빌드는 수 분** 걸릴 수 있다. 레이어 캐시가 있으면 수 초.
- `docker build` 로그의 `WARNING: current commit information was not captured by the build` 는 BuildKit의 git 정보 경고로 무해하다.
