#!/usr/bin/env bash

set -euo pipefail

CARD_NUMBER=4111-2222-3333-4444

readonly MAINTAINER_ID=241008633
readonly HIGH_VALUE_THRESHOLD=650

target_dir=${1:-batches}

if [[ ! -d "$target_dir" ]]; then
    printf 'Error: target directory does not exist: %s\n' "$target_dir" >&2
    exit 1
fi

shopt -s nullglob
csv_files=("$target_dir"/*.csv)
if ((${#csv_files[@]} == 0)); then
    printf 'Error: no CSV files found in: %s\n' "$target_dir" >&2
    exit 1
fi

declare -A category_transactions=()
declare -A category_approved=()
declare -A category_issues=()
total_transactions=0
approved_volume=0
issues=0
high_value_transactions=0
processed_files=0

for file in "${csv_files[@]}"; do
    [[ -f "$file" ]] || continue
    processed_files=$((processed_files + 1))
    row_number=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        row_number=$((row_number + 1))
        commas=${line//[^,]/}
        if ((${#commas} != 3)); then
            printf 'Error: %s:%d: expected exactly four columns\n' "$file" "$row_number" >&2
            exit 1
        fi

        IFS=, read -r tx_id category status amount extra <<< "$line"
        if [[ -z "$tx_id" || -z "$category" || -n "$extra" ||
            ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ||
            ! "$amount" =~ ^[0-9]+$ ]]; then
            printf 'Error: %s:%d: invalid transaction row\n' "$file" "$row_number" >&2
            exit 1
        fi

        normalized_amount=$amount
        while [[ ${#normalized_amount} -gt 1 && ${normalized_amount:0:1} == 0 ]]; do
            normalized_amount=${normalized_amount:1}
        done
        if [[ "$normalized_amount" == 0 ]]; then
            printf 'Error: %s:%d: amount must be positive\n' "$file" "$row_number" >&2
            exit 1
        fi
        amount_value=$((10#$amount))

        total_transactions=$((total_transactions + 1))
        category_transactions["$category"]=$((${category_transactions["$category"]:-0} + 1))
        category_approved["$category"]=${category_approved["$category"]:-0}
        category_issues["$category"]=${category_issues["$category"]:-0}

        if [[ "$status" == APPROVED ]]; then
            approved_volume=$((approved_volume + amount_value))
            category_approved["$category"]=$((${category_approved["$category"]} + amount_value))
        else
            issues=$((issues + 1))
            category_issues["$category"]=$((${category_issues["$category"]} + 1))
        fi

        if ((amount_value > HIGH_VALUE_THRESHOLD)); then
            high_value_transactions=$((high_value_transactions + 1))
        fi
    done < "$file"
done

if ((processed_files == 0)); then
    printf 'Error: no CSV files found in: %s\n' "$target_dir" >&2
    exit 1
fi

printf '# Payment Ledger Audit Report\n'
printf '%s\n' "-Maintainer ID: $MAINTAINER_ID"
printf '%s\n' "-Total Transactions: $total_transactions"
printf '%s\n' "-Approved Volume: \$$approved_volume"
printf '%s\n' "-Flagged or Declined: $issues"
printf '%s\n' "-High-Value Transactions (>$HIGH_VALUE_THRESHOLD): $high_value_transactions"
printf '\n## Breakdown by Category\n'

mapfile -t sorted_categories < <(printf '%s\n' "${!category_transactions[@]}" | LC_ALL=C sort)
for category in "${sorted_categories[@]}"; do
    category_status=CLEAR
    if ((${category_issues["$category"]} > 0)); then
        category_status=REVIEW
    fi
    printf -- '-%s: %s transactions ($%s approved, %s issues) [%s]\n' \
        "$category" \
        "${category_transactions["$category"]}" \
        "${category_approved["$category"]}" \
        "${category_issues["$category"]}" \
        "$category_status"
done
