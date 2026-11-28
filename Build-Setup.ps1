param([Parameter(Mandatory)][string]$Application, [Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$app = (Resolve-Path -LiteralPath $Application).Path
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$scratch = Join-Path ([IO.Path]::GetTempPath()) ('CacheTickrMsi-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    $cab = Join-Path $scratch 'payload.cab'
    $payload = Join-Path $scratch 'CacheTickrExe'
    Copy-Item -LiteralPath $app -Destination $payload
    & makecab.exe $payload $cab | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Cabinet creation failed.' }

    $installer = New-Object -ComObject WindowsInstaller.Installer
    $dbPath = [IO.Path]::Combine($scratch, 'CacheTickr.msi')
    $db = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($dbPath, 3))
    function Add-Table([string]$Table, [string]$Columns, [string]$Types, [string]$Keys, [string[]]$Rows) {
        $file = "$Table.idt"
        $content = @($Columns, $Types, "$Table|$Keys") + $Rows
        [IO.File]::WriteAllLines((Join-Path $scratch $file), ($content -replace '\|', "`t"), [Text.Encoding]::ASCII)
        $db.GetType().InvokeMember('Import', 'InvokeMethod', $null, $db, @([string]::Concat($scratch, ''), [string]::Concat($file, '')))
    }

    Add-Table Property 'Property|Value' 's72|l0' 'Property' @(
        'ProductName|CacheTickr', 'ProductVersion|1.0.1', 'Manufacturer|Yankee1one',
        'ProductLanguage|1033', 'ProductCode|{79A90CD0-C876-4A91-83D6-A7959DAE4BB2}',
        'UpgradeCode|{C250BB6C-C04D-4FB1-9B5E-BE0963333F97}', 'MSIINSTALLPERUSER|1', 'ALLUSERS|2', 'SecureCustomProperties|CACHE_TICKR_OLDER'
    )
    Add-Table Directory 'Directory|Directory_Parent|DefaultDir' 's72|S72|l255' 'Directory' @(
        'TARGETDIR||SourceDir', 'LocalAppDataFolder|TARGETDIR|.', 'INSTALLDIR|LocalAppDataFolder|CacheTickr',
        'ProgramMenuFolder|TARGETDIR|.'
    )
    Add-Table Component 'Component|ComponentId|Directory_|Attributes|Condition|KeyPath' 's72|S38|s72|i2|S255|S72' 'Component' @(
        'App|{9B1822B9-CB5B-4352-BB71-A77000782654}|INSTALLDIR|0||CacheTickrExe',
        'Menu|{509247E1-F7D7-493A-819C-CFA628DA5155}|ProgramMenuFolder|4||MenuRegistered'
    )
    Add-Table Registry 'Registry|Root|Key|Name|Value|Component_' 's72|i2|l255|L255|L0|s72' 'Registry' @(
        'MenuRegistered|1|Software\CacheTickr|Installed|#1|Menu'
    )
    Add-Table Feature 'Feature|Feature_Parent|Title|Description|Display|Level|Directory_|Attributes' 's38|S38|L64|L255|I2|i2|S72|i2' 'Feature' @(
        'Main||CacheTickr||1|1|INSTALLDIR|0'
    )
    Add-Table FeatureComponents 'Feature_|Component_' 's38|s72' 'Feature_|Component_' @('Main|App','Main|Menu')
    $bytes = (Get-Item -LiteralPath $app).Length
    Add-Table File 'File|Component_|FileName|FileSize|Version|Language|Attributes|Sequence' 's72|s72|l255|i4|S72|S20|I2|i2' 'File' @(
        "CacheTickrExe|App|CacheTickr.exe|$bytes|||16384|1"
    )
    Add-Table Media 'DiskId|LastSequence|DiskPrompt|Cabinet|VolumeLabel|Source' 'i2|i2|L64|S255|S32|S72' 'DiskId' @('1|1||#payload.cab||')
    Add-Table Shortcut 'Shortcut|Directory_|Name|Component_|Target|Arguments|Description|Hotkey|Icon_|IconIndex|ShowCmd|WkDir' 's72|s72|l128|s72|s72|S255|L255|I2|S72|I2|I2|S72' 'Shortcut' @(
        'CacheTickr|ProgramMenuFolder|CacheTickr|Menu|[#CacheTickrExe]||CacheTickr|||||INSTALLDIR'
    )
    Add-Table Upgrade 'UpgradeCode|VersionMin|VersionMax|Language|Attributes|Remove|ActionProperty' 's38|S20|S20|S255|i4|S255|s72' 'UpgradeCode|VersionMin|VersionMax|Language|Attributes' @(
        '{C250BB6C-C04D-4FB1-9B5E-BE0963333F97}||1.0.1||0||CACHE_TICKR_OLDER'
    )
    Add-Table CustomAction 'Action|Type|Source|Target|ExtendedType' 's72|i2|S72|S255|I4' 'Action' @(
        'LaunchCacheTickr|210|CacheTickrExe||'
    )
    Add-Table Dialog 'Dialog|HCentering|VCentering|Width|Height|Attributes|Title|Control_First|Control_Default|Control_Cancel' 's72|i2|i2|i2|i2|i4|L128|s50|S50|S50' 'Dialog' @(
        'FinishDialog|50|50|310|117|3|CacheTickr Setup|Launch|Finish|Finish'
    )
    Add-Table Control 'Dialog_|Control|Type|X|Y|Width|Height|Attributes|Property|Text|Control_Next|Help' 's72|s50|s20|i2|i2|i2|i2|i4|S50|L0|S50|L50' 'Dialog_|Control' @(
        'FinishDialog|Status|Text|15|14|280|20|3||CacheTickr was installed successfully.||',
        'FinishDialog|Launch|CheckBox|15|44|280|17|3|LAUNCH_CACHETICKR|Launch CacheTickr|Finish|',
        'FinishDialog|Finish|PushButton|230|88|65|18|3||Finish|Launch|'
    )
    Add-Table CheckBox 'Property|Value' 's72|l64' 'Property' @('LAUNCH_CACHETICKR|1')
    Add-Table ControlEvent 'Dialog_|Control_|Event|Argument|Condition|Ordering' 's72|s50|s50|l255|S255|I2' 'Dialog_|Control_|Event|Argument|Condition' @(
        'FinishDialog|Finish|DoAction|LaunchCacheTickr|LAUNCH_CACHETICKR = 1|1',
        'FinishDialog|Finish|EndDialog|Return|1|2'
    )
    Add-Table InstallUISequence 'Action|Condition|Sequence' 's72|S255|I2' 'Action' @(
        'FindRelatedProducts||25','CostInitialize||800','FileCost||900','CostFinalize||1000',
        'ExecuteAction||1300','FinishDialog|NOT Installed|-1'
    )
    Add-Table InstallExecuteSequence 'Action|Condition|Sequence' 's72|S255|I2' 'Action' @(
        'FindRelatedProducts||25','CostInitialize||800','FileCost||900','CostFinalize||1000','InstallValidate||1400',
        'InstallInitialize||1500','RemoveExistingProducts|CACHE_TICKR_OLDER|1510','ProcessComponents||1600','UnpublishFeatures||1800',
        'RemoveRegistryValues||2600','RemoveShortcuts||3200','RemoveFiles||3500',
        'InstallFiles||4000','CreateShortcuts||4500','WriteRegistryValues||5000',
        'RegisterUser||6000','RegisterProduct||6100','PublishFeatures||6300',
        'PublishProduct||6400','InstallFinalize||6600'
    )
    $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @('INSERT INTO `_Streams` (`Name`, `Data`) VALUES (?, ?)'))
    $row = $installer.GetType().InvokeMember('CreateRecord', 'InvokeMethod', $null, $installer, @(2))
    $row.GetType().InvokeMember('StringData', 'SetProperty', $null, $row, @(1, 'payload.cab'))
    $row.GetType().InvokeMember('SetStream', 'InvokeMethod', $null, $row, @(2, [IO.Path]::Combine($scratch, 'payload.cab')))
    $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, @($row))
    $view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, @())

    $summary = $db.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $db, @(12))
    $metadata = @{ 1=1252; 2='Installation Database'; 3='CacheTickr'; 4='Yankee1one'; 7='Intel;1033'; 9=([guid]::NewGuid().ToString('B').ToUpperInvariant()); 14=300; 15=10 }
    foreach ($number in $metadata.Keys) {
        $summary.GetType().InvokeMember('Property', 'SetProperty', $null, $summary, @([int]$number, $metadata[$number].PSObject.BaseObject))
    }
    $summary.GetType().InvokeMember('Persist', 'InvokeMethod', $null, $summary, @())
    $db.GetType().InvokeMember('Commit', 'InvokeMethod', $null, $db, @())
    Copy-Item -LiteralPath (Join-Path $scratch 'CacheTickr.msi') -Destination $outputPath
}
finally {
    foreach ($com in @($summary,$row,$view,$db,$installer)) {
        if ($com) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($com) }
    }
    if ([IO.Path]::GetDirectoryName($scratch) -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
