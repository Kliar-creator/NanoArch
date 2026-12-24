# make-usb.ps1 - запись NanoArch ISO на USB-флешку под Windows
#
# Скрипт пишет гибридный ISO (BIOS + UEFI) на физический диск и создаёт в
# оставшемся месте третий GPT-раздел NANOARCH_DATA (exFAT). При первой загрузке
# NanoArch создаст внутри этого раздела образ ext4 и будет автоматически
# сохранять в нём сессию между перезагрузками.
#
# ЗАПУСК: PowerShell от имени администратора.
#   powershell -ExecutionPolicy Bypass -File .\make-usb.ps1
#   powershell -ExecutionPolicy Bypass -File .\make-usb.ps1 -DiskNumber 2 -IsoPath .\nanoarch.iso
#
# ВНИМАНИЕ: все данные на выбранной флешке будут уничтожены.

param(
    [int]$DiskNumber = -1,
    [string]$IsoPath = "",
    [switch]$Yes
)

# =====================================================================
# Вспомогательные функции
# =====================================================================

function Get-Crc32 {
    param([byte[]]$Data)
    # Используем Int64: в Windows PowerShell 5.1 шестнадцатеричные литералы
    # вроде 0xFFFFFFFF трактуются как отрицательный Int32.
    [int64]$crc = 4294967295
    [int64]$poly = 3988292384
    [int64]$mask = 4294967295
    foreach ($b in $Data) {
        $crc = $crc -bxor [int64]$b
        for ($i = 0; $i -lt 8; $i++) {
            if (($crc -band 1) -ne 0) {
                $crc = (($crc -shr 1) -bxor $poly) -band $mask
            } else {
                $crc = ($crc -shr 1) -band $mask
            }
        }
    }
    return [uint32](($crc -bxor $mask) -band $mask)
}

function Set-GptEntry {
    param(
        [byte[]]$Table,
        [int]$Index,
        [guid]$TypeGuid,
        [guid]$UniqueGuid,
        [uint64]$FirstLba,
        [uint64]$LastLba,
        [string]$Name
    )
    $off = $Index * 128
    $typeBytes = $TypeGuid.ToByteArray()
    $uniqueBytes = $UniqueGuid.ToByteArray()
    [Array]::Copy($typeBytes, 0, $Table, $off, 16)
    [Array]::Copy($uniqueBytes, 0, $Table, $off + 16, 16)
    $firstBytes = [BitConverter]::GetBytes([uint64]$FirstLba)
    $lastBytes = [BitConverter]::GetBytes([uint64]$LastLba)
    [Array]::Copy($firstBytes, 0, $Table, $off + 32, 8)
    [Array]::Copy($lastBytes, 0, $Table, $off + 40, 8)
    # Атрибуты (offset +48, 8 байт) остаются нулевыми.
    $nameBytes = [System.Text.Encoding]::Unicode.GetBytes($Name)
    $nameLen = [Math]::Min($nameBytes.Length, 72)
    if ($nameLen -gt 0) {
        [Array]::Copy($nameBytes, 0, $Table, $off + 56, $nameLen)
    }
}

function New-GptHeader {
    param(
        [uint64]$CurrentLba,
        [uint64]$BackupLba,
        [uint64]$FirstUsableLba,
        [uint64]$LastUsableLba,
        [guid]$DiskGuid,
        [uint64]$EntryLba,
        [uint32]$EntriesCrc32
    )
    $h = New-Object byte[] 512
    [Array]::Copy([System.Text.Encoding]::ASCII.GetBytes("EFI PART"), 0, $h, 0, 8)
    [Array]::Copy([BitConverter]::GetBytes([uint32]0x00010000), 0, $h, 8, 4)
    [Array]::Copy([BitConverter]::GetBytes([uint32]92), 0, $h, 12, 4)
    # CRC заголовка (offset 16) временно нулевой.
    [Array]::Copy([BitConverter]::GetBytes([uint64]$CurrentLba), 0, $h, 24, 8)
    [Array]::Copy([BitConverter]::GetBytes([uint64]$BackupLba), 0, $h, 32, 8)
    [Array]::Copy([BitConverter]::GetBytes([uint64]$FirstUsableLba), 0, $h, 40, 8)
    [Array]::Copy([BitConverter]::GetBytes([uint64]$LastUsableLba), 0, $h, 48, 8)
    [Array]::Copy($DiskGuid.ToByteArray(), 0, $h, 56, 16)
    [Array]::Copy([BitConverter]::GetBytes([uint64]$EntryLba), 0, $h, 72, 8)
    [Array]::Copy([BitConverter]::GetBytes([uint32]128), 0, $h, 80, 4)
    [Array]::Copy([BitConverter]::GetBytes([uint32]128), 0, $h, 84, 4)
    [Array]::Copy([BitConverter]::GetBytes([uint32]$EntriesCrc32), 0, $h, 88, 4)
    $headerCore = New-Object byte[] 92
    [Array]::Copy($h, 0, $headerCore, 0, 92)
    $crc = Get-Crc32 -Data $headerCore
    [Array]::Copy([BitConverter]::GetBytes([uint32]$crc), 0, $h, 16, 4)
    return ,$h
}

function New-HybridMbr {
    param(
        [byte[]]$IsoMbr,
        [uint64]$DataStartSector,
        [uint64]$DataSectorCount
    )
    $m = New-Object byte[] 512
    # Код загрузчика, сигнатура диска и первые две записи (0..477).
    [Array]::Copy($IsoMbr, 0, $m, 0, 478)
    # Запись 3: NANOARCH_DATA (exFAT, тип 0x07).
    $off = 478
    $m[$off + 0] = 0x00
    $m[$off + 1] = 0xFE
    $m[$off + 2] = 0xFF
    $m[$off + 3] = 0xFF
    $m[$off + 4] = 0x07
    $m[$off + 5] = 0xFE
    $m[$off + 6] = 0xFF
    $m[$off + 7] = 0xFF
    $start32 = [uint32]($DataStartSector % [uint64]4294967296)
    $size32 = [uint32]($DataSectorCount % [uint64]4294967296)
    [Array]::Copy([BitConverter]::GetBytes($start32), 0, $m, $off + 8, 4)
    [Array]::Copy([BitConverter]::GetBytes($size32), 0, $m, $off + 12, 4)
    # Запись 4 (494..509) остаётся нулевой.
    $m[510] = 0x55
    $m[511] = 0xAA
    return ,$m
}

function Write-BytesAt {
    param(
        [System.IO.Stream]$Stream,
        [uint64]$Offset,
        [byte[]]$Data
    )
    [void]$Stream.Seek([int64]$Offset, [System.IO.SeekOrigin]::Begin)
    $Stream.Write($Data, 0, $Data.Length)
}

function Invoke-Diskpart {
    param([string]$Commands)
    $file = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($file, $Commands, [System.Text.Encoding]::ASCII)
        $output = & "$env:SystemRoot\System32\diskpart.exe" /s $file 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) {
            throw "diskpart завершился с кодом $LASTEXITCODE`n$output"
        }
        if ($output -match '(?i)has encountered an error|virtual disk service error|ошибк|failed|не удалось') {
            throw "diskpart сообщил об ошибке:`n$output"
        }
        return $output
    } finally {
        Remove-Item -Force -ErrorAction SilentlyContinue $file
    }
}

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Find-IsoFile {
    param([string]$ScriptDir)
    $searchDirs = @($ScriptDir, (Get-Location).Path) | Select-Object -Unique
    foreach ($dir in $searchDirs) {
        $found = Get-ChildItem -Path $dir -Filter 'nanoarch-*.iso' -File -ErrorAction SilentlyContinue |
                 Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($found) { return $found.FullName }
    }
    foreach ($dir in $searchDirs) {
        $plain = Join-Path $dir 'nanoarch.iso'
        if (Test-Path -LiteralPath $plain -PathType Leaf) { return $plain }
    }
    return ""
}

# =====================================================================
# Основная программа
# =====================================================================
# ==== MAIN ====

try {
    if (-not (Test-Administrator)) {
        throw "Скрипт нужно запускать в PowerShell от имени администратора (Run as Administrator)."
    }

    $scriptDir = $PSScriptRoot
    if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }

    if (-not $IsoPath) {
        $IsoPath = Find-IsoFile -ScriptDir $scriptDir
        if (-not $IsoPath) {
            throw "ISO-образ nanoarch-*.iso не найден рядом со скриптом. Укажите путь: -IsoPath C:\path\nanoarch.iso"
        }
    }
    if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) {
        throw "ISO-файл не найден: $IsoPath"
    }
    $IsoPath = (Resolve-Path -LiteralPath $IsoPath).Path
    $isoSize = [uint64](Get-Item -LiteralPath $IsoPath).Length
    if ($isoSize -le 0 -or ($isoSize % 512) -ne 0) {
        throw "Некорректный размер ISO (должен быть кратен 512 байт): $isoSize"
    }

    # Проверка контрольной суммы, если рядом лежит файл .sha256.
    $shaFile = "$IsoPath.sha256"
    if (Test-Path -LiteralPath $shaFile -PathType Leaf) {
        $shaText = Get-Content -LiteralPath $shaFile -Raw
        $m = [regex]::Match($shaText, '[0-9A-Fa-f]{64}')
        if ($m.Success) {
            Write-Host "Проверка SHA-256 ISO..." -ForegroundColor Cyan
            $actual = (Get-FileHash -LiteralPath $IsoPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $m.Value.ToLowerInvariant()) {
                throw "SHA-256 ISO не совпадает с $shaFile`n  ожидалось: $($m.Value.ToLowerInvariant())`n  получено : $actual"
            }
        }
    }

    if ($DiskNumber -lt 0) {
        Write-Host ""
        Write-Host "Доступные диски:" -ForegroundColor Cyan
        Get-Disk | Sort-Object Number | Format-Table @(
            @{n='№';e={$_.Number}},
            @{n='Модель';e={$_.FriendlyName}},
            @{n='Размер, ГБ';e={[math]::Round($_.Size / 1GB, 1)}},
            @{n='Шина';e={$_.BusType}},
            @{n='Системный';e={ if ($_.IsBoot -or $_.IsSystem) { 'да' } else { 'нет' } }}
        ) -AutoSize | Out-String | Write-Host
        $answer = Read-Host "Введите номер диска (№) вашей USB-флешки"
        if (-not [int]::TryParse($answer, [ref]$DiskNumber)) {
            throw "Некорректный номер диска: $answer"
        }
    }

    $disk = Get-Disk -Number $DiskNumber -ErrorAction Stop
    if ($disk.IsBoot -or $disk.IsSystem) {
        throw "Диск №$DiskNumber является системным/загрузочным. Запись отменена."
    }
    if ($disk.LogicalSectorSize -ne 512) {
        throw "Логический размер сектора диска — $($disk.LogicalSectorSize) байт; гибридный образ требует 512."
    }
    if ($disk.IsReadOnly) {
        throw "Диск №$DiskNumber защищён от записи. Снимите переключатель/защиту и повторите."
    }

    $diskSize = [uint64]$disk.Size
    $totalSectors = [uint64]([math]::Floor([double]$diskSize / 512.0))
    if ($diskSize -le $isoSize) {
        throw "Диск слишком мал: $diskSize байт, ISO занимает $isoSize байт."
    }
    if (($diskSize % 512) -ne 0) {
        throw "Размер диска не кратен 512 байт: $diskSize"
    }

    $freeMiB = [math]::Floor(([double]($diskSize - $isoSize)) / 1MB)
    if ($freeMiB -lt 256) {
        throw "После ISO остаётся всего $freeMiB МиБ; нужно минимум 256 МиБ для NANOARCH_DATA."
    }

    Write-Host ""
    Write-Host "Диск  : №$DiskNumber  $($disk.FriendlyName)  $([math]::Round($diskSize / 1GB, 2)) ГБ  ($($disk.BusType))"
    Write-Host "ISO   : $IsoPath  ($([math]::Round($isoSize / 1MB, 0)) МиБ)"
    Write-Host "Данные: NANOARCH_DATA (exFAT) займёт ~$freeMiB МиБ в конце диска"
    Write-Host ""

    if (-not $Yes) {
        Write-Host "ВСЕ ДАННЫЕ НА ДИСКЕ №$DiskNumber БУДУТ УНИЧТОЖЕНЫ!" -ForegroundColor Red
        $confirm = Read-Host "Для продолжения введите YES"
        if ($confirm -cne 'YES') {
            Write-Host "Отменено."
            exit 0
        }
    }

    # Читаем гибридный MBR ISO: раздел 1 = ISO9660, раздел 2 = EFI.
    $isoMbr = New-Object byte[] 512
    $isoStream = [System.IO.File]::OpenRead($IsoPath)
    try {
        $got = $isoStream.Read($isoMbr, 0, 512)
        if ($got -ne 512) { throw "Не удалось прочитать MBR ISO." }
    } finally {
        $isoStream.Close()
    }
    if ($isoMbr[510] -ne 0x55 -or $isoMbr[511] -ne 0xAA) {
        throw "ISO не содержит корректной сигнатуры MBR (не гибридный образ?)."
    }
    $p1Start = [uint64][BitConverter]::ToUInt32($isoMbr, 446 + 8)
    $p1Size = [uint64][BitConverter]::ToUInt32($isoMbr, 446 + 12)
    $espStart = [uint64][BitConverter]::ToUInt32($isoMbr, 462 + 8)
    $espSize = [uint64][BitConverter]::ToUInt32($isoMbr, 462 + 12)
    if ($p1Start -ne 64 -or $p1Size -eq 0 -or $espStart -eq 0 -or $espSize -eq 0) {
        throw "Неожиданная геометрия разделов в MBR ISO (ожидается archiso с BIOS+UEFI)."
    }
    $isoSectors = [uint64]($isoSize / 512)
    $p1End = $p1Start + $p1Size - 1
    $espEnd = $espStart + $espSize - 1
    if (($espEnd + 1) -gt $isoSectors) {
        throw "EFI-раздел ISO выходит за пределы образа."
    }

    $dataStart = $espEnd + 1
    if (($dataStart % 2048) -ne 0) {
        $dataStart = [uint64](([math]::Floor([double]$dataStart / 2048) + 1) * 2048)
    }
    $lastUsable = $totalSectors - 34
    if ($dataStart -ge $lastUsable) {
        throw "Недостаточно места после ISO для раздела NANOARCH_DATA."
    }
    $dataSize = $lastUsable - $dataStart + 1
    if ($dataSize -lt (256 * 2048)) {
        throw "Раздел NANOARCH_DATA получился бы меньше 256 МиБ."
    }
    if ($dataStart -gt 4294967295 -or $dataSize -gt 4294967295) {
        Write-Host "Предупреждение: диск больше 2 ТиБ, BIOS может не увидеть раздел 3 (лимит MBR)." -ForegroundColor Yellow
    }

    $typeBasic = [guid]"EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
    $typeEsp = [guid]"C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
    $diskGuid = [guid]::NewGuid()

    $gptTable = New-Object byte[] (128 * 128)
    Set-GptEntry -Table $gptTable -Index 0 -TypeGuid $typeBasic -UniqueGuid ([guid]::NewGuid()) `
        -FirstLba $p1Start -LastLba $p1End -Name "ISOHybrid"
    Set-GptEntry -Table $gptTable -Index 1 -TypeGuid $typeEsp -UniqueGuid ([guid]::NewGuid()) `
        -FirstLba $espStart -LastLba $espEnd -Name "NanoArchESP"
    Set-GptEntry -Table $gptTable -Index 2 -TypeGuid $typeBasic -UniqueGuid ([guid]::NewGuid()) `
        -FirstLba $dataStart -LastLba $lastUsable -Name "NANOARCH_DATA"
    $entriesCrc = Get-Crc32 -Data $gptTable

    $primaryHeader = New-GptHeader -CurrentLba 1 -BackupLba ($totalSectors - 1) `
        -FirstUsableLba 34 -LastUsableLba $lastUsable -DiskGuid $diskGuid `
        -EntryLba 2 -EntriesCrc32 $entriesCrc
    $backupHeader = New-GptHeader -CurrentLba ($totalSectors - 1) -BackupLba 1 `
        -FirstUsableLba 34 -LastUsableLba $lastUsable -DiskGuid $diskGuid `
        -EntryLba ($totalSectors - 33) -EntriesCrc32 $entriesCrc
    $newMbr = New-HybridMbr -IsoMbr $isoMbr -DataStartSector $dataStart -DataSectorCount $dataSize

    Write-Host "==> Очистка таблицы разделов диска №$DiskNumber" -ForegroundColor Cyan
    Invoke-Diskpart -Commands "select disk $DiskNumber`r`nattributes disk clear readonly noerr`r`nclean`r`n" | Out-Null
    Start-Sleep -Milliseconds 500

    $devPath = "\\.\PhysicalDrive$DiskNumber"
    Write-Host "==> Запись ISO на $devPath (это может занять несколько минут)" -ForegroundColor Cyan

    $rawStream = $null
    try {
        $rawStream = New-Object System.IO.FileStream(
            $devPath,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::ReadWrite
        )
        $inStream = [System.IO.File]::OpenRead($IsoPath)
        try {
            $buffer = New-Object byte[] (4 * 1024 * 1024)
            [uint64]$written = 0
            $lastPercent = -10
            while (($read = $inStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $rawStream.Write($buffer, 0, $read)
                $written += [uint64]$read
                $percent = [int](($written * 100) / $isoSize)
                if ($percent -ge ($lastPercent + 10)) {
                    Write-Host ("    ISO: {0,3}%" -f $percent)
                    $lastPercent = $percent
                }
            }
        } finally {
            $inStream.Close()
        }
        $rawStream.Flush()

        # Чистая GPT (ISO + EFI + NANOARCH_DATA) и гибридный MBR.
        $backupTableOffset = [uint64](($totalSectors - 33) * 512)
        $backupHeaderOffset = [uint64](($totalSectors - 1) * 512)
        Write-BytesAt -Stream $rawStream -Offset ([uint64]1024) -Data $gptTable
        Write-BytesAt -Stream $rawStream -Offset $backupTableOffset -Data $gptTable
        Write-BytesAt -Stream $rawStream -Offset $backupHeaderOffset -Data $backupHeader
        Write-BytesAt -Stream $rawStream -Offset ([uint64]512) -Data $primaryHeader
        Write-BytesAt -Stream $rawStream -Offset ([uint64]0) -Data $newMbr
        $rawStream.Flush($true)
    } finally {
        if ($rawStream) { $rawStream.Close() }
    }

    Write-Host "==> Создание файловой системы exFAT (NANOARCH_D)" -ForegroundColor Cyan
    try { Update-HostStorageCache -ErrorAction Stop } catch { }
    Start-Sleep -Milliseconds 500
    Invoke-Diskpart -Commands (
        "rescan`r`n" +
        "select disk $DiskNumber`r`n" +
        "select partition 3`r`n" +
        "format fs=exfat quick label=NANOARCH_D`r`n"
    ) | Out-Null

    # Проверяем, что на разделе действительно появилась файловая система exFAT
    # с меткой NANOARCH_D: сначала по сигнатуре в загрузочном секторе, а если
    # Windows уже смонтировал том и не даёт читать диск напрямую — через том.
    $exfatOk = $false
    try {
        $check = New-Object byte[] 512
        $checkStream = New-Object System.IO.FileStream(
            $devPath,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            [void]$checkStream.Seek([int64]($dataStart * 512), [System.IO.SeekOrigin]::Begin)
            $got = $checkStream.Read($check, 0, 512)
        } finally {
            $checkStream.Close()
        }
        $oem = [System.Text.Encoding]::ASCII.GetString($check, 3, 8)
        if ($got -eq 512 -and $oem -eq "EXFAT   " -and $check[510] -eq 0x55 -and $check[511] -eq 0xAA) {
            $exfatOk = $true
        }
    } catch { }
    if (-not $exfatOk) {
        try {
            $partVol = Get-Partition -DiskNumber $DiskNumber -PartitionNumber 3 -ErrorAction Stop
            $vol = Get-Volume -Partition $partVol -ErrorAction Stop
            if ($vol.FileSystem -eq "exFAT" -and $vol.FileSystemLabel -eq "NANOARCH_D") {
                $exfatOk = $true
            }
        } catch { }
    }
    if (-not $exfatOk) {
        throw "После форматирования не найдена файловая система exFAT (NANOARCH_D) на разделе 3."
    }

    # Сбрасываем кэш тома, чтобы флешку можно было безопасно извлечь.
    try {
        $part = Get-Partition -DiskNumber $DiskNumber -PartitionNumber 3 -ErrorAction Stop
        if ($part.DriveLetter -and ($part.DriveLetter -ne [char]0)) {
            Write-VolumeCache -DriveLetter $part.DriveLetter -ErrorAction SilentlyContinue
        }
    } catch { }

    Write-Host ""
    Write-Host "==> Готово! Флешка с NanoArch создана." -ForegroundColor Green
    Write-Host "    1. Дождитесь завершения записи и безопасно извлеките флешку"
    Write-Host "       (значок «Безопасное извлечение устройства» в трее)."
    Write-Host "    2. Загрузитесь с неё в режиме UEFI или BIOS; выберите пункт"
    Write-Host "       «NanoArch Linux (persistent)»."
    Write-Host "    3. Изменения сохраняются автоматически; образ для сохранения"
    Write-Host "       создаётся при первом сохранении (в течение ~2 минут или при выключении)."
    Write-Host ""
    exit 0
} catch {
    Write-Host ""
    Write-Host "ОШИБКА: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
