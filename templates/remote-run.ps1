# PowerShell에서 원격 셸 스크립트를 안전하게 실행한다.
# PowerShell 인용 문제를 피하려고 파일을 ssh의 stdin으로 넘긴다.
#
# 사용 예:
#   .\remote-run.ps1 -Script .\scripts\nas_deploy.sh
#   .\remote-run.ps1 -Script .\diag.sh -Target nas
param(
    [Parameter(Mandatory = $true)][string]$Script,
    [string]$Target = "nas",
    [string]$RemoteCommand = "sh -s"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Script)) {
    throw "스크립트를 찾을 수 없습니다: $Script"
}

$full = (Resolve-Path -LiteralPath $Script).Path
$inner = 'type "{0}" | ssh {1} {2}' -f $full, $Target, $RemoteCommand

& cmd.exe /c $inner
exit $LASTEXITCODE
