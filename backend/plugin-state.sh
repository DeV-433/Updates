# Callers hold run.lock while replacing the plugin cache. Create each
# replacement exclusively, including for recovery and failed status claims.
rewrite_state() (
  local tmp
  tmp=$(mktemp -- "$STATE.XXXXXXXXXX") || exit 1
  trap 'rm -f -- "$tmp"' EXIT
  awk -F'\t' -v OFS='\t' "$@" "$STATE" >"$tmp" &&
    mv -fT -- "$tmp" "$STATE"
)

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-updatecheck"
STATE="$STATE_DIR/plugins.tsv"
mkdir -p -m 700 -- "$STATE_DIR" || exit 1
[[ -O $STATE_DIR && ! -L $STATE_DIR ]] || exit 1
[[ ! -L $STATE && ( ! -e $STATE || -f $STATE ) ]] || exit 1
lock="$STATE_DIR/run.lock"
[[ ! -L $lock && ( ! -e $lock || -f $lock ) ]] || exit 1
exec 8>>"$lock" || exit 1
