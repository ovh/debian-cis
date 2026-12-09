# shellcheck shell=bash
# run-shellcheck
test_audit() {
    describe Running on host without ntp
    if dpkg -s ntp >/dev/null 2>&1; then
        skip "ntp is installed, host without ntp cannot be tested"
    else
        register_test retvalshouldbe 0
        register_test contain "ntp is not installed - not applicable"
        # shellcheck disable=2154
        run blank "${CIS_CHECKS_DIR}/${script}.sh" --audit-all
    fi

    describe Installing ntp to test the configured path
    DEBIAN_FRONTEND=noninteractive apt-get install -y ntp >/dev/null 2>&1 || true
    # On recent releases "ntp" is absent or a transitional package to ntpsec,
    # which does not provide the legacy files this check inspects
    if ! dpkg -s ntp >/dev/null 2>&1 || [ ! -f /etc/ntp.conf ] || [ ! -f /etc/init.d/ntp ]; then
        skip "ntp legacy configuration files unavailable on this release, configured path not tested"
    else
        ntp_conf_backup=$(mktemp)
        ntp_init_backup=$(mktemp)
        cp -p /etc/ntp.conf "$ntp_conf_backup"
        cp -p /etc/init.d/ntp "$ntp_init_backup"

        describe Non compliant ntp configuration
        register_test retvalshouldbe 1
        register_test contain "not found in /etc/ntp.conf"
        # shellcheck disable=2154
        run noncompliant "${CIS_CHECKS_DIR}/${script}.sh" --audit-all

        describe Correcting situation
        # shellcheck disable=2154
        sed -i 's/audit/enabled/' "${CIS_CONF_DIR}/conf.d/${script}.cfg"
        # shellcheck disable=2154
        "${CIS_CHECKS_DIR}/${script}.sh" --apply || true
        # shellcheck disable=2154
        sed -i 's/enabled/audit/' "${CIS_CONF_DIR}/conf.d/${script}.cfg"

        describe Checking resolved state
        register_test retvalshouldbe 0
        # shellcheck disable=2154
        run resolved "${CIS_CHECKS_DIR}/${script}.sh" --audit-all

        cp -p "$ntp_conf_backup" /etc/ntp.conf
        cp -p "$ntp_init_backup" /etc/init.d/ntp
        rm -f "$ntp_conf_backup" "$ntp_init_backup"
    fi

    DEBIAN_FRONTEND=noninteractive apt-get remove -y ntp >/dev/null 2>&1 || true
    apt-get autoremove -y >/dev/null 2>&1 || true
}
