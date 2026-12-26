# Both checks and installs must resolve the same branch. Themes follow the
# current branch's upstream like omarchy theme update. Plugins use origin HEAD.
fetch_tip() {
  local dir=$1 kind=$2 limit=$3 remote=origin ref=HEAD branch
  if [[ $kind == theme ]]; then
    [[ ! -L $dir && -d $dir/.git ]] || return 1
    branch=$(bounded 10 git -C "$dir" symbolic-ref --short HEAD) || return 1
    remote=$(bounded 10 git -C "$dir" config --get "branch.$branch.remote") || return 1
    ref=$(bounded 10 git -C "$dir" config --get "branch.$branch.merge") || return 1
    [[ $ref == refs/heads/* && -n $remote ]] || return 1
  fi
  bounded "$limit" git -c gc.auto=0 -c maintenance.auto=false -C "$dir" fetch --quiet --no-tags -- "$remote" "$ref" || return 1
  bounded 10 git -C "$dir" rev-parse --verify 'FETCH_HEAD^{commit}'
}
