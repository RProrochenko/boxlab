$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot

# Збирає ISO (ISO9660 + Joliet) з одного каталогу штатним IMAPI2 — без oscdimg/mkisofs.
# Потрібно для Windows-гостей: Packer сам другий ISO без зовнішніх утиліт не робить,
# а дискету Windows Setup під UEFI не бачить.
function New-IsoFromDirectory {
    param(
        [Parameter(Mandatory)] [string] $SourceDir,
        [Parameter(Mandatory)] [string] $OutputPath,
        [string] $Label = 'UNATTEND'
    )
    if (-not ('IsoWriter' -as [type])) {
        $cs = @'
using System;
using System.IO;
using System.Runtime.InteropServices.ComTypes;
public static class IsoWriter {
    public static void Write(string path, object stream, int blockSize, int totalBlocks) {
        var src = (IStream)stream;
        var buf = new byte[blockSize];
        var pcb = System.Runtime.InteropServices.Marshal.AllocHGlobal(4);
        try {
            using (var dst = File.Create(path)) {
                while (totalBlocks-- > 0) {
                    src.Read(buf, blockSize, pcb);
                    var n = System.Runtime.InteropServices.Marshal.ReadInt32(pcb);
                    if (n <= 0) { break; }
                    dst.Write(buf, 0, n);
                }
            }
        } finally { System.Runtime.InteropServices.Marshal.FreeHGlobal(pcb); }
    }
}
'@
        Add-Type -TypeDefinition $cs
    }

    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $fsi.FileSystemsToCreate = 3    # 1 = ISO9660, 2 = Joliet
    $fsi.VolumeName = $Label
    $fsi.Root.AddTree($SourceDir, $false)
    $image = $fsi.CreateResultImage()
    if (Test-Path -LiteralPath $OutputPath) { Remove-Item -LiteralPath $OutputPath -Force }
    [IsoWriter]::Write($OutputPath, $image.ImageStream, $image.BlockSize, $image.TotalBlocks)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($image)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($fsi)
}

try {
    # Каталог машини самодостатній: machine.json і шаблон Packer лежать поруч.
    # Каталог без machine.json машиною не є (напр. _skeleton) — пропускаємо.
    $machines = @(foreach ($dir in Get-ChildItem -LiteralPath 'machines' -Directory | Sort-Object Name) {
        $jsonPath = Join-Path $dir.FullName 'machine.json'
        if (-not (Test-Path -LiteralPath $jsonPath -PathType Leaf)) { continue }
        $config = Get-Content -LiteralPath $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $config.os -or -not $config.name -or -not $config.box) {
            throw "$($dir.Name)/machine.json має містити os, name і box."
        }
        [pscustomobject]@{ Dir = $dir; Config = $config }
    })
    if ($machines.Count -eq 0) { throw 'Файли machines/*/machine.json не знайдено.' }

    for ($i = 0; $i -lt $machines.Count; $i++) {
        $machine = $machines[$i]
        Write-Host "$($i + 1). $($machine.Config.name) [$($machine.Config.os)] — machines/$($machine.Dir.Name)"
    }
    Write-Host '0. Вийти'
    do {
        $answer = Read-Host 'Оберіть VM для побудови box'
        if ([string]::IsNullOrWhiteSpace($answer)) { return }
        $choice = 0
        $valid = [int]::TryParse($answer, [ref]$choice) -and $choice -ge 0 -and $choice -le $machines.Count
        if (-not $valid) { Write-Host 'Введіть номер зі списку.' }
    } until ($valid)
    if ($choice -eq 0) { return }

    $machine = $machines[$choice - 1]
    $machineConfig = $machine.Config

    $templateDir = $machine.Dir.FullName

    $box = $machineConfig.box.name
    if (-not $box -or $box -notmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]*$') {
        throw "Некоректне поле box.name у machines/$($machine.Dir.Name)/machine.json."
    }

    $boxFile = ".\builds\$box.box"
    $packerExe = Join-Path $PSScriptRoot 'packer.exe'
    $packer = if (Test-Path $packerExe) { $packerExe } else { 'packer' }

    # Windows-гість: рендеримо http/Autounattend.xml і пакуємо в builds/unattend-<os>.iso.
    # Ознака Windows — сам файл Autounattend.xml у каталозі машини (у Linux-машин
    # його немає, там kickstart/cloud-init через HTTP). Окреме поле в machine.json
    # не потрібне. Шлях до ISO узгоджено з local.unattend_iso у шаблоні Packer.
    # Якщо файла немає, а machine.json усе ж описує Windows (communicator=winrm або
    # guest=windows) — попереджаємо і продовжуємо, див. elseif нижче.
    $unattendTemplate = Join-Path $templateDir 'http\Autounattend.xml'
    if (Test-Path -LiteralPath $unattendTemplate -PathType Leaf) {
        $hostname = if ($machineConfig.hostname) { $machineConfig.hostname } else { $machineConfig.name }
        $username = if ($machineConfig.winrm.username) { $machineConfig.winrm.username } else { 'vagrant' }
        $password = if ($machineConfig.winrm.password) { $machineConfig.winrm.password } else { 'vagrant' }

        $rendered = Get-Content -LiteralPath $unattendTemplate -Raw -Encoding UTF8
        $rendered = $rendered.Replace('${hostname}', $hostname)
        $rendered = $rendered.Replace('${username}', $username)
        $rendered = $rendered.Replace('${admin_password}', $password)

        $stageDir = Join-Path ([IO.Path]::GetTempPath()) "unattend-$($machineConfig.os)"
        if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force }
        New-Item -ItemType Directory -Path $stageDir | Out-Null
        # UTF-8 без BOM — Windows Setup із BOM працює, але так надійніше.
        [IO.File]::WriteAllText((Join-Path $stageDir 'Autounattend.xml'), $rendered, [Text.UTF8Encoding]::new($false))

        New-Item -ItemType Directory -Path '.\builds' -Force | Out-Null
        $unattendIso = Join-Path $PSScriptRoot "builds\unattend-$($machineConfig.os).iso"
        New-IsoFromDirectory -SourceDir $stageDir -OutputPath $unattendIso
        Remove-Item -LiteralPath $stageDir -Recurse -Force
        Write-Host "Створено $unattendIso"
    }
    elseif ($machineConfig.communicator -eq 'winrm' -or $machineConfig.guest -eq 'windows') {
        # machine.json описує Windows-машину, але шаблону автоінсталяції немає.
        # Не зупиняємось: шаблон Packer може бути написаний і без unattend-ISO.
        $warning = "machines/$($machine.Dir.Name)/http/Autounattend.xml не знайдено, хоча machine.json описує машину як Windows (communicator=winrm або guest=windows). Збірка триває без unattend-ISO; якщо шаблон посилається на local.unattend_iso, вона обірветься на кроці vboxmanage."
        Write-Warning $warning
    }

    & $packer init $templateDir
    if ($LASTEXITCODE -ne 0) { throw 'Packer init failed' }

    & $packer validate $templateDir
    if ($LASTEXITCODE -ne 0) { throw 'Packer validate failed' }

    & $packer build -force $templateDir
    if ($LASTEXITCODE -ne 0) { throw 'Packer build failed' }
    if (-not (Test-Path -LiteralPath $boxFile -PathType Leaf)) { throw "Box not found: $boxFile" }

    # unattend-ISO більше не потрібен: інсталяція пройшла, а від VM його
    # відчепив vboxmanage_post у шаблоні, тож у боксі посилань на нього немає.
    # Наступна збірка створить його наново.
    if ($unattendIso -and (Test-Path -LiteralPath $unattendIso -PathType Leaf)) {
        Remove-Item -LiteralPath $unattendIso -Force
        Write-Host "Видалено $unattendIso"
    }

    # Vagrant шукає бокс за іменем у власному індексі, а не в builds/ —
    # без цієї реєстрації `vagrant up` пішов би шукати бокс у Vagrant Cloud.
    $vagrant = Get-Command vagrant -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $vagrant) {
        throw "Бокс зібрано ($boxFile), але vagrant не знайдено в PATH — зареєструйте вручну: vagrant box add --name $box $boxFile --force"
    }

    & $vagrant.Source box add --name $box $boxFile --force
    if ($LASTEXITCODE -ne 0) { throw 'Vagrant box add failed' }

    Write-Host "Бокс $box зареєстровано. Запуск: vagrant up $($machineConfig.name)"
}
finally {
    Pop-Location
}
