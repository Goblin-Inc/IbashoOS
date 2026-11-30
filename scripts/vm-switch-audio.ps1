$ErrorActionPreference = "Continue"

$VBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$VmName = "IbashoOS-Dev"
$KeyPath = "C:\Users\bugpu\.gemini\antigravity\scratch\ibasho-os\.vm\id_ed25519"
$SshOpts = @("-i", $KeyPath, "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=NUL", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3")

Write-Host "1. Powering off $VmName..."
& ssh.exe @SshOpts -p 2222 root@127.0.0.1 "poweroff" 2>$null | Out-Null
for ($i = 0; $i -lt 30; $i++) {
    $st = & $VBox showvminfo $VmName --machinereadable | Select-String '^VMState='
    if ($LASTEXITCODE -ne 0) { throw "VBoxManage access denied" }
    if ($st.ToString() -match '"poweroff"') { break }
    Start-Sleep -Seconds 1
}
Start-Sleep -Seconds 3

Write-Host "2. Switching VirtualBox audio to WASAPI + ICH AC97 (output + microphone input)..."
& $VBox modifyvm $VmName --audio-driver was --audio-controller ac97 --audio-out on --audio-in on
if ($LASTEXITCODE -ne 0) { throw "Failed to update VM audio controller" }

Write-Host "3. Starting $VmName GUI window..."
& $VBox startvm $VmName --type gui
if ($LASTEXITCODE -ne 0) { throw "Failed to start VM" }

Write-Host "4. Waiting for SSH..."
$ready = $false
for ($i = 0; $i -lt 45; $i++) {
    $res = & ssh.exe @SshOpts -p 2222 root@127.0.0.1 "echo VM_UP" 2>$null
    if ($LASTEXITCODE -eq 0 -and ($res -match "VM_UP")) { $ready = $true; break }
    Start-Sleep -Seconds 2
}
if (-not $ready) { throw "Timed out waiting for SSH" }

Write-Host "5. Verifying ALSA playback & capture cards (AC97)..."
& ssh.exe @SshOpts -p 2222 root@127.0.0.1 "echo '=== APLAY ==='; aplay -l; echo '=== ARECORD ==='; arecord -l; echo '=== FAILED UNITS ==='; systemctl --failed --no-pager"
exit $LASTEXITCODE
