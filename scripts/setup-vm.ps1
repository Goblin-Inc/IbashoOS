$ErrorActionPreference = "Stop"

$VBox = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$VmName = "IbashoOS-Dev"
$ProjectDir = "C:\Users\bugpu\.gemini\antigravity\scratch\ibasho-os"
$IsoPath = "$ProjectDir\.vm\archlinux-x86_64.iso"
$VmBase = Join-Path $env:USERPROFILE "VirtualBox VMs\$VmName"
$DiskPath = Join-Path $VmBase "$VmName.vdi"

function Invoke-VBox {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$ArgsList)
    & $VBox @ArgsList
    if ($LASTEXITCODE -ne 0) {
        throw "VBoxManage failed ($LASTEXITCODE): $($ArgsList -join ' ')"
    }
}

if (-not (Test-Path $VBox)) {
    throw "VBoxManage not found at $VBox"
}
if (-not (Test-Path $IsoPath)) {
    throw "Arch ISO not found at $IsoPath"
}

$vmList = & $VBox list vms
if ($LASTEXITCODE -ne 0) {
    throw "VBoxManage list vms failed ($LASTEXITCODE)"
}
if ($vmList | Select-String -SimpleMatch "`"$VmName`"") {
    Write-Host "VM '$VmName' already exists. Skipping creation."
    exit 0
}

Write-Host "Creating VM '$VmName'..."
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
    --nat-pf1 "ssh,tcp,127.0.0.1,2222,,22" `
    --boot1 dvd --boot2 disk --boot3 none --boot4 none

Write-Host "Creating 45 GB virtual SSD..."
Invoke-VBox createmedium disk --filename $DiskPath --size 46080 --format VDI

Invoke-VBox storagectl $VmName --name "SATA" --add sata --controller IntelAhci --portcount 2 --bootable on
Invoke-VBox storageattach $VmName --storagectl "SATA" --port 0 --device 0 --type hdd --medium $DiskPath --nonrotational on --discard on
Invoke-VBox storageattach $VmName --storagectl "SATA" --port 1 --device 0 --type dvddrive --medium $IsoPath

Invoke-VBox sharedfolder add $VmName --name "ibasho" --hostpath $ProjectDir --automount

Write-Host "VM '$VmName' created and configured successfully!"
& $VBox showvminfo $VmName --machinereadable | Select-String -Pattern "^(name|memory|cpus|firmware|vram|Forwarding|SharedFolder)="
