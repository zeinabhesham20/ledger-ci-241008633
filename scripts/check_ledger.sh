#!/usr/bin/env bash
failures=0
fail() {
    echo "FAIL: $1" >&2
    failures=$((failures + 1))
}

# Phase 1
check_structure() {
    for folder in batches scripts tests/sample_batches; do
        if [ ! -d "$folder" ]; then fail "Missing $folder"; fi
    done
    if [ ! -f tests/expected_output.txt ]; then
        fail "Missing expected output"
    fi
}
# Phase 2
check_scripts() {
    for script in scripts/*.sh; do
        if [ ! -f "$script" ]; then
            fail "Missing script"
            continue
        fi
        if [ "$(head -n 1 "$script")" != '#!/usr/bin/env bash' ]; then
            fail "Invalid shebang"
        fi
        if [ ! -x "$script" ]; then fail "Not executable"; fi
        if ! bash -n "$script"; then fail "Syntax error"; fi
    done
}
# Phase 3
check_secrets() {
    grep -rnE --exclude=check_ledger.sh 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/
    result=$?
    if [ "$result" -eq 0 ]; then
        fail "Secret found"
    elif [ "$result" -ne 1 ]; then
        fail "Secret scan error"
    fi
}

# Phase 4
check_batches() {
    for file in batches/*.csv; do
        if [ ! -f "$file" ] || [ ! -s "$file" ]; then
            fail "Missing or empty CSV"
            continue
        fi
        while IFS= read -r line || [ -n "$line" ]; do
            case "$line" in
                *,*,*,*,*) fail "Extra columns"; continue ;;
                *,*,*,*) ;;
                *) fail "Missing columns"; continue ;;
            esac
            IFS=, read -r id category status amount <<< "$line"
            if [ -z "$id" ] || [ -z "$category" ]; then
                fail "Missing data"
            fi
            if [ "$status" != APPROVED ] && [ "$status" != FLAGGED ] && [ "$status" != DECLINED ]; then
                fail "Invalid status"
            fi
            if [[ -z "$amount" || "$amount" == *[!0-9]* ]]; then
                fail "Invalid amount"
            elif [ "$((10#$amount))" -le 0 ]; then
                fail "Amount must be positive"
            fi
        done < "$file"
    done
}

# Phase 5
check_functional_test() {
    if ! ./scripts/generate_ledger.sh tests/sample_batches > actual_output.tmp; then
        fail "Generator failed"
    elif ! diff -u actual_output.tmp tests/expected_output.txt; then
        fail "Functional test failed"
    fi
    rm -f actual_output.tmp
}

run_check() {
    before=$failures
    "$1"
    if [ "$failures" -eq "$before" ]; then
        echo "PASS: $2"
    else
        echo "FAIL: $2"
    fi
}
run_check check_structure "Phase 1 - Structure"
run_check check_scripts "Phase 2 - Script Hygiene & Syntax"
run_check check_secrets "Phase 3 - Secret Scan"
run_check check_batches "Phase 4 - CSV Schema Validation"
run_check check_functional_test "Phase 5 - Automated Functional Test"
if [ "$failures" -eq 0 ]; then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
fi
echo "RESULT: $failures CHECK(S) FAILED!" >&2
exit 1
