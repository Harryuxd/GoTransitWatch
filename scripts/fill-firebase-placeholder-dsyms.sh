#!/bin/bash
# Xcode embeds empty dylib placeholders for these statically linked Google
# packages. Give only those empty placeholders UUID-matched symbol bundles.
# Their actual library code is linked into the app and covered by the app dSYM.
set -euo pipefail

archive_path="${1:-${ARCHIVE_PATH:-}}"
if [[ -z "$archive_path" || ! -d "$archive_path/Products/Applications" ]]; then
    echo "error: Expected an .xcarchive path for Google framework placeholder symbols." >&2
    exit 1
fi

scratch_dir="$(mktemp -d "${TMPDIR:-/tmp}/go-placeholder-dsyms.XXXXXX")"
trap 'rm -rf "$scratch_dir"' EXIT
mkdir -p "$archive_path/dSYMs"

uuid_list() {
    xcrun dwarfdump --uuid "$1" | awk '/^UUID:/ { print $2, $3 }' | sort
}

for app_path in "$archive_path"/Products/Applications/*.app; do
    for framework_name in FirebaseFirestoreInternal absl grpc grpcpp openssl_grpc GoogleMobileAds UserMessagingPlatform; do
        binary_path="$app_path/Frameworks/$framework_name.framework/$framework_name"
        [[ -f "$binary_path" ]] || continue
        symbol_path="$archive_path/dSYMs/$framework_name.framework.dSYM"
        binary_uuids="$(uuid_list "$binary_path")"
        if [[ -z "$binary_uuids" ]]; then
            echo "error: No Mach-O UUID for $framework_name." >&2
            exit 1
        fi
        if [[ -d "$symbol_path" ]]; then
            if [[ "$(uuid_list "$symbol_path")" == "$binary_uuids" ]]; then
                continue
            fi
            echo "error: Existing $framework_name dSYM does not match the archive." >&2
            exit 1
        fi

        # Never fabricate an empty symbol bundle for a real executable library.
        xcrun otool -arch all -l "$binary_path" > "$scratch_dir/load-commands.txt"
        if ! awk '
            $1 == "sectname" { text_section = ($2 == "__text") }
            text_section && $1 == "size" {
                seen++
                if ($2 !~ /^0x0+$/) executable_code = 1
                text_section = 0
            }
            END { exit !(seen > 0 && !executable_code) }
        ' "$scratch_dir/load-commands.txt"; then
            echo "error: $framework_name contains executable code; supply its original vendor dSYM." >&2
            exit 1
        fi

        generated_path="$scratch_dir/$framework_name.framework.dSYM"
        if ! xcrun dsymutil "$binary_path" -o "$generated_path" 2> "$scratch_dir/dsymutil.log"; then
            cat "$scratch_dir/dsymutil.log" >&2
            exit 1
        fi
        # An empty placeholder legitimately has no source debug information.
        # Preserve other diagnostics rather than masking unexpected failures.
        sed '/^warning: no debug symbols in executable (-arch [[:alnum:]_]*)$/d' "$scratch_dir/dsymutil.log" >&2
        if [[ "$(uuid_list "$generated_path")" != "$binary_uuids" ]]; then
            echo "error: Generated $framework_name symbols have incorrect UUIDs." >&2
            exit 1
        fi
        ditto "$generated_path" "$symbol_path"
        echo "Added matching symbols for empty $framework_name placeholder."
    done
done
