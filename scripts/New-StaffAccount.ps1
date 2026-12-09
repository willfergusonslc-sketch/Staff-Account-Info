<#
.SYNOPSIS
    Onboarding: creates AD accounts for new staff from a CSV file.

.DESCRIPTION
    For each person in the CSV, the script:
      1. Checks the row (known site, known role, valid end date). Bad rows are
         skipped with a warning instead of stopping the whole run.
      2. Builds a username (first.last, with a number added if it is taken).
      3. Creates the account in the OU for the person's site, with a random
         temporary password that must be changed at first logon.
      4. Adds the account to the groups for the person's role (config\roles.csv).
      5. For term employees (EndDate filled in), sets the account to expire at
         the end of their last day.

    Temporary passwords are saved to a handout file in your Documents folder,
    OUTSIDE this repository. They are never shown on screen or written to the log.

.PARAMETER CsvPath
    CSV with the columns FirstName, LastName, Site, Role, EndDate.
    Leave EndDate blank for indeterminate (permanent) staff, otherwise use yyyy-MM-dd.
    Save it as "CSV UTF-8" so accented names come through correctly.

.EXAMPLE
    .\New-StaffAccount.ps1 -CsvPath ..\samples\new-hires.csv -WhatIf
    .\New-StaffAccount.ps1 -CsvPath ..\samples\new-hires.csv
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$CsvPath
)

. "$PSScriptRoot\StaffLab.Common.ps1"

$labDN       = Get-StaffLabDN
$dnsRoot     = (Get-ADDomain).DNSRoot
$roleMap     = Get-RoleGroupMap
$rows        = Import-Csv -Path $CsvPath -Encoding UTF8
$created     = @()
$usedThisRun = @{}

foreach ($row in $rows) {
    $first = "$($row.FirstName)".Trim()
    $last  = "$($row.LastName)".Trim()
    $site  = "$($row.Site)".Trim()
    $role  = "$($row.Role)".Trim()
    $label = "$first $last"

    # ---- 1. Check the row before changing anything ----
    if (-not $first -or -not $last) {
        Write-Warning "Row skipped: first or last name is missing."
        Write-ActionLog -Action 'Onboard' -Account $label -Result 'Skipped' -Detail 'Missing name'
        continue
    }

    $siteOU = "OU=$site,$labDN"
    if (-not $site -or -not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$siteOU'")) {
        Write-Warning "$label skipped: site '$site' has no OU under $LabOUName."
        Write-ActionLog -Action 'Onboard' -Account $label -Result 'Skipped' -Detail "Unknown site '$site'"
        continue
    }

    if (-not $roleMap.ContainsKey($role)) {
        Write-Warning "$label skipped: role '$role' is not in config\roles.csv."
        Write-ActionLog -Action 'Onboard' -Account $label -Result 'Skipped' -Detail "Unknown role '$role'"
        continue
    }

    $endDate = $null
    $expires = $null
    $endText = "$($row.EndDate)".Trim()
    if ($endText) {
        try {
            $endDate = [datetime]::ParseExact($endText, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        }
        catch {
            Write-Warning "$label skipped: EndDate '$endText' is not in yyyy-MM-dd format."
            Write-ActionLog -Action 'Onboard' -Account $label -Result 'Skipped' -Detail "Bad EndDate '$endText'"
            continue
        }
        if ($endDate -lt (Get-Date).Date) {
            Write-Warning "$label skipped: EndDate $endText is already in the past."
            Write-ActionLog -Action 'Onboard' -Account $label -Result 'Skipped' -Detail "EndDate in the past"
            continue
        }
        # AD expires the account AT this moment, so use midnight after the last day of the term.
        $expires = $endDate.AddDays(1)
    }

    # ---- 2. Username ----
    $sam = New-StaffUsername -FirstName $first -LastName $last -Reserved $usedThisRun
    $usedThisRun[$sam] = $true
    # Two people with the same name in one OU would clash, so add the username to the display name.
    $name = if ($sam -match '\d$') { "$first $last ($sam)" } else { "$first $last" }

    if ($endDate) { $type = "Term employee - account expires after $($endDate.ToString('yyyy-MM-dd'))" }
    else          { $type = 'Indeterminate employee' }
    $groups = $roleMap[$role]

    # ---- 3 to 5. Create the account, add groups, set expiry ----
    if ($PSCmdlet.ShouldProcess("$sam in $siteOU", "Create account [$role; groups: $($groups -join ', '); $type]")) {
        $tempPassword = New-TempPassword
        try {
            $params = @{
                Name                  = $name
                GivenName             = $first
                Surname               = $last
                DisplayName           = "$first $last"
                SamAccountName        = $sam
                UserPrincipalName     = "$sam@$dnsRoot"
                Path                  = $siteOU
                Title                 = $role
                Office                = $site
                Description           = $type
                AccountPassword       = (ConvertTo-SecureString $tempPassword -AsPlainText -Force)
                ChangePasswordAtLogon = $true
                Enabled               = $true
                ErrorAction           = 'Stop'
            }
            if ($expires) { $params.AccountExpirationDate = $expires }

            New-ADUser @params
            Add-ADPrincipalGroupMembership -Identity $sam -MemberOf $groups -ErrorAction Stop

            $expiryText = if ($endDate) { $endDate.ToString('yyyy-MM-dd') } else { 'Never' }
            $created += [pscustomobject]@{
                Name         = "$first $last"
                Username     = $sam
                TempPassword = $tempPassword
                Site         = $site
                Role         = $role
                Groups       = $groups -join ', '
                LastDay      = $expiryText
            }
            Write-Host "Created: $sam ($role, $site)" -ForegroundColor Green
            Write-ActionLog -Action 'Onboard' -Account $sam -Result 'Created' `
                -Detail "Site=$site; Role=$role; Groups=$($groups -join ','); LastDay=$expiryText"
        }
        catch {
            Write-Warning "$label failed: $($_.Exception.Message)"
            Write-ActionLog -Action 'Onboard' -Account $sam -Result 'Failed' -Detail $_.Exception.Message
        }
        finally {
            $tempPassword = $null
        }
    }
}

# ---- Summary (no passwords on screen) and password handout (outside the repo) ----
if ($created.Count -gt 0) {
    Write-Host ''
    Write-Host "Accounts created: $($created.Count)" -ForegroundColor Cyan
    $created | Select-Object Name, Username, Site, Role, LastDay | Format-Table -AutoSize

    $handoutDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Staff-Lab-Handouts'
    if (-not (Test-Path $handoutDir)) { New-Item -ItemType Directory -Path $handoutDir | Out-Null }
    $handoutFile = Join-Path $handoutDir ("new-accounts-{0}.csv" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $created | Select-Object Name, Username, TempPassword, LastDay |
        Export-Csv -Path $handoutFile -NoTypeInformation -Encoding UTF8
    Write-Host "Temporary passwords saved to: $handoutFile" -ForegroundColor Yellow
    Write-Host 'Hand them out securely, then delete that file.' -ForegroundColor Yellow
}
