# Staff Account Automation

**What it is:** A set of PowerShell scripts that create and shut off staff accounts in Active Directory. I built and tested it in a Windows Server home lab for a public-sector organization with several sites.

**The challenge it addresses:** Large public-sector employers, such as correctional services, are short on front-line staff and are hiring steadily. Much of that hiring is temporary, or "term", staff. Every new hire needs an account in the right place with the right access. Every term employee's account should stop working when the term ends, instead of staying open. Doing this by hand for each person is slow and easy to get wrong.

**What it does:**
- **Onboards new hires from a CSV.** Each account is created in the OU for the person's site, with a random temporary password that must be changed at first logon.
- **Gives access by role.** Each person is added to the security groups for their role, which are listed in `config/roles.csv`. You can edit that list without touching the code.
- **Handles term employees.** If an end date is given, the account expires automatically after the person's last day.
- **Offboards leavers.** The script disables the account, removes all of its groups, stamps the date, moves it to a "Disabled Users" OU and logs every action. It refuses to touch any account outside the lab OU.
- **Has a `-WhatIf` dry run on every script.** It shows exactly what would change before anything is changed.

**How to run it** (on a domain controller, in Windows PowerShell 5.1, signed in as a domain admin):

```powershell
cd C:\staff-account-automation\scripts
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass   # this window only
Get-ChildItem .. -Recurse | Unblock-File                     # if the files were downloaded

.\Setup-StaffLab.ps1                                              # 1. build the Staff-Lab OUs and groups
.\New-StaffAccount.ps1 -CsvPath ..\samples\new-hires.csv -WhatIf   # 2. dry run
.\New-StaffAccount.ps1 -CsvPath ..\samples\new-hires.csv           # 3. onboard
.\Remove-StaffAccess.ps1 -SamAccountName marc.gagnon                # 4. offboard one person
```

---

## Requirements

- A lab Active Directory domain (any domain name works; the scripts read it automatically)
- Windows PowerShell 5.1 with the ActiveDirectory module (installed on every domain controller, or through RSAT)
- An account allowed to create OUs, users and groups

## What's in the repository

| Path | What it is |
|---|---|
| `scripts/Setup-StaffLab.ps1` | Creates `OU=Staff-Lab` with one OU per site, a `Groups` OU with the role groups, and a `Disabled Users` OU. Safe to run more than once. |
| `scripts/New-StaffAccount.ps1` | Onboarding from a CSV. |
| `scripts/Remove-StaffAccess.ps1` | Offboarding by username or from a CSV. |
| `scripts/Remove-StaffLab.ps1` | Cleanup: deletes `OU=Staff-Lab` and everything in it, after asking you to confirm. |
| `scripts/StaffLab.Common.ps1` | Shared settings and helper functions (usernames, passwords, logging). |
| `config/sites.csv` | Sites, one OU each. |
| `config/roles.csv` | Role to group list. Separate groups with `;`. |
| `samples/new-hires.csv` | Seven made-up new hires, including term staff, an accented name and two people named John Smith. |
| `samples/test-bad-rows.csv` | Rows that should be rejected (unknown site, unknown role, bad date, date in the past). |
| `samples/leavers.csv` | Two made-up leavers for the offboarding script. |

## New-hire CSV format

```
FirstName,LastName,Site,Role,EndDate
Marc,Gagnon,East Site,Correctional Officer,2027-06-30
Sarah,Thompson,North Site,Correctional Officer,
```

- `Site` must match a line in `config/sites.csv`, and `Role` must match a line in `config/roles.csv`.
- Leave `EndDate` blank for indeterminate staff. For term staff, use the format `yyyy-MM-dd`.
- If you edit the file in Excel, save it as **CSV UTF-8** so accented names (Émilie Côté) come through correctly.

Usernames are built as `first.last`. Accents are removed and characters like apostrophes are dropped (`liam.obrien`). If a name is already taken, a number is added (`john.smith`, `john.smith2`).

## Safety and passwords

- **No passwords are stored in this repository.** Each new account gets a random temporary password, and the user must change it at first logon. The temporary passwords are written only to a handout file in your `Documents\Staff-Lab-Handouts` folder, outside the repository. They are never shown on screen or written to the log.
- **Offboarding only works inside `OU=Staff-Lab`.** Any account outside it is refused.
- **Accounts are disabled, not deleted,** so an offboarded account can be restored.
- **Every change is logged** to `logs/actions-log.csv`: who ran it, when, what changed and the result. The `logs/` folder is in `.gitignore`.

## Cleanup

```powershell
.\Remove-StaffLab.ps1
```

This deletes `OU=Staff-Lab` and everything the project created. Nothing else in the domain is touched.

## Note

This is a student home-lab project. All names in the sample files are made up.
