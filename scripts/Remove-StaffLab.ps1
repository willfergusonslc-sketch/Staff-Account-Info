<#
.SYNOPSIS
    Cleanup: deletes the Staff-Lab OU and everything this project created.

.DESCRIPTION
    Removes OU=Staff-Lab with all of its users, groups and child OUs, so the lab
    domain goes back to how it was before the project. Nothing outside Staff-Lab
    is touched. You will be asked to confirm before anything is deleted.

.EXAMPLE
    .\Remove-StaffLab.ps1 -WhatIf
    .\Remove-StaffLab.ps1
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param()

. "$PSScriptRoot\StaffLab.Common.ps1"

$labDN = Get-StaffLabDN

if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$labDN'")) {
    Write-Host "Nothing to remove: $labDN does not exist."
    return
}

if ($PSCmdlet.ShouldProcess($labDN, 'Delete the Staff-Lab OU and EVERYTHING inside it')) {
    # OUs are protected from accidental deletion by default; switch that off first.
    Get-ADOrganizationalUnit -SearchBase $labDN -Filter * |
        Set-ADObject -ProtectedFromAccidentalDeletion $false
    Remove-ADOrganizationalUnit -Identity $labDN -Recursive -Confirm:$false
    Write-Host "Removed $labDN" -ForegroundColor Green
}
