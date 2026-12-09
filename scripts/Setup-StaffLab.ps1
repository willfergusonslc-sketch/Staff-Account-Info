<#
.SYNOPSIS
    Creates the Staff-Lab OU structure and role groups used by the other scripts.

.DESCRIPTION
    Safe to run more than once: anything that already exists is skipped.
    Creates:
        OU=Staff-Lab
            OU=<one per site in config\sites.csv>
            OU=Groups          (one security group per group named in config\roles.csv)
            OU=Disabled Users  (where offboarded accounts are moved)

.EXAMPLE
    .\Setup-StaffLab.ps1 -WhatIf     # show what would be created
    .\Setup-StaffLab.ps1             # create it
#>
[CmdletBinding(SupportsShouldProcess)]
param()

. "$PSScriptRoot\StaffLab.Common.ps1"

$domainDN = (Get-ADDomain).DistinguishedName
$labDN    = Get-StaffLabDN
$groupsOU = "OU=Groups,$labDN"

# OUs to create, parent first
$ous = @(@{ Name = $LabOUName; Path = $domainDN })
foreach ($site in Get-SiteList) { $ous += @{ Name = $site; Path = $labDN } }
$ous += @{ Name = 'Groups';         Path = $labDN }
$ous += @{ Name = 'Disabled Users'; Path = $labDN }

foreach ($ou in $ous) {
    $dn = "OU=$($ou.Name),$($ou.Path)"
    if (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'") {
        Write-Host "Already exists: $dn" -ForegroundColor DarkGray
        continue
    }
    if ($PSCmdlet.ShouldProcess($dn, 'Create OU')) {
        New-ADOrganizationalUnit -Name $ou.Name -Path $ou.Path -ErrorAction Stop
        Write-Host "Created OU:    $dn" -ForegroundColor Green
        Write-ActionLog -Action 'Setup' -Account $dn -Result 'Created OU'
    }
}

# One security group for every group named in roles.csv
$groupNames = (Get-RoleGroupMap).Values | ForEach-Object { $_ } | Sort-Object -Unique
foreach ($g in $groupNames) {
    if (Get-ADGroup -Filter "Name -eq '$g'") {
        Write-Host "Already exists: group $g" -ForegroundColor DarkGray
        continue
    }
    if ($PSCmdlet.ShouldProcess("$g in $groupsOU", 'Create security group')) {
        New-ADGroup -Name $g -Path $groupsOU -GroupScope Global -GroupCategory Security `
            -Description 'Staff-Lab role group' -ErrorAction Stop
        Write-Host "Created group: $g" -ForegroundColor Green
        Write-ActionLog -Action 'Setup' -Account $g -Result 'Created group'
    }
}
