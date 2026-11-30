$ErrorActionPreference = "Stop"

$VBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$VmName = "IbashoOS-LiveTest"
$IsoPath = "C:\Users\bugpu\.gemini\antigravity\scratch\ibasho-os\out\ibasho-os-0.1.0-komorebi-x86_64.iso"

function Invoke-VBox {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$ArgsList)
    & $VBox @ArgsList
    if ($LASTEXITCODE -ne 0) {
        throw "VBoxManage failed ($LASTEXITCODE): $($ArgsList -join ' ')"
    }
}

if (-not (Test-Path $IsoPath)) {
    throw "ISO not found at $IsoPath"
}

$vmList = & $VBox list vms
if ($LASTEXITCODE -ne 0) {
    throw "VBoxManage list vms failed"
}

if (-not ($vmList | Select-String -SimpleMatch "`"$VmName`"")) {
    Write-Host "Creating clean LiveCD test VM '$VmName'..."
    Invoke-VBox createvm --name $VmName --ostype ArchLinux_64 --register
    Invoke-VBox modifyvm $VmName `
        --cpus 3 `
        --memory 6144 `
        --vram 128 `
        --firmware efi `
        --chipset ich9 `
        --graphicscontroller vmsvga `
        --accelerate-3d on `
        --ioapic on `
        --rtc-use-utc on `
        --mouse usbtablet `
        --clipboard-mode bidirectional `
        --audio-driver was `
        --audio-controller ac97 `
        --audio-out on `
        --audio-in on `
        --nic1 nat `
        --boot1 dvd --boot2 none --boot3 none --boot4 none

    Invoke-VBox storagectl $VmName --name "SATA" --add sata --controller IntelAhci --portcount 1 --bootable on
}

Write-Host "Attaching $IsoPath..."
Invoke-VBox storageattach $VmName --storagectl "SATA" --port 0 --device 0 --type dvddrive --medium $IsoPath

Write-Host "Starting '$VmName' GUI window..."
Invoke-VBox startvm $VmName --type gui
Write-Host "LiveCD test VM started!"
