
#!/usr/bin/env bash

ID=241008633
LIMIT=650
folder=$1

if [ -z "$folder" ]; then
    folder=batches
fi

if [ ! -d "$folder" ]; then
    echo "Directory not found" >&2
    exit 1
fi

total=0
volume=0
issues=0
high=0
found=0

declare -A count approved problems

for file in "$folder"/*.csv; do
    if [ ! -f "$file" ]; then
        continue
    fi

    found=1

    while IFS= read -r line || [ -n "$line" ]; do
        IFS=, read -r id category status amount <<< "$line"

        case "$line" in
            *,*,*,*,*)
                echo "Invalid columns: $file" >&2
                exit 1
                ;;
            *,*,*,*) ;;
            *)
                echo "Invalid columns: $file" >&2
                exit 1
                ;;
        esac

        if [ -z "$id" ] || [ -z "$category" ]; then
            echo "Missing data: $file" >&2
            exit 1
        fi

        if [ "$status" != APPROVED ] && [ "$status" != FLAGGED ] && [ "$status" != DECLINED ]; then
            echo "Invalid status: $file" >&2
            exit 1
        fi

        if [[ -z "$amount" || "$amount" == *[!0-9]* ]]; then
            echo "Invalid amount: $file" >&2
            exit 1
        fi

        amount=$((10#$amount))

        if [ "$amount" -le 0 ]; then
            echo "Amount must be positive" >&2
            exit 1
        fi

        total=$((total + 1))
        count["$category"]=$((count["$category"] + 1))

        if [ "$status" = APPROVED ]; then
            volume=$((volume + amount))
            approved["$category"]=$((approved["$category"] + amount))
        else
            issues=$((issues + 1))
            problems["$category"]=$((problems["$category"] + 1))
        fi

        if [ "$amount" -gt "$LIMIT" ]; then
            high=$((high + 1))
        fi

    done < "$file"
done

if [ "$found" -eq 0 ]; then
    echo "No CSV files found" >&2
    exit 1
fi

echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: $ID"
echo "-Total Transactions: $total"
echo "-Approved Volume: \$$volume"
echo "-Flagged or Declined: $issues"
echo "-High-Value Transactions (>$LIMIT): $high"
echo ""
echo "## Breakdown by Category"

if [ "$total" -gt 0 ]; then
    for category in "${!count[@]}"; do
        echo "$category"
    done | sort | while IFS= read -r category; do

        money=${approved["$category"]:-0}
        issue=${problems["$category"]:-0}
        result=CLEAR

        if [ "$issue" -gt 0 ]; then
            result=REVIEW
        fi

        echo "-$category: ${count["$category"]} transactions (\$$money approved, $issue issues) [$result]"
    done
fi
