# Check the uncompressed blob size before streaming it to jq or the validator.
# Use the resolved object ID for both operations, even if FETCH_HEAD changes.
read_manifest() {
  local dir=$1 ref=$2 oid size
  oid=$(bounded 5 git -C "$dir" rev-parse --verify "$ref:manifest.json" 2>/dev/null) || return 1
  size=$(bounded 5 git -C "$dir" cat-file -s "$oid" 2>/dev/null) || return 1
  [[ $size =~ ^[0-9]+$ ]] && (( size > 0 && size <= 65536 )) || return 1
  bounded 5 git -C "$dir" cat-file blob "$oid" 2>/dev/null
}
