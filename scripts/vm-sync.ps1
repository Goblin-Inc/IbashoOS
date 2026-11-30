param(
    [Parameter(Position = 0)]
    [string]$RemoteCmd = ""
)

$ErrorActionPreference = "Stop"

$ProjectDir = "C:\Users\bugpu\.gemini\antigravity\scratch\ibasho-os"
$KeyPath    = "$ProjectDir\.vm\id_ed25519"
$TarFile    = "$ProjectDir\.vm\sync.tar"
$SshOpts    = @("-i", $KeyPath, "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=NUL", "-o", "BatchMode=yes")

Write-Host "Packing ibasho-os..."
& tar.exe -C $ProjectDir --exclude=".vm" --exclude=".git" -cf $TarFile tools profiles configs installer iso
if ($LASTEXITCODE -ne 0) {
    throw "tar failed ($LASTEXITCODE)"
}

Write-Host "Uploading to VM (/root/ibasho-os)..."
& scp.exe @SshOpts -P 2222 $TarFile "root@127.0.0.1:/tmp/ibasho-sync.tar"
if ($LASTEXITCODE -ne 0) {
    throw "scp failed ($LASTEXITCODE)"
}

& ssh.exe @SshOpts -p 2222 root@127.0.0.1 "mkdir -p /root/ibasho-os && tar -xf /tmp/ibasho-sync.tar -C /root/ibasho-os && rm -f /tmp/ibasho-sync.tar"
if ($LASTEXITCODE -ne 0) {
    throw "remote extract failed ($LASTEXITCODE)"
}

if ($RemoteCmd -ne "") {
    Write-Host "Running in VM: $RemoteCmd"
    & ssh.exe @SshOpts -p 2222 root@127.0.0.1 $RemoteCmd
    exit $LASTEXITCODE
}
