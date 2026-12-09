#!/bin/bash

# run-shellcheck
#
# CIS Debian Hardening
#

#
# Ensure SSH LoginGraceTime is set to one minute or less (Scored)
#

set -e # One error, it's over
set -u # One variable unset, it's over

# shellcheck disable=2034
HARDENING_LEVEL=3
# shellcheck disable=2034
DESCRIPTION="Set Login Grace Time for user login."

PACKAGE='openssh-server'
OPTIONS=''
FILE='/etc/ssh/sshd_config'

# Result of grace_time_status, one of: badmax, absent, invalid, unlimited, high, ok
GRACE_TIME_STATUS=''
# Current value found in FILE and its conversion in seconds
GRACE_TIME_CURRENT=''
GRACE_TIME_CURRENT_SECONDS=''
# Maximum accepted value in seconds
GRACE_TIME_MAX_SECONDS=''

# Same limit as OpenSSH convtime(): any value (or total) >= INT_MAX is invalid
GRACE_TIME_INT_MAX=2147483647

# Convert an OpenSSH time (sshd_config(5) TIME FORMATS) to seconds.
# Accepts a sequence of <n>[unit] with unit in s, m, h, d, w (case insensitive, e.g. 1m30s).
# Like convtime(), a trailing number without unit is in seconds (1m30 = 90 seconds).
# Prints the seconds, returns 1 if the value is invalid or overflows.
time_to_seconds() {
    local l_rest="${1,,}"
    local l_total=0
    local l_num l_unit l_mult l_term

    if [ -z "$l_rest" ]; then
        return 1
    fi
    while [ -n "$l_rest" ]; do
        if ! [[ "$l_rest" =~ ^([0-9]+)([smhdw]?)(.*)$ ]]; then
            return 1
        fi
        l_num="${BASH_REMATCH[1]}"
        l_unit="${BASH_REMATCH[2]}"
        l_rest="${BASH_REMATCH[3]}"
        # A number without unit is only allowed at the end
        if [ -z "$l_unit" ] && [ -n "$l_rest" ]; then
            return 1
        fi
        # Strip leading zeros (avoids octal interpretation) and refuse numbers that are too long
        l_num="${l_num#"${l_num%%[!0]*}"}"
        l_num="${l_num:-0}"
        if [ "${#l_num}" -gt 10 ] || [ "$l_num" -ge "$GRACE_TIME_INT_MAX" ]; then
            return 1
        fi
        case "$l_unit" in
        m) l_mult=60 ;;
        h) l_mult=3600 ;;
        d) l_mult=86400 ;;
        w) l_mult=604800 ;;
        *) l_mult=1 ;;
        esac
        l_term=$((l_num * l_mult))
        l_total=$((l_total + l_term))
        if [ "$l_term" -ge "$GRACE_TIME_INT_MAX" ] || [ "$l_total" -ge "$GRACE_TIME_INT_MAX" ]; then
            return 1
        fi
    done
    echo "$l_total"
}

# Print the first line of FILE that sets keyword $1 (sshd keeps the first occurrence).
# Accepts "Keyword value", "Keyword<TAB>value", "Keyword=value" and a keyword without value.
# Prints nothing if the keyword is absent.
# Note: Include / sshd_config.d and Match blocks are not handled.
get_first_line() {
    $SUDO_CMD grep -Ei "^[[:space:]]*${1}([[:space:]=]|\$)" "$FILE" | head -1 || true
}

# Print the first token following the keyword in line $1, ignoring any trailing comment
get_line_value() {
    sed -E 's/^[[:space:]]*[^[:space:]=]+[[:space:]]*=?[[:space:]]*//; s/[[:space:]#].*$//' <<<"$1"
}

# Set the GRACE_TIME_* globals from parameter $1 and its maximum accepted value $2
grace_time_status() {
    local l_line
    GRACE_TIME_STATUS='ok'
    GRACE_TIME_CURRENT=''
    GRACE_TIME_CURRENT_SECONDS=''
    GRACE_TIME_MAX_SECONDS=''
    if ! GRACE_TIME_MAX_SECONDS=$(time_to_seconds "$2") || [ "$GRACE_TIME_MAX_SECONDS" -le 0 ]; then
        GRACE_TIME_STATUS='badmax'
        return 0
    fi
    l_line=$(get_first_line "$1")
    if [ -z "$l_line" ]; then
        GRACE_TIME_STATUS='absent'
        return 0
    fi
    GRACE_TIME_CURRENT=$(get_line_value "$l_line")
    if ! GRACE_TIME_CURRENT_SECONDS=$(time_to_seconds "$GRACE_TIME_CURRENT"); then
        GRACE_TIME_STATUS='invalid'
    elif [ "$GRACE_TIME_CURRENT_SECONDS" -eq 0 ]; then
        GRACE_TIME_STATUS='unlimited'
    elif [ "$GRACE_TIME_CURRENT_SECONDS" -gt "$GRACE_TIME_MAX_SECONDS" ]; then
        GRACE_TIME_STATUS='high'
    fi
}

# Insert line $1 before the first Match or Include line of FILE, so that it
# stays global and takes precedence; append it at the end of FILE if there is none.
insert_grace_time_line() {
    local l_lineno
    backup_file "$FILE"
    l_lineno=$(grep -nEi -m1 '^[[:space:]]*(Match|Include)([[:space:]=]|$)' "$FILE" | cut -d: -f1 || true)
    if [ -n "$l_lineno" ]; then
        sed -i "${l_lineno}i $1" "$FILE"
    else
        echo "$1" >>"$FILE"
    fi
}

# Replace the first line of FILE that sets keyword $1 by line $2, and delete the next ones
# (comments are kept). Only the first one would be used by sshd anyway.
replace_grace_time_line() {
    local l_re l_ci
    backup_file "$FILE"
    # Case insensitive keyword, any indentation, "=" or blank separator, optional value
    # shellcheck disable=SC2001
    l_ci=$(sed 's/[[:alpha:]]/[\L&\U&]/g' <<<"$1")
    l_re="^[[:space:]]*${l_ci}([[:space:]=].*)?\$"
    sed -i -E "0,/${l_re}/s/${l_re}/${2}/" "$FILE"
    sed -i -E "0,/${l_re}/!{/${l_re}/d}" "$FILE"
}

# This function will be called if the script status is on enabled / audit mode
audit() {
    is_pkg_installed "$PACKAGE"
    if [ "$FNRET" != 0 ]; then
        ok "$PACKAGE is not installed!"
    else
        ok "$PACKAGE is installed"
        for SSH_OPTION in $OPTIONS; do
            SSH_PARAM=$(echo "$SSH_OPTION" | cut -d= -f 1)
            SSH_VALUE=$(echo "$SSH_OPTION" | cut -d= -f 2)
            grace_time_status "$SSH_PARAM" "$SSH_VALUE"
            case "$GRACE_TIME_STATUS" in
            badmax)
                crit "Recommended value '$SSH_VALUE' for $SSH_PARAM is invalid (expected a positive duration, e.g. 60 or 1m)"
                ;;
            absent)
                crit "$SSH_PARAM is not set in $FILE (OpenSSH default is 120 seconds)"
                ;;
            invalid)
                crit "$SSH_PARAM value '$GRACE_TIME_CURRENT' in $FILE is invalid"
                ;;
            unlimited)
                crit "$SSH_PARAM is 0 (unlimited) in $FILE, recommended $SSH_VALUE"
                ;;
            high)
                crit "$GRACE_TIME_CURRENT is higher than recommended $SSH_VALUE for $SSH_PARAM"
                ;;
            *)
                ok "$GRACE_TIME_CURRENT is lower than or equal to recommended $SSH_VALUE for $SSH_PARAM"
                ;;
            esac
        done
    fi
}

# This function will be called if the script status is on enabled mode
apply() {
    local l_modified=1
    is_pkg_installed "$PACKAGE"
    if [ "$FNRET" = 0 ]; then
        ok "$PACKAGE is installed"
    else
        crit "$PACKAGE is absent, installing it"
        apt_install "$PACKAGE"
    fi
    for SSH_OPTION in $OPTIONS; do
        SSH_PARAM=$(echo "$SSH_OPTION" | cut -d= -f 1)
        SSH_VALUE=$(echo "$SSH_OPTION" | cut -d= -f 2)
        # The status is computed again here (instead of reusing the one of audit) because
        # the globals are overwritten for each option and the package may have just been installed
        grace_time_status "$SSH_PARAM" "$SSH_VALUE"
        case "$GRACE_TIME_STATUS" in
        ok)
            ok "$GRACE_TIME_CURRENT is lower than or equal to recommended $SSH_VALUE for $SSH_PARAM"
            ;;
        badmax)
            warn "Recommended value '$SSH_VALUE' for $SSH_PARAM is invalid, nothing to apply"
            ;;
        absent)
            warn "$SSH_PARAM is not present in $FILE, adding it"
            insert_grace_time_line "$SSH_PARAM $SSH_VALUE"
            l_modified=0
            ;;
        *)
            info "Parameter $SSH_PARAM is present but with the wrong value -- Fixing"
            replace_grace_time_line "$SSH_PARAM" "$SSH_PARAM $SSH_VALUE"
            l_modified=0
            ;;
        esac
    done
    if [ "$l_modified" = 0 ]; then
        if sshd -t 2>/dev/null; then
            info "sshd configuration is valid"
            systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || /etc/init.d/ssh reload 2>/dev/null || true
        else
            warn "sshd configuration test failed after modification - please review $FILE"
        fi
    fi
}

# This function will create the config file for this check with default values
create_config() {
    cat <<EOF
status=audit
# Maximum value of LoginGraceTime, in seconds or OpenSSH time format (e.g. 90s, 1m)
# Any lower value is accepted
OPTIONS="LoginGraceTime=60"
EOF
}

# This function will check config parameters required
check_config() {
    :
}

# Source Root Dir Parameter
if [ -r /etc/default/cis-hardening ]; then
    # shellcheck source=../../debian/default
    . /etc/default/cis-hardening
fi
if [ -z "$CIS_LIB_DIR" ]; then
    echo "There is no /etc/default/cis-hardening file nor cis-hardening directory in current environment."
    echo "Cannot source CIS_LIB_DIR variable, aborting."
    exit 128
fi

# Main function, will call the proper functions given the configuration (audit, enabled, disabled)
if [ -r "${CIS_LIB_DIR}"/main.sh ]; then
    # shellcheck source=../../lib/main.sh
    . "${CIS_LIB_DIR}"/main.sh
else
    echo "Cannot find main.sh, have you correctly defined your root directory? Current value is $CIS_LIB_DIR in /etc/default/cis-hardening"
    exit 128
fi
