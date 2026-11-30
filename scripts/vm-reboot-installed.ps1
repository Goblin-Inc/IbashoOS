$ErrorActionPreference = "Continue"

$VBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$VmName = "IbashoOS-Dev"
$KeyPath = "C:\Users\bugpu\.gemini\antigravity\scratch\ibasho-os\.vm\id_ed25519"
$SshOpts = @("-i", $KeyPath, "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=NUL", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3")

Write-Host "1. Ensuring VM is powered off cleanly..."
$state = (& $VBox showvminfo $VmName --machinereadable | Select-String '^VMState=').ToString()
if ($state -notmatch '"poweroff"') {
    & ssh.exe @SshOpts -p 2222 root@127.0.0.1 "poweroff" 2>$null | Out-Null
    for ($i = 0; $i -lt 30; $i++) {
        $state = (& $VBox showvminfo $VmName --machinereadable | Select-String '^VMState=').ToString()
        if ($state -match '"poweroff"') { break }
        Start-Sleep -Seconds 1
    }
    if ($state -notmatch '"poweroff"') {
        Write-Host "Forcing poweroff..."
        & $VBox controlvm $VmName poweroff
    }
}
# Give VirtualBox a moment to release the session lock
Start-Sleep -Seconds 3

Write-Host "2. Ejecting Live ISO and setting boot order to disk..."
& $VBox storageattach $VmName --storagectl "SATA" --port 1 --device 0 --type dvddrive --medium emptydrive
if ($LASTEXITCODE -ne 0) { throw "Failed to eject ISO" }
& $VBox modifyvm $VmName --boot1 disk --boot2 dvd --boot3 none --boot4 none
if ($LASTEXITCODE -ne 0) { throw "Failed to set boot order" }

Write-Host "3. Taking offline snapshot '01-base-installed'..."
& $VBox snapshot $VmName take "01-base-installed" --description "Clean installed IbashoOS base (ext4 + GRUB + linux-lts + Fish + PipeWire + zram + ufw + ibasho-hw)"
if ($LASTEXITCODE -ne 0) { throw "Failed to take snapshot" }

Write-Host "4. Booting installed IbashoOS (GUI window)..."
& $VBox startvm $VmName --type gui
if ($LASTEXITCODE -ne 0) { throw "Failed to start VM" }

Write-Host "5. Waiting for SSH on installed IbashoOS..."
$ready = $false
for ($i = 0; $i -lt 45; $i++) {
    $res = & ssh.exe @SshOpts -p 2222 ibasho@127.0.0.1 "echo IBASHO_SSH_OK" 2>$null
    if ($LASTEXITCODE -eq 0 -and ($res -match "IBASHO_SSH_OK")) {
        $ready = $true
        break
    }
    Start-Sleep -Seconds 2
}
if (-not $ready) {
    throw "Timed out waiting for installed IbashoOS SSH."
}

Write-Host "6. Running system verification inside booted IbashoOS..."
& ssh.exe @SshOpts -p 2222 root@127.0.0.1 "cat /etc/os-release; echo '--- UNAME ---'; uname -a; echo '--- SHELL ---'; getent passwd ibasho; echo '--- ZRAM ---'; zramctl; echo '--- UFW ---'; ufw status; echo '--- FAILED UNITS ---'; systemctl --failed --no-pager; echo '--- IBASHO-HW ---'; ibasho-hw --scan --no-color"
exit $LASTEXITCODE
