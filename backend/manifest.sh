# Check the uncompressed blob size before streaming it to jq or the validator.
# Resolve the object ID once with ls-tree -l and read that exact object so
# FETCH_HEAD changing between the two calls cannot swap the blob.
read_manifest() {
  local dir=$1 ref=$2 line meta mode type oid size
  line=$(bounded 5 git -C "$dir" ls-tree -l "$ref" -- manifest.json 2>/dev/null) || return 1
  [[ $line == *$'\t'manifest.json ]] || return 1
  meta=${line%$'\t'manifest.json}
  read -r mode type oid size <<<"$meta"
  [[ $type == blob && $oid =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]] || return 1
  [[ $size =~ ^[0-9]+$ ]] && (( size > 0 && size <= 65536 )) || return 1
  bounded 5 git -C "$dir" cat-file blob "$oid" 2>/dev/null
}
