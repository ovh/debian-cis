#!/bin/bash

# run-shellcheck
#
# CIS Debian Hardening
#

#
# Ensure permissions on all logfiles are configured (Scored)
#

set -e # One error, it's over
set -u # One variable unset, it's over

# shellcheck disable=2034
HARDENING_LEVEL=2
# shellcheck disable=2034
DESCRIPTION="Check permissions on logs (other has no permissions on any files and group does not have write or execute permissions on any file)"

DIR='/var/log'
PERMISSIONS='640'

# This function will be called if the script status is on enabled / audit mode
audit() {
    ERRORS=0
    for FILE in $($SUDO_CMD find $DIR -type f); do
        has_file_restrictive_permissions "$FILE" "$PERMISSIONS"
        if [ "$FNRET" = 0 ]; then
            ok "$FILE permissions are not more permissive than $PERMISSIONS"
        else
            ERRORS=$((ERRORS + 1))
            crit "$FILE permissions are more permissive than $PERMISSIONS"
        fi
    done

    if [ "$ERRORS" = 0 ]; then
        ok "Logs in $DIR have correct permissions"
    fi
}

# This function will be called if the script status is on enabled mode
apply() {
    ERRORS=0
    for FILE in $($SUDO_CMD find $DIR -type f); do
        has_file_restrictive_permissions "$FILE" "$PERMISSIONS"
        if [ "$FNRET" = 0 ]; then
            ok "$FILE permissions are not more permissive than $PERMISSIONS"
        else
            warn "removing permission bits above $PERMISSIONS on $FILE"
            # Only clear bits that are not in PERMISSIONS, never add any
            local LOG_MODE
            LOG_MODE=$($SUDO_CMD stat -L -c "%a" "$FILE")
            chmod "0$(printf '%o' $((8#$LOG_MODE & 8#$PERMISSIONS)))" "$FILE"
        fi
    done

    if [ "$ERRORS" = 0 ]; then
        ok "Logs in $DIR have correct permissions"
    fi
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
