
#!/usr/bin/env bash

failures=0

fail() {
    echo "FAIL: $1" >&2
    failures=$((failures + 1))
}

# Phase 1 - Structure

check_structure() {
    for folder in batches scripts tests/sample_batches; do
        if [ ! -d "$folder" ]; then
            fail "Missing directory: $folder"
        fi
    done

    if [ ! -f tests/expected_output.txt ]; then
        fail "Missing expected_output.txt"
    fi
}

# Phase 2 - Script Hygiene and Syntax

check_scripts() {
    for script in scripts/*.sh; do

        if [ ! -f "$script" ]; then
            fail "Missing script: $script"
            continue
        fi

        first=$(head -n 1 "$script")

        if [ "$first" != '#!/usr/bin/env bash' ]; then
            fail "Invalid shebang: $script"
        fi

        if [ ! -x "$script" ]; then
            fail "Not executable: $script"
        fi

        if ! bash -n "$script"; then
            fail "Syntax error: $script"
        fi
    done
}

# Phase 3 - Secret Scan

check_secrets() {
    grep -rnE --exclude=check_ledger.sh 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/

    result=$?

    if [ "$result" -eq 0 ]; then
        fail "Secret found"
    elif [ "$result" -ne 1 ]; then
        fail "Secret scan error"
    fi
}

# Phase 4 - CSV Validation

check_batches() {
    for file in batches/*.csv; do

        if [ ! -f "$file" ] || [ ! -s "$file" ]; then
            fail "Missing or empty CSV: $file"
            continue
        fi

        while IFS= read -r line || [ -n "$line" ]; do
            IFS=, read -r id category status amount <<< "$line"

            case "$line" in
                *,*,*,*,*)
                    fail "Invalid columns: $file"
                    continue
                    ;;
                *,*,*,*) ;;
                *)
                    fail "Invalid columns: $file"
                    continue
                    ;;
            esac

            if [ -z "$id" ] || [ -z "$category" ]; then
                fail "Missing data: $file"
            fi

            if [ "$status" != APPROVED ] && [ "$status" != FLAGGED ] && [ "$status" != DECLINED ]; then
                fail "Invalid status: $file"
            fi

            if [[ -z "$amount" || "$amount" == *[!0-9]* ]]; then
                fail "Invalid amount: $file"
            elif [ "$((10#$amount))" -le 0 ]; then
                fail "Amount must be positive: $file"
            fi

        done < "$file"
    done
}

# Phase 5 - Functional Test

check_functional_test() {

    if ! ./scripts/generate_ledger.sh tests/sample_batches > actual_output.tmp; then
        fail "Generator failed"

    elif ! diff -u actual_output.tmp tests/expected_output.txt; then
        fail "Functional test failed"
    fi

    rm -f actual_output.tmp
}

# Run all checks

echo "Running Payment Ledger CI quality gate"

before=$failures
check_structure

if [ "$failures" -eq "$before" ]; then
    echo "PASS: Phase 1 - Structure"
else
    echo "FAIL: Phase 1 - Structure"
fi

before=$failures
check_scripts

if [ "$failures" -eq "$before" ]; then
    echo "PASS: Phase 2 - Script Hygiene & Syntax"
else
    echo "FAIL: Phase 2 - Script Hygiene & Syntax"
fi

before=$failures
check_secrets

if [ "$failures" -eq "$before" ]; then
    echo "PASS: Phase 3 - Secret Scan"
else
    echo "FAIL: Phase 3 - Secret Scan"
fi

before=$failures
check_batches

if [ "$failures" -eq "$before" ]; then
    echo "PASS: Phase 4 - CSV Schema Validation"
else
    echo "FAIL: Phase 4 - CSV Schema Validation"
fi

before=$failures
check_functional_test

if [ "$failures" -eq "$before" ]; then
    echo "PASS: Phase 5 - Automated Functional Test"
else
    echo "FAIL: Phase 5 - Automated Functional Test"
fi

# Final Result

if [ "$failures" -eq 0 ]; then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi


