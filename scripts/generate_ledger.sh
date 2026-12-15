#!/usr/bin/env bash
set -euo pipefail

readonly MAINTAINER_ID=241008633
readonly HIGH_VALUE_THRESHOLD=650
dir=${1:-batches}

if [[ ! -d "$dir" ]]; then
    printf 'Error: target directory does not exist: %s\n' "$dir" >&2
    exit 1
fi

shopt -s nullglob
files=("$dir"/*.csv)
((${#files[@]})) || { printf 'Error: no CSV files found in: %s\n' "$dir" >&2; exit 1; }

declare -A transactions approved category_issues
total=0
volume=0
issues=0
high_value=0
processed=0

for file in "${files[@]}"; do
    [[ -f "$file" ]] || continue
    processed=$((processed + 1))

    row=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        row=$((row + 1))
        commas=${line//[^,]/}
        if ((${#commas} != 3)); then
            printf 'Error: %s:%d: expected exactly four columns\n' "$file" "$row" >&2
            exit 1
        fi

        IFS=, read -r id category status amount extra <<< "$line"
        if [[ -z "$id" || -z "$category" || -n "$extra" ||
              ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ||
              ! "$amount" =~ ^[0-9]+$ ]]; then
            printf 'Error: %s:%d: invalid transaction row\n' "$file" "$row" >&2
            exit 1
        fi

        value=$((10#$amount))
        if ((value <= 0)); then
            printf 'Error: %s:%d: amount must be positive\n' "$file" "$row" >&2
            exit 1
        fi

        total=$((total + 1))
        transactions["$category"]=$((${transactions["$category"]:-0} + 1))
        approved["$category"]=${approved["$category"]:-0}
        category_issues["$category"]=${category_issues["$category"]:-0}

        if [[ "$status" == APPROVED ]]; then
            volume=$((volume + value))
            approved["$category"]=$((${approved["$category"]} + value))
        else
            issues=$((issues + 1))
            category_issues["$category"]=$((${category_issues["$category"]} + 1))
        fi

        if ((value > HIGH_VALUE_THRESHOLD)); then
            high_value=$((high_value + 1))
        fi
    done < "$file"
done

((processed > 0)) || { printf 'Error: no CSV files found in: %s\n' "$dir" >&2; exit 1; }

printf '# Payment Ledger Audit Report\n'
printf '%s\n' "-Maintainer ID: $MAINTAINER_ID"
printf '%s\n' "-Total Transactions: $total"
printf '%s\n' "-Approved Volume: \$$volume"
printf '%s\n' "-Flagged or Declined: $issues"
printf '%s\n' "-High-Value Transactions (>$HIGH_VALUE_THRESHOLD): $high_value"
printf '\n## Breakdown by Category\n'

mapfile -t categories < <(printf '%s\n' "${!transactions[@]}" | LC_ALL=C sort)
for category in "${categories[@]}"; do
    result=CLEAR
    ((category_issues["$category"] == 0)) || result=REVIEW
    printf -- '-%s: %s transactions ($%s approved, %s issues) [%s]\n' \
        "$category" "${transactions["$category"]}" \
        "${approved["$category"]}" "${category_issues["$category"]}" "$result"
done
