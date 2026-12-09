<#
.SYNOPSIS
    Offboarding: shuts off a departing staff member's access.

.DESCRIPTION
    For each account, the script:
      1. Disables the account.
      2. Removes it from all of its groups.
      3. Stamps the date and who did it in the account's description.
      4. Moves it to OU=Disabled Users,OU=Staff-Lab.
      5. Logs what it did, including the groups that were removed,
         to logs\actions-log.csv.

    Safety check: the script refuses to touch any account that is not inside
    the Staff-Lab OU, so a typo can never hit a real or administrator account.
    The account is disabled, not deleted, so it can be restored if needed.

.PARAMETER SamAccountName
    One username to offboard, e.g. marc.gagnon

.PARAMETER CsvPath
    A CSV with a SamAccountName column, to offboard several people at once.

.EXAMPLE
    .\Remove-StaffAccess.ps1 -SamAccountName marc.gagnon -WhatIf
    .\Remove-StaffAccess.ps1 -CsvPath ..\samples\leavers.csv
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'One')]
param(
    [Parameter(Mandatory, ParameterSetName = 'One')]
    [string]$SamAccountName,

    [Parameter(Mandatory, ParameterSetName = 'List')]
    [string]$CsvPath
)

. "$PSScriptRoot\StaffLab.Common.ps1"

$labDN      = Get-StaffLabDN
$disabledOU = "OU=Disabled Users,$labDN"
$today      = Get-Date -Format 'yyyy-MM-dd'

if ($PSCmdlet.ParameterSetName -eq 'List') {
    $names = @(Import-Csv -Path $CsvPath -Encoding UTF8 | ForEach-Object { $_.SamAccountName })
}
else {
    $names = @($SamAccountName)
}

foreach ($sam in $names) {
    $sam = "$sam".Trim()

    # Only plain usernames (letters, numbers, dot, dash, underscore)
    if ($sam -notmatch '^[A-Za-z0-9._-]+$') {
        Write-Warning "Skipped '$sam': not a valid username."
        Write-ActionLog -Action 'Offboard' -Account $sam -Result 'Skipped' -Detail 'Invalid username'
        continue
    }

    $user = Get-ADUser -Filter "SamAccountName -eq '$sam'" -Properties MemberOf, Description
    if (-not $user) {
        Write-Warning "Skipped '$sam': no such account."
        Write-ActionLog -Action 'Offboard' -Account $sam -Result 'Skipped' -Detail 'Account not found'
        continue
    }

    # ---- Safety check: Staff-Lab accounts only ----
    if ($user.DistinguishedName -notlike "*,$labDN") {
        Write-Warning "REFUSED '$sam': account is outside $LabOUName ($($user.DistinguishedName))."
        Write-ActionLog -Action 'Offboard' -Account $sam -Result 'Refused' -Detail 'Outside Staff-Lab OU'
        continue
    }
    if ($user.DistinguishedName -like "*,$disabledOU") {
        Write-Warning "Skipped '$sam': already offboarded."
        continue
    }

    $groups     = @($user.MemberOf)
    $groupNames = @($groups | ForEach-Object { ($_ -split ',')[0] -replace '^CN=', '' })

    if ($PSCmdlet.ShouldProcess($sam, "Disable, remove from groups [$($groupNames -join ', ')], move to Disabled Users")) {
        try {
            Disable-ADAccount -Identity $user -ErrorAction Stop
            if ($groups.Count -gt 0) {
                Remove-ADPrincipalGroupMembership -Identity $user -MemberOf $groups -Confirm:$false -ErrorAction Stop
            }
            Set-ADUser -Identity $user -Description "Offboarded $today by $env:USERNAME (was: $($user.Description))" -ErrorAction Stop
            Move-ADObject -Identity $user.DistinguishedName -TargetPath $disabledOU -ErrorAction Stop

            Write-Host "Offboarded: $sam (removed from $($groupNames.Count) groups)" -ForegroundColor Green
            Write-ActionLog -Action 'Offboard' -Account $sam -Result 'Offboarded' `
                -Detail "Disabled; removed groups=$($groupNames -join ','); moved to Disabled Users"
        }
        catch {
            Write-Warning "$sam failed: $($_.Exception.Message)"
            Write-ActionLog -Action 'Offboard' -Account $sam -Result 'Failed' -Detail $_.Exception.Message
        }
    }
}
