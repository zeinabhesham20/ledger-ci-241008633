#!/usr/bin/env bash

failures=0

fail() {
    printf 'FAIL: %s\n' "$1"
    failures=$((failures + 1))
}

check_structure() {
    local path bad=0
    for path in batches scripts tests/sample_batches; do
        if [[ ! -d "$path" ]]; then fail "required path is missing: $path"; bad=1; fi
    done
    if [[ ! -f tests/expected_output.txt ]]; then
        fail "required file is missing: tests/expected_output.txt"; bad=1
    fi
    if ((bad == 0)); then echo "PASS: Phase 1 - Structure"; else echo "FAIL: Phase 1 - Structure"; fi
}

check_scripts() {
    local script first bad=0 found=0
    for script in scripts/*.sh; do
        [[ -f "$script" ]] || continue
        found=1
        IFS= read -r first < "$script" || true
        if [[ "$first" != '#!/usr/bin/env bash' || ! -x "$script" ]] || ! bash -n "$script"; then
            fail "script check failed: $script"; bad=1
        fi
    done
    if ((found == 0)); then fail "no shell scripts found in scripts/"; bad=1; fi
    if ((bad == 0)); then echo "PASS: Phase 2 - Script Hygiene & Syntax"; else echo "FAIL: Phase 2 - Script Hygiene & Syntax"; fi
}

check_secrets() {
    if grep -rnE --exclude=check_ledger.sh 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/; then
        fail "Phase 3 - Secret Scan found a prohibited marker"
    else
        local result=$?
        if ((result == 1)); then echo "PASS: Phase 3 - Secret Scan"
        else fail "Phase 3 - Secret Scan could not scan all requested paths"; fi
    fi
}

check_batches() {
    local file bad=0 found=0
    for file in batches/*.csv; do
        [[ -f "$file" ]] || continue
        found=1
        if [[ ! -s "$file" ]]; then
            printf 'FAIL: %s is empty\n' "$file"
            bad=1
            failures=$((failures + 1))
        elif ! awk -F, '
            NF != 4 { printf "FAIL: %s:%d: expected exactly four columns\n", FILENAME, FNR; bad=1; next }
            $1 == "" { printf "FAIL: %s:%d: transaction ID is empty\n", FILENAME, FNR; bad=1 }
            $2 == "" { printf "FAIL: %s:%d: category is empty\n", FILENAME, FNR; bad=1 }
            $3 !~ /^(APPROVED|DECLINED|FLAGGED)$/ { printf "FAIL: %s:%d: invalid status\n", FILENAME, FNR; bad=1 }
            $4 !~ /^[0-9]+$/ || $4+0 <= 0 { printf "FAIL: %s:%d: amount must be a positive integer\n", FILENAME, FNR; bad=1 }
            END { exit bad }
        ' "$file"; then
            bad=1
            failures=$((failures + 1))
        fi
    done
    if ((found == 0)); then fail "no production CSV files found in batches/"; bad=1; fi
    if ((bad == 0)); then echo "PASS: Phase 4 - CSV Schema Validation"; else echo "FAIL: Phase 4 - CSV Schema Validation"; fi
}

check_functional_test() {
    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "PASS: Phase 5 - Automated Functional Test"
    else
        fail "Phase 5 - Automated Functional Test"
    fi
}

echo "Running Payment Ledger CI quality gate"
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if ((failures == 0)); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
fi
printf 'RESULT: %d CHECK(S) FAILED!\n' "$failures"
exit 1
