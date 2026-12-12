# Lab 12 -- Onboarding, twice

Pair: <Surname> / <Partner>  Driver first half: <Surname>
Machine: `osarch-ubuntu` (Ubuntu Server 24.04, bash) + `osarch-win11` (Windows 11, Windows PowerShell 5.1)
Date: 12.12.2026

## Target end state (written before the code)

Input: username, full name, department -- all parameters, nothing hard-coded.
Example: `a.nurlanova`, "Aigerim Nurlanova", `finance`.

| | Linux | Windows |
|---|---|---|
| Account | `a.nurlanova`, comment = full name, shell `/bin/bash` | local user `a.nurlanova`, FullName, Description "finance staff" |
| Primary group | private group `a.nurlanova` | -- |
| Groups | `staff`, `dept-finance` | `Users`, `Dept-finance` |
| Never | `sudo`, `adm`, `wheel`, `root` | `Administrators`, `Remote Desktop Users` |
| Home | `/home/a.nurlanova`, owner user, mode `0750` | `C:\Home\a.nurlanova`, inheritance off: user + Administrators + SYSTEM Full Control, nobody else |
| Shared folder | `/srv/dept/finance`, group `dept-finance`, mode `2770` (setgid: new files stay in the group) | `C:\Dept\finance`, `Dept-finance` Modify |
| Password | locked until helpdesk sets a temporary one; must change at first login; max 90 days, min 1, warn 7 (`chage`) | temporary, typed at a prompt (never on the command line); must change at next logon; expires |

**Why these groups -- least privilege.** A new employee needs to log in, own
their home and share files with their own department. `Users` / `staff` gives the
first, the department group gives the third, and nothing else is granted. No admin
group "so it works": if something fails without admin rights, that is a missing
permission to grant specifically, not a reason to grant everything. Home is `0750`,
not the Ubuntu default `0755`, so colleagues cannot read each other's files.


## What I did

Both runs over SSH from the host into the guests; nothing touched the host's own accounts.
The temporary password is generated inside the run and never printed or saved
(Linux: `openssl rand` into `chpasswd`; Windows: `Get-Random` into a `SecureString`
passed to `-Password`).

```bash
# Linux (osarch-ubuntu)
snapshot > linux-before.txt        # getent passwd (uid>=1000), staff/dept-*/sudo/adm groups, ls -ld /home/* /srv/dept/*
sudo ./onboard.sh a.nurlanova "Aigerim Nurlanova" finance
tmp=$(openssl rand -base64 12); echo "a.nurlanova:$tmp" | sudo chpasswd; unset tmp
sudo chage --lastday 0 a.nurlanova # chpasswd resets the "last change" date, so force the change again
snapshot > linux-after.txt; id a.nurlanova; sudo -l -U a.nurlanova; diff before after
sudo ./onboard.sh a.nurlanova "Aigerim Nurlanova" finance   # second run
```

```powershell
# Windows (osarch-win11, elevated)
powershell -ExecutionPolicy Bypass -File snap12.ps1 > windows-before.txt   # Get-LocalUser, every group's members, icacls under C:\Home, C:\Dept
.\onboard.ps1 -UserName a.nurlanova -FullName "Aigerim Nurlanova" -Department finance -Password $sec
powershell -ExecutionPolicy Bypass -File snap12.ps1 > windows-after.txt
.\onboard.ps1 -UserName a.nurlanova -FullName "Aigerim Nurlanova" -Department finance -Password $sec   # second run
```

## Result

**Linux** ([before](evidence/linux-before.txt) -> [run](evidence/linux-run.txt) -> [after](evidence/linux-after.txt)), the diff:

```
> a.nurlanova:x:1001:1002:Aigerim Nurlanova:/home/a.nurlanova:/bin/bash
< staff:x:50:
> staff:x:50:a.nurlanova
> dept-finance:x:1001:a.nurlanova
> drwxr-x--- 2 a.nurlanova a.nurlanova  4096 Dec 12 18:24 /home/a.nurlanova
> drwxrws--- 2 root        dept-finance 4096 Dec 12 18:24 /srv/dept/finance
```

`id`: `groups=1002(a.nurlanova),50(staff),1001(dept-finance)` -- no `sudo`, no `adm`;
`sudo -l -U a.nurlanova`: "not allowed to run sudo". `chage -l`: password must be changed,
min 1 / max 90 / warn 7 days. Home `0750`, shared folder `2770` with the setgid bit (`s`).

**Windows** ([before](evidence/windows-before.txt) -> [run](evidence/windows-run.txt) -> [after](evidence/windows-after.txt)), the diff:

```
+a.nurlanova           True Aigerim Nurlanova finance staff
+Dept-finance                         DESKTOP-3CKTF0G\a.nurlanova
-Users                                NT AUTHORITY\Authenticated Users, NT AUTHORITY\INTERACTIVE
+Users                                DESKTOP-3CKTF0G\a.nurlanova, NT AUTHORITY\Authenticated Users, NT AUTHORITY\INTERACTIVE
+C:\Home\a.nurlanova DESKTOP-3CKTF0G\a.nurlanova:(OI)(CI)(F)
+                    NT AUTHORITY\SYSTEM:(OI)(CI)(F)
+                    BUILTIN\Administrators:(OI)(CI)(F)
+C:\Dept\finance DESKTOP-3CKTF0G\Dept-finance:(OI)(CI)(M)
```

`net user`: Local Group Memberships `*Dept-finance *Users` (not Administrators), Password
required Yes, Password expires 23.01.2027 -- 42 days, the guest's default maximum age, not
the 90 days I set on Linux. ADSI: `PasswordExpired = 1` (must change at next logon),
`PASSWD_NOTREQD` off. The "Password expires" date is not fixed: while the user still has to
change the password, `net user` shows "Password last set" as *now* and counts 42 days from
that -- at 01:24:57 and 01:26:08 it printed two different dates a minute apart. The home
folder has no inherited entries -- only the user,
SYSTEM and Administrators.

**Second run, both systems** ([evidence/second-run-refusal.txt](evidence/second-run-refusal.txt)):

```
onboard.sh: user 'a.nurlanova' already exists (uid=1001(a.nurlanova) gid=1002(a.nurlanova) groups=1002(a.nurlanova),50(staff),1001(dept-finance)). Nothing was changed. To re-onboard, offboard the account first.
onboard.ps1: user 'a.nurlanova' already exists (enabled: True; groups: Dept-finance, Users). Nothing was changed. To re-onboard, offboard the account first.
```

Exit code 1 on both, and a diff of the state before and after the second run is empty on
both. A leftover `/home/b.leftover` without its user is refused too.

## What did not work the first time

**Windows let the new user have an empty password.** The first Windows run finished
without an error, but `net user a.nurlanova` said `Password required  No`:
`New-LocalUser` leaves the `PASSWD_NOTREQD` flag (0x20) on, so the user could later set
an empty password. I added `/passwordreq:yes` to the existing `net user` call, deleted
the test account, group and folders the first run had made, checked that the "before"
state was identical again, and ran it once more -- now `Password required  Yes` and the
flag is off.

**Windows PowerShell refused to run the scripts.** `powershell -File snap12.ps1`:
"running scripts is disabled on this system" -- the guest's execution policy is the
default `Restricted`. I ran each script with `-ExecutionPolicy Bypass`, which applies to
that one process only, instead of changing the machine policy.

**`chpasswd` undid "must change at first login".** `onboard.sh` sets `chage --lastday 0`,
but setting the temporary password afterwards writes today's date as the last change,
which cancels it (checked on a throwaway user, kept at the end of the run file). The helpdesk step is therefore `chpasswd` followed by
`chage --lastday 0` again; `chage -l` in the run file shows "password must be changed".

Designed around from the start: the built-in group is `Users` in English Windows but
`Пользователи` in Russian Windows, so the script finds it by SID `S-1-5-32-545`, and grants
Administrators / SYSTEM in `icacls` by SID (`*S-1-5-32-544`, `*S-1-5-18`).

## Evidence

- [x] [evidence/linux-before.txt](evidence/linux-before.txt), [evidence/linux-run.txt](evidence/linux-run.txt), [evidence/linux-after.txt](evidence/linux-after.txt)
- [x] [evidence/windows-before.txt](evidence/windows-before.txt), [evidence/windows-run.txt](evidence/windows-run.txt), [evidence/windows-after.txt](evidence/windows-after.txt)
- [x] [evidence/second-run-refusal.txt](evidence/second-run-refusal.txt) -- both systems
- [x] [evidence/linux-result-and-second-run.png](evidence/linux-result-and-second-run.png) -- `id`, `sudo -l`, folders, `chage -l`, the refused second run (console on the host, ssh into the guest)
- [x] [evidence/windows-result-and-second-run.png](evidence/windows-result-and-second-run.png) -- `net user`, `icacls`, the refused second run (elevated PowerShell on the guest)
- [x] [scripts/onboard.sh](scripts/onboard.sh), [scripts/onboard.ps1](scripts/onboard.ps1)
