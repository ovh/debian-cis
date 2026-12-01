#!/bin/bash
# run-shellcheck
set -e
set -u

source tests/engine/lib.sh

# use the real check_distribution script, its apply() only reports
script_name="check_distribution"
script_path="$WORK_DIR/bin/hardening/$script_name.sh"
cp "$REPO_ROOT/bin/hardening/$script_name.sh" "$script_path"
ln -s "$script_path" "$WORK_DIR/versions/$DEFAULT_CIS_VERSION/1.0.0_$script_name.sh"
echo "status=enabled" >"$CONF_D_DIR/$script_name.cfg"
assert_status "$CONF_D_DIR/$script_name.cfg" "enabled"

apply_message="Reporting only here"

# silent log level: apply() must not print anything
output=$("$REPO_ROOT/bin/hardening.sh" --allow-unsupported-distribution --apply --set-log-level silent)
if grep -qF "$apply_message" <<<"$output"; then
    fail "apply() output is printed with log level 'silent': $output"
fi

# summary json: apply() must not pollute the json output
output=$("$REPO_ROOT/bin/hardening.sh" --allow-unsupported-distribution --apply --summary-json)
if grep -qF "$apply_message" <<<"$output"; then
    fail "apply() output is printed with '--summary-json': $output"
fi

# info log level: apply() message is still reported
output=$("$REPO_ROOT/bin/hardening.sh" --allow-unsupported-distribution --apply --set-log-level info)
grep -qF "$apply_message" <<<"$output" || fail "apply() output is missing with log level 'info': $output"

echo "PASS: all '--apply' log level test cases succeeded"

cleanup_tmpdir
