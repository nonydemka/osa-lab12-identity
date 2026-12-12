#!/usr/bin/env bash
# Lab 12 -- onboard a new employee on Linux (twin of onboard.ps1).
#
#   sudo ./onboard.sh <username> "<Full Name>" <department>
#   e.g. sudo ./onboard.sh a.nurlanova "Aigerim Nurlanova" finance
#
# End state (see README):
#   account   <username>, shell /bin/bash, comment "<Full Name>"
#   groups    primary: <username> (private group); supplementary: staff, dept-<department>
#             never sudo / adm / wheel
#   home      /home/<username>, owner <username>:<username>, mode 0750
#   shared    /srv/dept/<department>, group dept-<department>, mode 2770 (setgid)
#   password  locked until a temporary one is set; must change at first login;
#             max age 90 days, min 1 day, warn 7 days
#
# Running it again for an existing user refuses and changes nothing.
set -euo pipefail

trap 'echo "onboard.sh: failed at line $LINENO: $BASH_COMMAND" >&2' ERR

readonly BASE_GROUP="staff"
readonly FORBIDDEN_GROUPS=("sudo" "adm" "wheel" "root")

die() {
    echo "onboard.sh: $*" >&2
    exit 1
}

usage() {
    echo "usage: sudo $(basename "$0") <username> \"<Full Name>\" <department>" >&2
    exit 2
}

[[ $# -eq 3 ]] || usage
user="$1"
fullname="$2"
dept="$3"

[[ "$user" =~ ^[a-z_][a-z0-9._-]{0,31}$ ]] || \
    die "'$user' is not a valid username: lower case letters, digits, . _ - ; start with a letter; max 32."
[[ -n "${fullname// /}" ]] || die "full name must not be empty."
[[ "$fullname" != *:* ]] || die "full name must not contain ':'."
[[ "$dept" =~ ^[a-z][a-z0-9-]{1,20}$ ]] || \
    die "'$dept' is not a valid department: lower case letters, digits, '-'; e.g. finance, it, hr."

dept_group="dept-${dept}"
for g in "${FORBIDDEN_GROUPS[@]}"; do
    [[ "$dept_group" != "$g" ]] || die "refusing to use privileged group '$g'."
done

[[ $EUID -eq 0 ]] || die "must run as root (use sudo): creating accounts needs administrative rights."

# --- idempotency: refuse, explain, change nothing ---
if getent passwd "$user" >/dev/null; then
    existing="$(id "$user")"
    die "user '$user' already exists ($existing). Nothing was changed. To re-onboard, offboard the account first."
fi
if [[ -e "/home/$user" ]]; then
    die "/home/$user already exists but no such user does -- leftover from an old account? Nothing was changed; inspect and remove it first."
fi

echo "Onboarding $user ($fullname) into $dept ..."

getent group "$BASE_GROUP" >/dev/null || { groupadd "$BASE_GROUP"; echo "created group $BASE_GROUP"; }
getent group "$dept_group" >/dev/null || { groupadd "$dept_group"; echo "created group $dept_group"; }

useradd --create-home --home-dir "/home/$user" --shell /bin/bash \
    --comment "$fullname" --user-group --groups "$BASE_GROUP,$dept_group" "$user"
chmod 0750 "/home/$user"

shared="/srv/dept/$dept"
if [[ ! -d "$shared" ]]; then
    install -d -m 2770 -o root -g "$dept_group" "$shared"
    echo "created $shared"
fi

# account stays locked (useradd sets '!') until the helpdesk sets a temporary password;
# then it must be changed at first login.
chage --maxdays 90 --mindays 1 --warndays 7 --lastday 0 "$user"

echo "Done. Next step for the helpdesk: sudo passwd $user  (temporary password, forced change at first login)"
id "$user"
chage -l "$user"
