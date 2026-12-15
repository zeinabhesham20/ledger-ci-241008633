#!/usr/bin/env bash

failures=0

check_structure() {
    local path
    local structure_failed=0

    for path in batches scripts tests/sample_batches; do
        if [[ ! -d "$path" ]]; then
            printf 'FAIL: required path is missing: %s\n' "$path"
            failures=$((failures + 1))
            structure_failed=1
        fi
    done
    if [[ ! -f tests/expected_output.txt ]]; then
        printf 'FAIL: required file is missing: tests/expected_output.txt\n'
        failures=$((failures + 1))
        structure_failed=1
    fi

    if ((structure_failed == 0)); then
        printf 'PASS: Phase 1 - Structure\n'
    else
        printf 'FAIL: Phase 1 - Structure\n'
    fi
}

check_scripts() {
    local script
    local first_line
    local found_scripts=0
    local phase_failed=0

    for script in scripts/*.sh; do
        [[ -e "$script" ]] || continue
        found_scripts=1

        IFS= read -r first_line < "$script" || [[ -n "$first_line" ]]
        if [[ "$first_line" != '#!/usr/bin/env bash' ]]; then
            printf 'FAIL: %s has an incorrect Bash shebang\n' "$script"
            failures=$((failures + 1))
            phase_failed=1
        fi
        if [[ ! -x "$script" ]]; then
            printf 'FAIL: %s is not executable\n' "$script"
            failures=$((failures + 1))
            phase_failed=1
        fi
        if ! bash -n "$script"; then
            printf 'FAIL: Bash syntax check failed for %s\n' "$script"
            failures=$((failures + 1))
            phase_failed=1
        fi
    done

    if ((found_scripts == 0)); then
        printf 'FAIL: no shell scripts found in scripts/\n'
        failures=$((failures + 1))
        phase_failed=1
    fi

    if ((phase_failed == 0)); then
        printf 'PASS: Phase 2 - Script Hygiene & Syntax\n'
    else
        printf 'FAIL: Phase 2 - Script Hygiene & Syntax\n'
    fi
}

check_secrets() {
    local grep_status

    if grep -rnE --exclude=check_ledger.sh \
        'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/; then
        printf 'FAIL: Phase 3 - Secret Scan found a prohibited marker\n'
        failures=$((failures + 1))
    else
        grep_status=$?
        if ((grep_status == 1)); then
            printf 'PASS: Phase 3 - Secret Scan\n'
        else
            printf 'FAIL: Phase 3 - Secret Scan could not scan all requested paths\n'
            failures=$((failures + 1))
        fi
    fi
}

check_batches() {
    local file
    local tx_id
    local category
    local status
    local amount
    local extra
    local row_number
    local normalized_amount
    local found_batches=0
    local phase_failed=0
    local column_errors
    local row_failed

    for file in batches/*.csv; do
        [[ -e "$file" ]] || continue
        found_batches=1

        if [[ ! -f "$file" || ! -s "$file" ]]; then
            printf 'FAIL: %s is missing or empty\n' "$file"
            failures=$((failures + 1))
            phase_failed=1
            continue
        fi

        column_errors=$(awk -F, 'NF != 4 {
            printf "%s:%d: expected exactly four columns\n", FILENAME, FNR
            invalid = 1
        } END { exit invalid }' "$file")
        if [[ -n "$column_errors" ]]; then
            printf '%s\n' "$column_errors"
            failures=$((failures + 1))
            phase_failed=1
        fi

        row_number=0
        while IFS=, read -r tx_id category status amount extra ||
            [[ -n "$tx_id$category$status$amount$extra" ]]; do
            row_number=$((row_number + 1))
            row_failed=0

            if [[ -z "$tx_id" ]]; then
                printf 'FAIL: %s:%d: transaction ID is empty\n' "$file" "$row_number"
                row_failed=1
            fi
            if [[ -z "$category" ]]; then
                printf 'FAIL: %s:%d: category is empty\n' "$file" "$row_number"
                row_failed=1
            fi
            if [[ -n "$extra" ]]; then
                printf 'FAIL: %s:%d: extra column detected\n' "$file" "$row_number"
                row_failed=1
            fi
            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                printf 'FAIL: %s:%d: invalid status %s\n' "$file" "$row_number" "$status"
                row_failed=1
            fi
            if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
                printf 'FAIL: %s:%d: amount must be a positive integer\n' "$file" "$row_number"
                row_failed=1
            else
                normalized_amount=$amount
                while [[ ${#normalized_amount} -gt 1 && ${normalized_amount:0:1} == 0 ]]; do
                    normalized_amount=${normalized_amount:1}
                done
                if [[ "$normalized_amount" == 0 ]]; then
                    printf 'FAIL: %s:%d: amount must be greater than zero\n' "$file" "$row_number"
                    row_failed=1
                fi
            fi

            if ((row_failed != 0)); then
                failures=$((failures + 1))
                phase_failed=1
            fi
        done < "$file"
    done

    if ((found_batches == 0)); then
        printf 'FAIL: no production CSV files found in batches/\n'
        failures=$((failures + 1))
        phase_failed=1
    fi

    if ((phase_failed == 0)); then
        printf 'PASS: Phase 4 - CSV Schema Validation\n'
    else
        printf 'FAIL: Phase 4 - CSV Schema Validation\n'
    fi
}

check_functional_test() {
    local generator_failed=0
    local diff_failed=0

    if ! ./scripts/generate_ledger.sh tests/sample_batches >/dev/null; then
        printf 'FAIL: sample ledger generator returned an error\n'
        generator_failed=1
    fi

    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        diff_failed=0
    else
        diff_failed=1
    fi

    if ((generator_failed != 0 || diff_failed != 0)); then
        printf 'FAIL: Phase 5 - Automated Functional Test\n'
        failures=$((failures + 1))
    else
        printf 'PASS: Phase 5 - Automated Functional Test\n'
    fi
}

printf 'Running Payment Ledger CI quality gate\n'
check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if ((failures == 0)); then
    printf 'RESULT: ALL CHECKS PASSED!\n'
    exit 0
fi

printf 'RESULT: %d CHECK(S) FAILED!\n' "$failures"
exit 1
