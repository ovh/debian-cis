# shellcheck shell=bash
# run-shellcheck

LGT_CONFIG=/etc/ssh/sshd_config
LGT_DUMP=/usr/local/bin/lgt_dump.sh

# Replace every LoginGraceTime line of sshd_config by the given raw lines (printf %b format)
set_login_grace_time_lines() {
    sed -i '/^[[:space:]]*[Ll]ogin[Gg]race[Tt]ime\([[:space:]]\|=\|$\)/d' "$LGT_CONFIG"
    if [ -n "${1:-}" ]; then
        printf '%b\n' "$1" >>"$LGT_CONFIG"
    fi
}

# Audit the current sshd_config
# audit_login_grace_time <USECASE> <RETVAL> [STRING]
audit_login_grace_time() {
    register_test retvalshouldbe "$2"
    if [ -n "${3:-}" ]; then
        register_test contain "$3"
    fi
    # shellcheck disable=2154
    run "$1" "${CIS_CHECKS_DIR}/${script}.sh" --audit-all
}

# Set the given lines, then run the script in enabled mode (it remediates)
apply_login_grace_time() {
    if [ -n "${1:-}" ]; then
        set_login_grace_time_lines "$1"
    fi
    sed -i 's/audit/enabled/' "${CIS_CONF_DIR}/conf.d/${script}.cfg"
    "${CIS_CHECKS_DIR}/${script}.sh" || true
    sed -i 's/enabled/audit/' "${CIS_CONF_DIR}/conf.d/${script}.cfg"
}

test_audit() {
    describe Installing openssh-server for tests
    apt-get update >/dev/null 2>&1 || true
    DEBIAN_FRONTEND='noninteractive' apt-get install -y openssh-server >/dev/null 2>&1 || {
        skip "Cannot install openssh-server, skipping tests"
        return
    }
    cp "$LGT_CONFIG" "${LGT_CONFIG}.bak"

    # Helper printing the state of sshd_config, run through the harness to check its content
    cat >"$LGT_DUMP" <<'EOS'
#!/bin/bash
echo "CONTENT:$(grep -i '^[[:space:]]*LoginGraceTime' /etc/ssh/sshd_config | tr '\n' '|')"
echo "GAP:$(($(grep -n -i -m1 '^[[:space:]]*Match' /etc/ssh/sshd_config | cut -d: -f1) - $(grep -n -i -m1 '^[[:space:]]*LoginGraceTime' /etc/ssh/sshd_config | cut -d: -f1)))" 2>/dev/null
echo "SHA:$(sha256sum /etc/ssh/sshd_config | cut -d' ' -f1)"
EOS
    chmod 755 "$LGT_DUMP"

    describe Running on blank host
    register_test retvalshouldbe 1
    register_test contain "openssh-server is installed"
    run blank "${CIS_CHECKS_DIR}/${script}.sh" --audit-all

    describe Correcting situation
    # `apply` performs a service reload after each change in the config file
    # the service needs to be started for the reload to succeed
    service ssh start
    # if the audit script provides "apply" option, enable and run it
    sed -i 's/audit/enabled/' "${CIS_CONF_DIR}/conf.d/${script}.cfg"
    "${CIS_CHECKS_DIR}/${script}.sh" || true
    sed -i 's/enabled/audit/' "${CIS_CONF_DIR}/conf.d/${script}.cfg"

    describe Checking resolved state
    audit_login_grace_time resolved 0 "[ OK ] 60 is lower than or equal to recommended 60 for LoginGraceTime"

    describe Missing LoginGraceTime
    set_login_grace_time_lines ""
    audit_login_grace_time absent 1 "LoginGraceTime is not set in /etc/ssh/sshd_config (OpenSSH default is 120 seconds)"

    describe Compliant values
    set_login_grace_time_lines "LoginGraceTime 30"
    audit_login_grace_time value_30 0 "30 is lower than or equal to recommended 60"
    set_login_grace_time_lines "LoginGraceTime 1m"
    audit_login_grace_time value_1m 0
    set_login_grace_time_lines "LoginGraceTime 60"
    audit_login_grace_time value_60 0
    set_login_grace_time_lines "LoginGraceTime 1M"
    audit_login_grace_time value_1M 0
    set_login_grace_time_lines "LoginGraceTime 30S"
    audit_login_grace_time value_30S 0
    set_login_grace_time_lines "LoginGraceTime 08"
    audit_login_grace_time value_08 0
    set_login_grace_time_lines "LoginGraceTime 0060"
    audit_login_grace_time value_0060 0

    describe Too high values
    set_login_grace_time_lines "LoginGraceTime 600"
    audit_login_grace_time value_600 1 "600 is higher than recommended 60"
    set_login_grace_time_lines "LoginGraceTime 60m"
    audit_login_grace_time value_60m 1 "60m is higher than recommended 60"
    set_login_grace_time_lines "LoginGraceTime 2m"
    audit_login_grace_time value_2m 1
    set_login_grace_time_lines "LoginGraceTime 61"
    audit_login_grace_time value_61 1
    set_login_grace_time_lines "LoginGraceTime 1m1s"
    audit_login_grace_time value_1m1s 1
    set_login_grace_time_lines "LoginGraceTime 1m30"
    audit_login_grace_time value_1m30 1 "1m30 is higher than recommended 60"

    describe Unlimited value
    set_login_grace_time_lines "LoginGraceTime 0"
    audit_login_grace_time value_0 1 "unlimited"
    set_login_grace_time_lines "LoginGraceTime 0s"
    audit_login_grace_time value_0s 1 "unlimited"

    describe Invalid and overflowing values
    set_login_grace_time_lines "LoginGraceTime abc"
    audit_login_grace_time value_invalid 1 "value 'abc' in /etc/ssh/sshd_config is invalid"
    set_login_grace_time_lines "LoginGraceTime"
    audit_login_grace_time value_empty 1 "is invalid"
    set_login_grace_time_lines "LoginGraceTime 99999999999999999999"
    audit_login_grace_time value_overflow_20_digits 1 "is invalid"
    set_login_grace_time_lines "LoginGraceTime 9223372036854775808"
    audit_login_grace_time value_overflow_int64 1 "is invalid"
    set_login_grace_time_lines "LoginGraceTime 4294967296"
    audit_login_grace_time value_overflow_uint32 1 "is invalid"
    set_login_grace_time_lines "LoginGraceTime 35791395m"
    audit_login_grace_time value_overflow_minutes 1 "is invalid"

    describe Separators, indentation and keyword case
    set_login_grace_time_lines "LoginGraceTime=45"
    audit_login_grace_time value_equal 0 "45 is lower than or equal to recommended 60"
    set_login_grace_time_lines "  logingracetime\t45"
    audit_login_grace_time value_tab 0

    describe Commented line only
    set_login_grace_time_lines "#LoginGraceTime 30"
    audit_login_grace_time value_commented 1 "LoginGraceTime is not set"

    describe First occurrence wins
    set_login_grace_time_lines "LoginGraceTime 600\nLoginGraceTime 30"
    audit_login_grace_time first_high 1
    set_login_grace_time_lines "LoginGraceTime 30\nLoginGraceTime 600"
    audit_login_grace_time first_low 0

    describe Apply replaces 600 by 60 and removes the next occurrences
    apply_login_grace_time "  LoginGraceTime = 600\n# LoginGraceTime 10\nloginGraceTime 900"
    audit_login_grace_time apply_600 0 "60 is lower than or equal to recommended 60"
    register_test retvalshouldbe 0
    register_test contain REGEX '^CONTENT:LoginGraceTime 60\|$'
    run apply_600_content "$LGT_DUMP"

    describe Apply fixes 0, invalid, empty and absent values
    for lgt_case in "0" "abc" ""; do
        apply_login_grace_time "LoginGraceTime $lgt_case"
        audit_login_grace_time "apply_fix_${lgt_case:-empty}" 0 "60 is lower than or equal to recommended 60"
        register_test retvalshouldbe 0
        register_test contain REGEX '^CONTENT:LoginGraceTime 60\|$'
        run "apply_fix_${lgt_case:-empty}_content" "$LGT_DUMP"
    done
    set_login_grace_time_lines ""
    apply_login_grace_time
    audit_login_grace_time apply_absent 0 "60 is lower than or equal to recommended 60"

    describe Apply adds a missing line before the first Match block
    set_login_grace_time_lines ""
    printf 'Match User lgttest\n    X11Forwarding no\n' >>"$LGT_CONFIG"
    apply_login_grace_time
    audit_login_grace_time apply_match 0
    register_test retvalshouldbe 0
    register_test contain REGEX '^CONTENT:LoginGraceTime 60\|$'
    run apply_match_content "$LGT_DUMP"
    # The new line must be right before the Match line
    register_test retvalshouldbe 0
    register_test contain "GAP:1"
    run apply_match_position "$LGT_DUMP"

    describe Apply keeps a compliant file unchanged
    set_login_grace_time_lines "LoginGraceTime 30"
    lgt_sha=$(sha256sum "$LGT_CONFIG" | cut -d' ' -f1)
    apply_login_grace_time
    audit_login_grace_time apply_30 0 "30 is lower than or equal to recommended 60"
    register_test retvalshouldbe 0
    register_test contain "SHA:$lgt_sha"
    register_test contain REGEX '^CONTENT:LoginGraceTime 30\|$'
    run apply_30_content "$LGT_DUMP"

    describe Restore original sshd_config
    mv "${LGT_CONFIG}.bak" "$LGT_CONFIG"
    rm -f "$LGT_DUMP"

    describe Clean test
    pkill -9 sshd || true
    apt-get purge -y openssh-server >/dev/null 2>&1 || true
    apt-get autoremove -y >/dev/null 2>&1 || true
}
