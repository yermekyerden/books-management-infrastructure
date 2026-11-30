#!/usr/bin/env bash

set -euo pipefail

base_url="http://localhost:18080"
isbn="9780132350884"
title="CDC verification $(uuidgen)"

temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT

request() {
    local expected=$1
    local method=$2
    local path=$3
    shift 3

    local status
    status=$(curl --silent --show-error \
        --max-time 15 \
        --request "$method" \
        --output "$temporary/response.json" \
        --write-out '%{http_code}' \
        "$base_url$path" "$@")

    echo "$method $path -> $status"

    if [[ "$status" != "$expected" ]]; then
        cat "$temporary/response.json"
        exit 1
    fi
}

create=$(jq -n --arg isbn "$isbn" --arg title "$title" \
    '{isbn: $isbn, title: $title, description: "Original description"}')

update=$(jq -n --arg title "$title" \
    '{title: $title, description: "Updated description"}')

echo "Test title: $title"

request 200 GET /health
request 404 GET "/books/$isbn"

request 201 POST /books -H 'Content-Type: application/json' -d "$create"
request 200 GET "/books/$isbn"
request 200 PUT "/books/$isbn" -H 'Content-Type: application/json' -d "$update"
request 200 PUT "/books/$isbn" -H 'Content-Type: application/json' -d "$update"
request 204 DELETE "/books/$isbn"
request 404 GET "/books/$isbn"

bucket=$(aws cloudformation describe-stacks \
    --stack-name sunrise-sprint-foundation \
    --query "Stacks[0].Outputs[?OutputKey=='AuditEventsBucketName'].OutputValue | [0]" \
    --output text)

deadline=$((SECONDS + 90))

shopt -s nullglob

while ((SECONDS < deadline)); do
    aws s3 sync "s3://$bucket/audit/" "$temporary/audit/" \
        --only-show-errors

    files=("$temporary/audit/"*.json)

    if ((${#files[@]} > 0)); then
        events=$(jq -s --arg title "$title" '
            map(select(.before.title == $title or .after.title == $title))
        ' "${files[@]}")

        if [[ $(jq 'length' <<< "$events") -ge 3 ]]; then
            jq . <<< "$events"

            jq -e --arg isbn "$isbn" --arg title "$title" '
                length == 3 and
                (map(.eventId) | unique | length == 3) and
                (map(.eventType) | sort) ==
                    ["BookCreated", "BookDeleted", "BookUpdated"] and
                all(.[]; .isbn == $isbn and .schemaVersion == 1) and
                all(.[] | select(.eventType == "BookCreated");
                    .before == null and
                    .after == {isbn: $isbn, title: $title, description: "Original description"}) and
                all(.[] | select(.eventType == "BookUpdated");
                    .before == {isbn: $isbn, title: $title, description: "Original description"} and
                    .after == {isbn: $isbn, title: $title, description: "Updated description"}) and
                all(.[] | select(.eventType == "BookDeleted");
                    .before == {isbn: $isbn, title: $title, description: "Updated description"} and
                    .after == null)
            ' <<< "$events" >/dev/null

            echo "End-to-end verification passed."
            exit 0
        fi
    fi

    sleep 5
done

echo "Audit verification timed out." >&2
exit 1
