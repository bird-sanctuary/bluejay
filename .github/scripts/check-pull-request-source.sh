#!/bin/sh
# Validates a pull request's source tree before the trusted toolchain
# assembles it. The assembler runs under wine and can read any file in the
# build container, including the licensed toolchain, and the build log prints
# included lines on assembly errors. This check keeps every file the assembler
# reads inside the repository checkout.
#
# Rejects:
#   - files other than .asm and .inc
#   - symbolic links
#   - source-level assembler controls outside the allowlist below
#   - include paths with a drive letter, a leading slash, or any ".." other
#     than a single leading one
#
# Usage: check-pull-request-source.sh <source directory>

set -eu

source_directory=$1
allowed_controls='include|if|else|elseif|endif|set|reset'
violations=$(mktemp)

other_files=$(find "$source_directory" ! -type d ! -iname '*.asm' ! -iname '*.inc')
if [ -n "$other_files" ]; then
    printf '%s\n' "$other_files" | sed 's/^/file type not allowed: /' >> "$violations"
fi

symbolic_links=$(find "$source_directory" -type l)
if [ -n "$symbolic_links" ]; then
    printf '%s\n' "$symbolic_links" | sed 's/^/symbolic link not allowed: /' >> "$violations"
fi

grep -arniE '^[[:space:]]*\$' "$source_directory" \
    | grep -aviE "^[^:]+:[0-9]+:[[:space:]]*\\\$($allowed_controls)([^a-z]|\$)" \
    | sed 's/^/assembler control not allowed: /' >> "$violations" || true

grep -arnoiE '^[[:space:]]*\$include[[:space:]]*\([^)]*\)' "$source_directory" \
    | while IFS= read -r match; do
        location=$(printf '%s' "$match" | sed -E 's/^([^:]+:[0-9]+):.*/\1/')
        include_path=$(printf '%s' "$match" | sed -E 's/^.*\([[:space:]]*//; s/[[:space:]]*\)$//' | tr '\\' '/')
        without_leading_parent=${include_path#../}
        if ! printf '%s' "$include_path" | grep -aqE '^[A-Za-z0-9_./-]+$'; then
            echo "include path not allowed: $location: $include_path" >> "$violations"
        elif [ "${include_path#/}" != "$include_path" ]; then
            echo "include path not allowed: $location: $include_path" >> "$violations"
        elif printf '/%s/' "$without_leading_parent" | grep -aq '/\.\./'; then
            echo "include path not allowed: $location: $include_path" >> "$violations"
        fi
    done

if [ -s "$violations" ]; then
    cat "$violations" >&2
    rm -f "$violations"
    exit 1
fi
rm -f "$violations"
