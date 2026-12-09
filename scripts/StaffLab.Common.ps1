# StaffLab.Common.ps1
# Shared settings and helper functions. The other scripts load this file with
# a dot (. .\StaffLab.Common.ps1), so you never run it on its own.

Import-Module ActiveDirectory -ErrorAction Stop

$LabOUName = 'Staff-Lab'
$RepoRoot  = Split-Path -Parent $PSScriptRoot
$ConfigDir = Join-Path $RepoRoot 'config'
$LogFile   = Join-Path $RepoRoot 'logs\actions-log.csv'

# Distinguished name of the Staff-Lab OU, e.g. OU=Staff-Lab,DC=ASC,DC=SLC
function Get-StaffLabDN {
    "OU=$LabOUName,$((Get-ADDomain).DistinguishedName)"
}

# Reads config\roles.csv and returns a table of Role -> list of group names.
function Get-RoleGroupMap {
    $map = @{}
    foreach ($r in Import-Csv -Path (Join-Path $ConfigDir 'roles.csv') -Encoding UTF8) {
        $map[$r.Role.Trim()] = @($r.Groups -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    $map
}

# Reads config\sites.csv and returns the list of site names.
function Get-SiteList {
    @(Import-Csv -Path (Join-Path $ConfigDir 'sites.csv') -Encoding UTF8 | ForEach-Object { $_.Site.Trim() })
}

# Adds one line to logs\actions-log.csv. Does nothing during a -WhatIf dry run.
# Never pass a password to this function.
function Write-ActionLog {
    param(
        [string]$Action,
        [string]$Account,
        [string]$Result,
        [string]$Detail = ''
    )
    if ($WhatIfPreference) { return }

    $dir = Split-Path -Parent $LogFile
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -WhatIf:$false | Out-Null }

    [pscustomobject]@{
        Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        RunBy     = "$env:USERDOMAIN\$env:USERNAME"
        Action    = $Action
        Account   = $Account
        Result    = $Result
        Detail    = $Detail
    } | Export-Csv -Path $LogFile -Append -NoTypeInformation -Encoding UTF8 -WhatIf:$false
}

# Builds a username like first.last. Accents are removed (Emilie Cote -> emilie.cote),
# anything that is not a letter is dropped (O'Brien -> obrien), and a number is
# added if the name is already taken (john.smith, john.smith2, ...).
# $Reserved holds names already given out earlier in the same run.
function New-StaffUsername {
    param(
        [string]$FirstName,
        [string]$LastName,
        [hashtable]$Reserved = @{}
    )
    $clean = {
        param($s)
        $s = $s.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
        ($s.ToLower() -replace '[^a-z]', '')
    }
    $base = "$(& $clean $FirstName).$(& $clean $LastName)"
    if ($base.Length -gt 18) { $base = $base.Substring(0, 18) }   # sAMAccountName limit is 20

    $sam = $base
    $n = 2
    while ($Reserved.ContainsKey($sam) -or (Get-ADUser -Filter "SamAccountName -eq '$sam'")) {
        $sam = "$base$n"
        $n++
    }
    $sam
}

# Random temporary password that meets the default AD complexity rules
# (upper, lower, number, symbol). Look-alike characters (0/O, 1/l/I) are left out
# so the password is easy to read off a handout.
function New-TempPassword {
    param([int]$Length = 14)
    $upper  = 'ABCDEFGHJKLMNPQRSTUVWXYZ'.ToCharArray()
    $lower  = 'abcdefghijkmnopqrstuvwxyz'.ToCharArray()
    $digit  = '23456789'.ToCharArray()
    $symbol = '!@#$%*?'.ToCharArray()
    $all    = $upper + $lower + $digit + $symbol

    $chars  = @(($upper | Get-Random), ($lower | Get-Random), ($digit | Get-Random), ($symbol | Get-Random))
    $chars += 1..($Length - 4) | ForEach-Object { $all | Get-Random }
    -join ($chars | Sort-Object { Get-Random })
}
