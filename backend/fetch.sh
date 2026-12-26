# Both checks and installs must resolve the same branch. Themes follow the
# current branch's upstream like omarchy theme update. Plugins use origin HEAD.
# Return the local and fetched commit IDs together through the last two arguments.
fetch_revisions() {
  local -n local_tip=$4 remote_tip=$5
  local dir=$1 kind=$2 limit=$3 remote=origin ref=HEAD branches revisions
  if [[ $kind == theme ]]; then
    [[ ! -L $dir && -d $dir/.git ]] || return 1
    # Only the checked-out branch contributes a line. Detached HEAD and
    # branches without an upstream must fail instead of guessing origin HEAD.
    branches=$(bounded 10 git -C "$dir" for-each-ref refs/heads \
      --format='%(if)%(HEAD)%(then)%(upstream:remotename)%09%(upstream:remoteref)%(end)') || return 1
    IFS=$'\t' read -r remote ref <<<"${branches//$'\n'/}"
    [[ $ref == refs/heads/* && -n $remote ]] || return 1
  fi
  bounded "$limit" git -c gc.auto=0 -c maintenance.auto=false -C "$dir" fetch --quiet --no-tags -- "$remote" "$ref" || return 1
  revisions=$(bounded 10 git -C "$dir" rev-parse 'HEAD^{commit}' 'FETCH_HEAD^{commit}') || return 1
  [[ $revisions == *$'\n'* ]] || return 1
  local_tip=${revisions%%$'\n'*}
  remote_tip=${revisions#*$'\n'}
}
