#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Lab 12 -- onboard a new employee on Windows (twin of onboard.sh).
.DESCRIPTION
    End state (see README):
      account   local user <UserName>, full name, description "<Department> staff"
      groups    Users, Dept-<Department>      -- never Administrators
      home      C:\Home\<UserName>, inheritance off: owner Full Control,
                Administrators + SYSTEM Full Control, nobody else
      shared    C:\Dept\<Department>, Dept-<Department> Modify
      password  temporary, entered at the prompt (never on the command line);
                must change at next logon; expires (PasswordNeverExpires = false)
    Running it again for an existing user refuses and changes nothing.
.EXAMPLE
    .\onboard.ps1 -UserName a.nurlanova -FullName "Aigerim Nurlanova" -Department finance
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z][a-zA-Z0-9._-]{0,19}$')]
    [string]$UserName,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$FullName,

    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z][a-z0-9-]{1,20}$')]
    [string]$Department,

    [securestring]$Password
)

$ErrorActionPreference = 'Stop'

try {
    $deptGroup = "Dept-$Department"
    $home_     = "C:\Home\$UserName"
    $shared    = "C:\Dept\$Department"

    # --- idempotency: refuse, explain, change nothing ---
    $existing = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue
    if ($existing) {
        $groups = Get-LocalGroup | Where-Object {
            Get-LocalGroupMember -Group $_ -ErrorAction SilentlyContinue |
                Where-Object Name -like "*\$UserName"
        } | ForEach-Object Name
        Write-Host "onboard.ps1: user '$UserName' already exists (enabled: $($existing.Enabled); groups: $($groups -join ', ')). Nothing was changed. To re-onboard, offboard the account first." -ForegroundColor Red
        exit 1
    }
    if (Test-Path -LiteralPath $home_) {
        Write-Host "onboard.ps1: $home_ already exists but no such user does -- leftover from an old account? Nothing was changed; inspect and remove it first." -ForegroundColor Red
        exit 1
    }

    if (-not $Password) { $Password = Read-Host "Temporary password for $UserName" -AsSecureString }

    Write-Host "Onboarding $UserName ($FullName) into $Department ..."

    if (-not (Get-LocalGroup -Name $deptGroup -ErrorAction SilentlyContinue)) {
        New-LocalGroup -Name $deptGroup -Description "Members of the $Department department" | Out-Null
        Write-Host "created group $deptGroup"
    }

    New-LocalUser -Name $UserName -FullName $FullName -Description "$Department staff" `
        -Password $Password -PasswordNeverExpires:$false -AccountNeverExpires | Out-Null
    # The built-in group is named by SID so this works on non-English Windows (Users = S-1-5-32-545).
    $usersGroup = Get-LocalGroup -SID 'S-1-5-32-545'
    Add-LocalGroupMember -Group $usersGroup -Member $UserName
    Add-LocalGroupMember -Group $deptGroup -Member $UserName

    # must change the temporary password at first logon, and may never set an empty one:
    # New-LocalUser leaves PASSWD_NOTREQD on ("Password required  No" in net user)
    & net.exe user $UserName /logonpasswordchg:yes /passwordreq:yes | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "net user /logonpasswordchg /passwordreq failed (exit $LASTEXITCODE)" }

    # home folder: explicit ACL, no inheritance
    New-Item -ItemType Directory -Path $home_ -Force | Out-Null
    & icacls.exe $home_ /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "${UserName}:(OI)(CI)F" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls on $home_ failed (exit $LASTEXITCODE)" }
    & icacls.exe $home_ /setowner $UserName | Out-Null

    if (-not (Test-Path -LiteralPath $shared)) {
        New-Item -ItemType Directory -Path $shared -Force | Out-Null
        & icacls.exe $shared /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "${deptGroup}:(OI)(CI)M" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "icacls on $shared failed (exit $LASTEXITCODE)" }
        Write-Host "created $shared"
    }

    Write-Host 'Done.'
    Get-LocalUser -Name $UserName | Format-List Name, FullName, Enabled, PasswordExpires, PasswordRequired, UserMayChangePassword
    & net.exe user $UserName
    & icacls.exe $home_
}
catch {
    Write-Host "onboard.ps1: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'The account may be half-created. Check with: Get-LocalUser, Get-LocalGroupMember' -ForegroundColor Yellow
    exit 1
}
